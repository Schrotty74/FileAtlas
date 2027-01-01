import CryptoKit
import Foundation
import Testing
@testable import FileAtlas

/// Gemerkte Prüfsummen der Duplikatsuche.
struct DuplicateHashCacheTests {
    @Test
    func unchangedFilesAreNotReadAgain() async throws {
        try await withFiles(["a.bin": "same-data", "b.bin": "otherdata"]) { folder, entries in
            // Absichtlich falsche Prüfsummen: Nur wer die Dateien nicht liest, hält sie für gleich.
            let url = folder.appending(path: "cache.bin")
            var cache = DuplicateHashCache()
            for entry in entries {
                cache.remember(value("wrong"), for: try fingerprint(of: entry))
            }
            cache.saveIfNeeded(to: url)

            let marked = await DuplicateDetector(hashCacheURL: url).markDuplicates(in: entries)
            #expect(duplicateCount(marked) == 2)
        }
    }

    @Test
    func changedContentIsFoundEvenWithTheOldModificationDate() async throws {
        try await withFiles(["a.bin": "same-data", "b.bin": "same-data"]) { folder, entries in
            // Erst nach ein paar Sekunden gilt eine Datei als unverändert.
            try await Task.sleep(for: .seconds(5))
            let url = folder.appending(path: "cache.bin")
            let detector = DuplicateDetector(hashCacheURL: url)
            let first = await detector.markDuplicates(in: entries)
            #expect(duplicateCount(first) == 2)
            #expect(DuplicateHashCache(contentsOf: url).records.count == 2)

            let path = entries[0].path.path(percentEncoded: false)
            let modified = try #require(try FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date)
            let handle = try FileHandle(forWritingTo: entries[0].path)
            try handle.write(contentsOf: Data("otherdata".utf8))
            try handle.close()
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: path)

            let second = await detector.markDuplicates(in: entries)
            #expect(duplicateCount(second) == 0)
        }
    }

    @Test
    func recentlyChangedFilesAreNotRemembered() async throws {
        try await withFiles(["a.bin": "same-data", "b.bin": "same-data"]) { folder, entries in
            // Ein Datum in der Zukunft gilt immer als gerade geändert, egal wie lange der Test braucht.
            let modified = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 + 3_600).rounded())
            for entry in entries {
                try FileManager.default.setAttributes(
                    [.modificationDate: modified], ofItemAtPath: entry.path.path(percentEncoded: false))
            }
            let url = folder.appending(path: "cache.bin")
            let marked = await DuplicateDetector(hashCacheURL: url).markDuplicates(in: entries)
            #expect(duplicateCount(marked) == 2)
            #expect(DuplicateHashCache(contentsOf: url).records.isEmpty)

            let path = entries[0].path.path(percentEncoded: false)
            let early = try #require(FileFingerprint(path: path, now: modified.addingTimeInterval(3)))
            #expect(!early.isSettled)
            let later = try #require(FileFingerprint(path: path, now: modified.addingTimeInterval(4)))
            #expect(later.isSettled)
        }
    }

    @Test
    func theCacheContainsNoNamesAndDropsWhatIsNoLongerUsed() async throws {
        try await withFiles(["private-name.bin": "same-data"]) { folder, entries in
            let url = folder.appending(path: "cache.bin")
            let fingerprint = try fingerprint(of: entries[0])
            var cache = DuplicateHashCache(today: 1_000)
            cache.remember(value("content"), for: fingerprint)
            cache.saveIfNeeded(to: url)

            let stored = try Data(contentsOf: url)
            #expect(stored.range(of: Data("private-name".utf8)) == nil)
            let kept = DuplicateHashCache(contentsOf: url, today: 1_000 + DuplicateHashCache.retentionDays)
            #expect(kept.digest(for: fingerprint) == value("content"))
            let expired = DuplicateHashCache(contentsOf: url, today: 1_001 + DuplicateHashCache.retentionDays)
            #expect(expired.records.isEmpty)
        }
    }

    /// exFAT und Netzlaufwerke zeigen nicht jede Änderung an.
    @Test
    func onlyMacFileSystemsAreTrusted() {
        #expect(FileFingerprint.isReliable(fileSystem: "apfs"))
        #expect(FileFingerprint.isReliable(fileSystem: "hfs"))
        for other in ["exfat", "msdos", "smbfs", "nfs", nil] {
            #expect(!FileFingerprint.isReliable(fileSystem: other))
        }
    }

    /// Das Kennzeichen kann nur macOS selbst setzen, deshalb ohne echte iCloud-Datei.
    @Test
    func filesOnlyInCloudAreRecognized() async throws {
        #expect(DuplicateDetector.isOnlyInCloud(flags: UInt32(SF_DATALESS) | UInt32(UF_HIDDEN)))
        #expect(!DuplicateDetector.isOnlyInCloud(flags: UInt32(UF_HIDDEN)))
        try await withFiles(["a.bin": "same-data"]) { _, entries in
            #expect(!DuplicateDetector.isOnlyInCloud(path: entries[0].path.path(percentEncoded: false)))
        }
    }

    @Test
    func aDamagedCacheIsIgnored() async throws {
        try await withFiles(["a.bin": "same-data", "b.bin": "same-data"]) { folder, entries in
            let url = folder.appending(path: "cache.bin")
            for damaged in [Data(), Data("FADH0001abc".utf8), Data("something else".utf8)] {
                try damaged.write(to: url)
                #expect(DuplicateHashCache(contentsOf: url).records.isEmpty)
                let marked = await DuplicateDetector(hashCacheURL: url).markDuplicates(in: entries)
                #expect(duplicateCount(marked) == 2)
            }
        }
    }

    private func duplicateCount(_ entries: [FileEntry]) -> Int {
        entries.count { $0.isDuplicate }
    }

    private func value(_ text: String) -> SHA256Value {
        SHA256Value(SHA256.hash(data: Data(text.utf8)))
    }

    private func fingerprint(of entry: FileEntry) throws -> FileFingerprint {
        try #require(FileFingerprint(path: entry.path.path(percentEncoded: false)))
    }

    private func withFiles(
        _ files: KeyValuePairs<String, String>,
        _ body: (URL, [FileEntry]) async throws -> Void
    ) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "FileAtlasTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let entries = try files.map { name, content in
            let url = folder.appending(path: name)
            try Data(content.utf8).write(to: url)
            return FileEntry(
                name: name, path: url, size: Int64(content.utf8.count), created: .now, modified: .now,
                fileExtension: "bin", isDirectory: false)
        }
        try await body(folder, entries)
    }
}
