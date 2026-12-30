//
//  BackupEngine.swift
//  FileAtlas
//
//  Führt die eigentlichen Backup-Operationen aus (Index-JSON + Voll-ZIP).
//  Läuft off-main (über Task.detached aus dem BackupManager).
//

import Foundation
import CryptoKit

nonisolated struct BackupArchiveOptions: Sendable, Hashable {
    var compressionEnabled: Bool = true
    var hashManifestEnabled: Bool = false
}

nonisolated struct IndexBackupResult: Sendable {
    let url: URL
    let itemCount: Int
}

nonisolated struct BackupEngine {

    enum BackupError: Error, Sendable {
        case insufficientSpace(needed: Int64, free: Int64)
        case destinationUnavailable
        case sourceUnavailable
        case passwordMissing
    }

    // MARK: - Index-Backup (nur Metadaten)

    /// Schreibt die Dateiliste des Ordners als JSON. Klein & schnell.
    static func writeIndex(location: URL, destinationDir: URL, timestamp: String) throws -> IndexBackupResult {
        let entries = indexEntries(of: location)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        let data = try encoder.encode(entries)

        let name = "FileAtlas_Backup_\(location.lastPathComponent)_\(timestamp)_index.json"
        let url = destinationDir.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return IndexBackupResult(url: url, itemCount: entries.count)
    }

    /// Vollständige Metadaten-Liste einer Datei oder eines Ordners.
    static func indexEntries(of location: URL) -> [FileEntry] {
        let scoped = location.startAccessingSecurityScopedResource()
        defer { if scoped { location.stopAccessingSecurityScopedResource() } }

        let keys: [URLResourceKey] = [
            .isDirectoryKey, .fileSizeKey, .creationDateKey,
            .contentModificationDateKey, .nameKey,
        ]

        if let v = try? location.resourceValues(forKeys: Set(keys)),
           v.isDirectory != true {
            return [FileEntry(
                name: v.name ?? location.lastPathComponent,
                path: location,
                size: Int64(v.fileSize ?? 0),
                created: v.creationDate ?? .distantPast,
                modified: v.contentModificationDate ?? .distantPast,
                fileExtension: location.pathExtension,
                isDirectory: false
            )]
        }

        guard let en = FileManager.default.enumerator(
            at: location, includingPropertiesForKeys: keys, options: []
        ) else { return [] }

        var result: [FileEntry] = []
        for case let url as URL in en {
            guard let v = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            result.append(FileEntry(
                name: v.name ?? url.lastPathComponent,
                path: url,
                size: Int64(v.fileSize ?? 0),
                created: v.creationDate ?? .distantPast,
                modified: v.contentModificationDate ?? .distantPast,
                fileExtension: url.pathExtension,
                isDirectory: v.isDirectory ?? false
            ))
        }
        return result
    }

    // MARK: - Voll-Backup (ZIP)

    /// Erstellt ein Standard-ZIP des Ordners (optional AES-256-verschlüsselt).
    static func writeFullZip(
        location: URL,
        destinationDir: URL,
        timestamp: String,
        password: String?,
        shouldCancel: @escaping () -> Bool,
        options: BackupArchiveOptions = BackupArchiveOptions(),
        onSkipped: @escaping (URL) -> Void = { _ in },
        progress: @escaping (_ fraction: Double, _ currentFiles: Int, _ currentPath: URL) -> Void
    ) throws -> URL {
        try writeFullZip(
            sources: [location], destinationDir: destinationDir, timestamp: timestamp,
            password: password, includeSourceDirectory: false,
            shouldCancel: shouldCancel, options: options, onSkipped: onSkipped, progress: progress
        )
    }

    /// Erstellt ein ZIP aus mehreren explizit ausgewählten Dateien und/oder Ordnern.
    static func writeFullZip(
        sources: [URL],
        destinationDir: URL,
        timestamp: String,
        password: String?,
        includeSourceDirectory: Bool = true,
        shouldCancel: @escaping () -> Bool,
        options: BackupArchiveOptions = BackupArchiveOptions(),
        onSkipped: @escaping (URL) -> Void = { _ in },
        progress: @escaping (_ fraction: Double, _ currentFiles: Int, _ currentPath: URL) -> Void
    ) throws -> URL {
        let total = max(1, ZipArchiver.totalSize(of: sources))

        // Freien Speicherplatz prüfen (grob: unkomprimierte Gesamtgröße als Worst Case).
        if let free = freeSpace(at: destinationDir), free < total {
            throw BackupError.insufficientSpace(needed: total, free: free)
        }

        let sourceName = sources.count == 1 ? sources[0].lastPathComponent : "Selection"
        let url = unusedURL(in: destinationDir, name: "FileAtlas_Backup_\(sourceName)_\(timestamp)")

        try ZipArchiver.create(
            sources: sources,
            destination: url,
            password: password,
            options: options,
            includeSourceDirectory: includeSourceDirectory,
            shouldCancel: shouldCancel,
            onSkipped: onSkipped,
            progress: { bytes, files, currentPath in
                progress(Double(bytes) / Double(total), files, currentPath)
            }
        )
        if options.hashManifestEnabled {
            try writeHashManifest(
                for: sources,
                zipURL: url,
                timestamp: timestamp,
                includeSourceDirectory: includeSourceDirectory,
                shouldCancel: shouldCancel
            )
        }
        return url
    }

    /// Schreibt nur Dateien, die seit `date` geändert wurden oder in den bisherigen
    /// Archiven fehlen. Die Pfade innerhalb des ZIP bleiben relativ zur Quelle.
    /// - Parameters:
    ///   - knownFiles: Pfade in der letzten Vollsicherung und den Archiven danach.
    ///   - retryFiles: Pfade, die beim letzten Mal nicht lesbar waren.
    /// - Returns: `nil`, wenn es nichts zu sichern gibt.
    static func writeIncrementalZip(
        location: URL,
        destinationDir: URL,
        timestamp: String,
        after date: Date,
        knownFiles: Set<String>,
        retryFiles: Set<String> = [],
        password: String?,
        shouldCancel: @escaping () -> Bool,
        options: BackupArchiveOptions = BackupArchiveOptions(),
        onSkipped: @escaping (URL) -> Void = { _ in },
        progress: @escaping (_ fraction: Double, _ currentFiles: Int, _ currentPath: URL) -> Void
    ) throws -> URL? {
        // Manche Dateisysteme speichern Zeiten nur auf zwei Sekunden genau.
        let reference = date.addingTimeInterval(-2)
        var unreadable: [URL] = []
        let changed = ZipArchiver.regularFiles(in: location, onUnreadable: { unreadable.append($0) }).filter { file in
            let path = ZipArchiver.relativePath(of: file, base: location)
            return !knownFiles.contains(path) || retryFiles.contains(path) || wasTouched(file, since: reference)
        }
        guard !changed.isEmpty else {
            unreadable.forEach(onSkipped)
            return nil
        }
        let total = max(1, changed.reduce(Int64(0)) { partial, file in
            partial + Int64((try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        })
        if let free = freeSpace(at: destinationDir), free < total {
            throw BackupError.insufficientSpace(needed: total, free: free)
        }
        let url = unusedURL(in: destinationDir, name: "FileAtlas_Incremental_\(location.lastPathComponent)_\(timestamp)")
        do {
            try ZipArchiver.create(
                source: location,
                destination: url,
                password: password,
                options: options,
                includedFilePaths: Set(changed.map { $0.path(percentEncoded: false) }),
                shouldCancel: shouldCancel,
                onSkipped: onSkipped,
                progress: { bytes, files, currentPath in
                    progress(Double(bytes) / Double(total), files, currentPath)
                }
            )
        } catch ZipArchiver.ZipError.noReadableFiles {
            return nil
        }
        if options.hashManifestEnabled {
            try writeHashManifest(forFiles: changed, base: location, zipURL: url, timestamp: timestamp, shouldCancel: shouldCancel)
        }
        return url
    }

    // MARK: - Hilfen

    /// Änderungsdatum allein reicht nicht: Kopierte oder ersetzte Dateien behalten ihr altes.
    private static func wasTouched(_ file: URL, since date: Date) -> Bool {
        guard let values = try? file.resourceValues(forKeys: [
            .contentModificationDateKey, .attributeModificationDateKey, .addedToDirectoryDateKey,
        ]) else { return true }
        return [values.contentModificationDate, values.attributeModificationDate, values.addedToDirectoryDate]
            .contains { $0.map { $0 >= date } ?? false }
    }

    /// Zeitstempel sind minutengenau. Eine vorhandene Sicherung wird nie überschrieben.
    private static func unusedURL(in directory: URL, name: String) -> URL {
        var url = directory.appendingPathComponent("\(name).zip")
        var number = 2
        while FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            url = directory.appendingPathComponent("\(name) \(number).zip")
            number += 1
        }
        return url
    }

    /// Geschätzte Gesamtgröße des Ordners (Bytes).
    static func estimatedSize(of folder: URL) -> Int64 {
        ZipArchiver.totalSize(of: folder)
    }

    static func freeSpace(at url: URL) -> Int64? {
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    private static func writeHashManifest(
        for locations: [URL],
        zipURL: URL,
        timestamp: String,
        includeSourceDirectory: Bool,
        shouldCancel: () -> Bool
    ) throws {
        var lines = [
            "# FileAtlas SHA-256 manifest",
            "# Sources: \(locations.map { $0.path(percentEncoded: false) }.joined(separator: ", "))",
            "# Created: \(timestamp)",
            "",
        ]

        for location in locations {
            for file in ZipArchiver.regularFiles(in: location) {
                if shouldCancel() { throw ZipArchiver.ZipError.cancelled }
                guard let hash = sha256(of: file, shouldCancel: shouldCancel) else { continue }
                let relative = ZipArchiver.relativePath(of: file, base: location)
                let archivePath = includeSourceDirectory ? "\(location.lastPathComponent)/\(relative)" : relative
                lines.append("\(hash)  \(archivePath)")
            }
        }

        let manifestURL = zipURL.deletingPathExtension().appendingPathExtension("sha256")
        try lines.joined(separator: "\n").appending("\n").write(to: manifestURL, atomically: true, encoding: .utf8)
    }

    private static func writeHashManifest(
        forFiles files: [URL],
        base: URL,
        zipURL: URL,
        timestamp: String,
        shouldCancel: () -> Bool
    ) throws {
        var lines = ["# FileAtlas SHA-256 manifest", "# Incremental source: \(base.path(percentEncoded: false))", "# Created: \(timestamp)", ""]
        for file in files {
            if shouldCancel() { throw ZipArchiver.ZipError.cancelled }
            guard let hash = sha256(of: file, shouldCancel: shouldCancel) else { continue }
            lines.append("\(hash)  \(ZipArchiver.relativePath(of: file, base: base))")
        }
        let manifestURL = zipURL.deletingPathExtension().appendingPathExtension("sha256")
        try lines.joined(separator: "\n").appending("\n").write(to: manifestURL, atomically: true, encoding: .utf8)
    }

    private static func sha256(of url: URL, shouldCancel: () -> Bool) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        var hasher = SHA256()
        while true {
            if shouldCancel() { return nil }
            guard let data = try? handle.read(upToCount: 8 * 1024 * 1024), !data.isEmpty else { break }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
