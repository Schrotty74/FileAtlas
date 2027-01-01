//
//  DuplicateDetector.swift
//  FileAtlas
//
//  Zweistufige Duplikaterkennung: Größen-Gruppierung → SHA-256-Hash.
//

import Foundation
import CryptoKit

nonisolated struct DuplicateDetector {
    /// Speicherort der gemerkten Prüfsummen. Ohne Angabe wird jede Datei gelesen.
    var hashCacheURL: URL?

    private struct HashCandidate: Sendable {
        let index: Int
        let size: Int64
        let url: URL
    }

    private struct HashDigest: Sendable {
        let index: Int
        let size: Int64
        let value: SHA256Value
        /// Fehlt, wenn sich die Datei gerade erst geändert hat.
        let fingerprint: FileFingerprint?
    }

    private struct DigestKey: Hashable, Sendable {
        let size: Int64
        let value: SHA256Value
    }

    /// Bounded parallelism keeps fast Apple-silicon CPUs busy without saturating
    /// the storage device or creating an unbounded number of file handles.
    private nonisolated static let maximumHashTasks = min(
        8,
        max(2, ProcessInfo.processInfo.activeProcessorCount / 2)
    )

    /// Markiert Duplikate im übergebenen Array und gibt eine aktualisierte Kopie zurück.
    /// Stufe 1: Gruppierung nach Größe (O(n)). Stufe 2: SHA-256 nur für Kandidaten.
    func markDuplicates(in entries: [FileEntry]) async -> [FileEntry] {
        var cache = loadHashCache()
        let result = await markDuplicates(in: entries, cache: &cache)
        saveHashCache(&cache)
        return result
    }

    private func loadHashCache() -> DuplicateHashCache {
        hashCacheURL.map { DuplicateHashCache(contentsOf: $0) } ?? DuplicateHashCache()
    }

    /// Auch nach einem Abbruch: Bis dahin gelesene Dateien muss der nächste Scan nicht wiederholen.
    private func saveHashCache(_ cache: inout DuplicateHashCache) {
        if let hashCacheURL { cache.saveIfNeeded(to: hashCacheURL) }
    }

    private func markDuplicates(in entries: [FileEntry], cache: inout DuplicateHashCache) async -> [FileEntry] {
        var result = entries

        // Index der Dateien (keine Ordner) nach Position merken.
        let fileIndices = entries.indices.filter {
            !entries[$0].isDirectory
                && entries[$0].size > 0
                && !Self.nonHashablePackageExtensions.contains(entries[$0].fileExtension.lowercased())
        }

        // Stufe 1: nach Größe gruppieren.
        var bySize: [Int64: [Int]] = [:]
        for i in fileIndices {
            bySize[entries[i].size, default: []].append(i)
        }

        // Stufe 2: nur Kandidaten aus gleichen Größengruppen hashen. Die
        // Warteschlange passt sich an verfügbare Kerne an, bleibt aber begrenzt.
        let candidates = bySize.flatMap { size, indices in
            indices.count > 1
                ? indices.map { HashCandidate(index: $0, size: size, url: entries[$0].path) }
                : []
        }
        let digests = await Self.hash(candidates, known: cache)
        for digest in digests {
            if let fingerprint = digest.fingerprint { cache.remember(digest.value, for: fingerprint) }
        }
        guard !Task.isCancelled else { return result }

        var byDigest: [DigestKey: [Int]] = [:]
        for digest in digests {
            byDigest[DigestKey(size: digest.size, value: digest.value), default: []].append(digest.index)
        }

        // Gleicher Hash innerhalb derselben Größe → gemeinsame Gruppe.
        for group in byDigest.values where group.count > 1 {
            let groupID = UUID()
            for index in group {
                result[index].isDuplicate = true
                result[index].duplicateGroupID = groupID
            }
        }

        return result
    }

    /// Prüft jeden Scan-Ort getrennt. Eine Kopie in einem anderen gespeicherten
    /// Ort (zum Beispiel iCloud und ein lokales Backup) ist kein Aufräum-Duplikat.
    func markDuplicates(in entries: [FileEntry], within roots: [URL]) async -> [FileEntry] {
        guard roots.count > 1 else { return await markDuplicates(in: entries) }

        var grouped: [Int: [FileEntry]] = [:]
        for entry in entries {
            let rootIndex = roots.indices
                .filter { Self.isPath(entry.path, inside: roots[$0]) }
                .max { roots[$0].path.count < roots[$1].path.count }
            if let rootIndex {
                grouped[rootIndex, default: []].append(entry)
            }
        }

        var cache = loadHashCache()
        defer { saveHashCache(&cache) }
        var markedByID: [FileEntry.ID: FileEntry] = [:]
        for rootIndex in roots.indices {
            guard !Task.isCancelled else { return entries }
            let marked = await markDuplicates(in: grouped[rootIndex] ?? [], cache: &cache)
            for entry in marked {
                markedByID[entry.id] = entry
            }
        }
        return entries.map { markedByID[$0.id] ?? $0 }
    }

    private static func isPath(_ candidate: URL, inside root: URL) -> Bool {
        let candidatePath = candidate.standardizedFileURL.path(percentEncoded: false)
        let rootPath = root.standardizedFileURL.path(percentEncoded: false)
        return candidatePath == rootPath || candidatePath.hasPrefix(rootPath + "/")
    }

    static let nonHashablePackageExtensions: Set<String> = [
        "app", "bundle", "framework", "xcodeproj", "xcworkspace", "playground",
        "plugin", "kext", "appex", "xpc", "qlgenerator", "prefpane", "component",
        "mdimporter", "photoslibrary", "fcpbundle", "tvlibrary", "rtfd", "scptd",
        "pkg", "mpkg", "dmg", "zip", "ipa", "tar", "gz", "rar", "7z", "docx",
        "xlsx", "pptx",
    ]

    private static func hash(_ candidates: [HashCandidate], known: DuplicateHashCache) async -> [HashDigest] {
        guard !candidates.isEmpty else { return [] }
        var results: [HashDigest] = []
        results.reserveCapacity(candidates.count)
        var iterator = candidates.makeIterator()

        await withTaskGroup(of: HashDigest?.self) { group in
            for _ in 0..<min(maximumHashTasks, candidates.count) {
                guard let candidate = iterator.next() else { break }
                group.addTask { Self.digest(of: candidate, known: known) }
            }

            while let digest = await group.next() {
                if let digest {
                    results.append(digest)
                }
                guard !Task.isCancelled, let candidate = iterator.next() else { continue }
                group.addTask { Self.digest(of: candidate, known: known) }
            }
        }
        return results
    }

    private static func digest(of candidate: HashCandidate, known: DuplicateHashCache) -> HashDigest? {
        guard !Task.isCancelled else { return nil }
        let path = candidate.url.path(percentEncoded: false)
        let before = FileFingerprint(path: path)
        if let before, let value = known.digest(for: before) {
            return HashDigest(index: candidate.index, size: candidate.size, value: value, fingerprint: before)
        }

        // Lesen würde macOS zwingen, die Datei aus iCloud zu laden.
        guard !isOnlyInCloud(path: path), let value = sha256(of: candidate.url) else { return nil }
        // Nur merken, wenn sich die Datei während des Lesens nicht geändert hat.
        let after = FileFingerprint(path: path)
        let isStable = before?.isSettled == true && before?.value == after?.value
        return HashDigest(
            index: candidate.index, size: candidate.size, value: value, fingerprint: isStable ? before : nil)
    }

    static func isOnlyInCloud(path: String) -> Bool {
        var info = stat()
        return stat(path, &info) == 0 && isOnlyInCloud(flags: info.st_flags)
    }

    static func isOnlyInCloud(flags: UInt32) -> Bool {
        flags & UInt32(SF_DATALESS) != 0
    }

    /// Streamt die Datei in 1-MB-Blöcken durch SHA-256 (speicherschonend).
    private static func sha256(of url: URL) -> SHA256Value? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        var hasher = SHA256()
        let chunkSize = 1024 * 1024
        while true {
            if Task.isCancelled { return nil }
            do {
                guard let data = try handle.read(upToCount: chunkSize), !data.isEmpty else { break }
                hasher.update(data: data)
            } catch {
                // Eine halb gelesene Datei darf nicht als ganze verglichen werden.
                return nil
            }
        }
        return SHA256Value(hasher.finalize())
    }
}
