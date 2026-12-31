import CryptoKit
import Foundation

nonisolated enum HashManifestVerification: Sendable, Equatable {
    case notPresent
    case verified(fileCount: Int)
    case failed(reason: String)
}

nonisolated struct ArchiveInspection: Sendable {
    let entries: [String]
    let isValid: Bool
    let hasHashManifest: Bool
    let hashManifestVerification: HashManifestVerification
    let message: String
}

/// Uses the system ZIP tools only for reading existing archives. FileAtlas keeps
/// writing archives itself and never sends archive contents anywhere.
nonisolated enum ArchiveInspector {
    static func inspect(_ archiveURL: URL) -> ArchiveInspection {
        let entries = ZipArchiver.entryNames(in: archiveURL)
            ?? run("/usr/bin/unzip", ["-Z1", archiveURL.path(percentEncoded: false)]).output
                .split(whereSeparator: \.isNewline)
                .map(String.init)
        let test = run("/usr/bin/unzip", ["-tqq", archiveURL.path(percentEncoded: false)])
        let manifestURL = archiveURL.deletingPathExtension().appendingPathExtension("sha256")
        let hasManifest = FileManager.default.fileExists(atPath: manifestURL.path(percentEncoded: false))
        let valid = test.status == 0 && !entries.isEmpty
        let manifestVerification = verifyHashManifest(at: manifestURL, in: archiveURL)
        let message: String
        if valid {
            switch manifestVerification {
            case .notPresent:
                message = appText("Archive structure is valid.")
            case .verified(let fileCount):
                message = String(format: appText("Archive structure and SHA-256 manifest verified for %lld files."), fileCount)
            case .failed(let reason):
                message = String(format: appText("Archive structure is valid, but SHA-256 verification failed: %@"), reason)
            }
        } else {
            message = test.output.isEmpty ? appText("Archive could not be verified.") : test.output
        }
        return ArchiveInspection(
            entries: entries,
            isValid: valid,
            hasHashManifest: hasManifest,
            hashManifestVerification: manifestVerification,
            message: message
        )
    }

    /// Einträge, die am Ziel schon als Datei vorhanden sind.
    static func existingEntries(_ entries: [String], in destination: URL) -> [String] {
        entries.filter {
            !$0.hasSuffix("/")
                && FileManager.default.fileExists(atPath: destination.appendingPathComponent($0).path(percentEncoded: false))
        }
    }

    /// - Parameter overwrite: `false` lässt vorhandene Dateien unverändert.
    static func restore(_ entries: [String], from archiveURL: URL, to destination: URL, overwrite: Bool) throws {
        // `bsdtar` leert vorhandene Dateien, bevor es am Passwort scheitert.
        guard !ZipArchiver.isEncrypted(archiveURL) else {
            throw ArchiveError.restoreFailed(appText("This archive is password-protected and cannot be restored in FileAtlas. Unpack it with an app that supports AES-encrypted ZIP files."))
        }
        let names = Set(ZipArchiver.entryNames(in: archiveURL) ?? [])
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let result = extract(
            entries.map { names.contains($0) ? literalPattern($0) : $0 },
            from: archiveURL,
            options: ["-C", destination.path(percentEncoded: false)] + (overwrite ? [] : ["-k"])
        )
        guard result.status == 0 else {
            throw ArchiveError.restoreFailed(String(decoding: result.data, as: UTF8.self))
        }
    }

    /// Entpackt mit `bsdtar`. `unzip` findet Namen mit Umlauten in Archiven älterer
    /// FileAtlas-Versionen nicht. Die Namen stehen in einer Datei, weil `Process`
    /// Argumente umkodiert und macOS die Länge eines Befehls begrenzt.
    private static func extract(
        _ patterns: [String], from archiveURL: URL, options: [String], includesErrors: Bool = true,
        onOutput: ((Data) -> Void)? = nil
    ) -> (status: Int32, data: Data) {
        let list = FileManager.default.temporaryDirectory.appendingPathComponent("FileAtlas-\(UUID().uuidString).list")
        defer { try? FileManager.default.removeItem(at: list) }
        do {
            // `bsdtar` vergleicht Umlaute in zerlegter Schreibweise.
            let names = patterns.joined(separator: "\0").decomposedStringWithCanonicalMapping
            try Data(names.utf8).write(to: list)
        } catch {
            return (1, Data(error.localizedDescription.utf8))
        }
        return runData(
            "/usr/bin/bsdtar",
            // Das Platzhalter-Passwort verhindert, dass `bsdtar` auf eine Eingabe wartet.
            ["-x", "--passphrase", "-", "-f", archiveURL.path(percentEncoded: false)] + options
                + ["--null", "-T", list.path(percentEncoded: false)],
            includesErrors: includesErrors,
            onOutput: onOutput
        )
    }

    /// Dateinamen gelten als Muster. Sonderzeichen wörtlich nehmen.
    private static func literalPattern(_ name: String) -> String {
        var pattern = ""
        for character in name {
            if "\\*?[]".contains(character) { pattern.append("\\") }
            pattern.append(character)
        }
        return pattern
    }

    enum ArchiveError: LocalizedError, Sendable {
        case restoreFailed(String)

        var errorDescription: String? {
            switch self {
            case .restoreFailed(let message): return message.isEmpty ? appText("Archive restore failed.") : message
            }
        }
    }

    private static func verifyHashManifest(at manifestURL: URL, in archiveURL: URL) -> HashManifestVerification {
        guard FileManager.default.fileExists(atPath: manifestURL.path(percentEncoded: false)) else {
            return .notPresent
        }
        guard let manifest = try? String(contentsOf: manifestURL, encoding: .utf8) else {
            return .failed(reason: appText("The manifest could not be read."))
        }

        // Namen können mit Leerzeichen oder einem Wagenrücklauf (Ordnersymbole) enden.
        var records: [(hash: String, path: String)] = []
        for bytes in manifest.utf8.split(separator: UInt8(ascii: "\n")) where bytes.first != UInt8(ascii: "#") {
            let line = String(decoding: bytes, as: UTF8.self)
            let hash = line.prefix(64).lowercased()
            let path = line.dropFirst(66)
            guard hash.count == 64, hash.allSatisfy(\.isHexDigit),
                  line.dropFirst(64).hasPrefix("  "), !path.isEmpty
            else { return .failed(reason: appText("The manifest could not be read.")) }
            records.append((hash, String(path)))
        }

        guard !records.isEmpty else {
            return .failed(reason: appText("The manifest has no valid hash records."))
        }

        for record in records {
            var hasher = SHA256()
            let extracted = extract(
                [literalPattern(record.path)], from: archiveURL, options: ["-O", "-q"], includesErrors: false,
                onOutput: { hasher.update(data: $0) })
            guard extracted.status == 0 else {
                return .failed(reason: String(format: appText("%@ could not be read from the archive."), record.path))
            }
            let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
            guard digest == record.hash else {
                return .failed(reason: String(format: appText("The hash for %@ does not match."), record.path))
            }
        }
        return .verified(fileCount: records.count)
    }

    private static func run(_ executable: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let result = runData(executable, arguments, includesErrors: true)
        return (result.status, String(decoding: result.data, as: UTF8.self))
    }

    /// - Parameter onOutput: Bekommt die Ausgabe in Teilen, statt sie ganz im Speicher zu sammeln.
    private static func runData(
        _ executable: String,
        _ arguments: [String],
        includesErrors: Bool,
        onOutput: ((Data) -> Void)? = nil
    ) -> (status: Int32, data: Data) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = includesErrors ? pipe : FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return (1, Data(error.localizedDescription.utf8))
        }
        // Erst lesen, dann warten: Bei viel Ausgabe wartet `unzip` sonst auf einen Leser.
        var data = Data()
        if let onOutput {
            while autoreleasepool(invoking: {
                let part = pipe.fileHandleForReading.availableData
                onOutput(part)
                return !part.isEmpty
            }) {}
        } else {
            data = pipe.fileHandleForReading.readDataToEndOfFile()
        }
        process.waitUntilExit()
        return (process.terminationStatus, data)
    }
}
