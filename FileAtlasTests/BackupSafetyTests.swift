import Foundation
import Testing
@testable import FileAtlas

/// Fälle, in denen Backups früher unvollständig waren oder Daten verloren gingen.
struct BackupSafetyTests {
    private let root: URL
    private let source: URL
    private let destination: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FileAtlasTests-\(UUID().uuidString)", isDirectory: true)
        source = root.appendingPathComponent("Source", isDirectory: true)
        destination = root.appendingPathComponent("Destination", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
    }

    private func write(_ name: String, _ text: String, modified: Date? = nil) throws {
        let url = source.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        if let modified {
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
        }
    }

    private func fullZip(password: String? = nil, onSkipped: @escaping (URL) -> Void = { _ in }) throws -> URL {
        try BackupEngine.writeFullZip(
            location: source, destinationDir: destination, timestamp: "test", password: password,
            shouldCancel: { false }, onSkipped: onSkipped, progress: { _, _, _ in }
        )
    }

    private func incrementalZip(after date: Date, known: Set<String>, retry: Set<String> = []) throws -> URL? {
        try BackupEngine.writeIncrementalZip(
            location: source, destinationDir: destination, timestamp: "test", after: date,
            knownFiles: known, retryFiles: retry, password: nil,
            shouldCancel: { false }, progress: { _, _, _ in }
        )
    }

    private func cleanUp() { try? FileManager.default.removeItem(at: root) }

    @Test(.timeLimit(.minutes(1)))
    func largeArchivesCanBeInspectedAndRestored() throws {
        defer { cleanUp() }
        for index in 0..<1_500 { try write("file-with-a-rather-long-name-to-fill-the-buffer-\(index).txt", "x") }
        let archive = try fullZip()

        let inspection = ArchiveInspector.inspect(archive)
        #expect(inspection.isValid)
        #expect(inspection.entries.count == 1_500)

        let target = root.appendingPathComponent("Restore", isDirectory: true)
        try ArchiveInspector.restore(inspection.entries, from: archive, to: target, overwrite: false)
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.path).count == 1_500)
    }

    @Test
    func specialNamesAreListedAndRestoredLiterally() throws {
        defer { cleanUp() }
        let names = ["a [1].txt", "b*.txt", "bx.txt", "c?.txt", "-d.txt", "Übung ß.txt"]
        for name in names { try write(name, name) }
        let archive = try fullZip()
        #expect(Set(ArchiveInspector.inspect(archive).entries) == Set(names))

        for name in names {
            let target = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try ArchiveInspector.restore([name], from: archive, to: target, overwrite: false)
            #expect(try FileManager.default.contentsOfDirectory(atPath: target.path) == [name])
        }
    }

    @Test
    func restoreKeepsExistingFilesUnlessAskedToReplace() throws {
        defer { cleanUp() }
        try write("one.txt", "archived")
        let archive = try fullZip()
        let target = root.appendingPathComponent("Restore", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let file = target.appendingPathComponent("one.txt")
        try Data("newer".utf8).write(to: file)

        #expect(ArchiveInspector.existingEntries(["one.txt", "two.txt"], in: target) == ["one.txt"])
        try ArchiveInspector.restore(["one.txt"], from: archive, to: target, overwrite: false)
        #expect(try String(contentsOf: file, encoding: .utf8) == "newer")
        try ArchiveInspector.restore(["one.txt"], from: archive, to: target, overwrite: true)
        #expect(try String(contentsOf: file, encoding: .utf8) == "archived")
    }

    /// Archive älterer Versionen tragen eine andere Kennzeichnung.
    @Test
    func umlautsFromOlderArchivesCanBeRestored() throws {
        defer { cleanUp() }
        try write("Übung ß.txt", "text")
        let archive = try fullZip()
        var data = try Data(contentsOf: archive)
        let header = try #require(data.range(of: Data([0x50, 0x4B, 0x01, 0x02])))
        data[header.lowerBound + 5] = 0
        data.replaceSubrange((header.lowerBound + 38)..<(header.lowerBound + 42), with: Data(count: 4))
        try data.write(to: archive)

        let target = root.appendingPathComponent("Restore", isDirectory: true)
        let entries = ArchiveInspector.inspect(archive).entries
        try ArchiveInspector.restore(entries, from: archive, to: target, overwrite: false)
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.path) == ["Übung ß.txt"])
    }

    @Test(.timeLimit(.minutes(1)))
    func encryptedArchivesFailWithoutWaiting() throws {
        defer { cleanUp() }
        try write("one.txt", "text")
        let archive = try fullZip(password: "secret")
        #expect(!ArchiveInspector.inspect(archive).isValid)
        #expect(throws: ArchiveInspector.ArchiveError.self) {
            try ArchiveInspector.restore(["one.txt"], from: archive, to: root.appendingPathComponent("Restore"), overwrite: false)
        }
    }

    @Test(arguments: [nil, "secret"])
    func unreadableFilesAreReportedAndNotStoredEmpty(password: String?) throws {
        defer { cleanUp() }
        try write("readable.txt", "ok")
        try write("locked.txt", "important")
        try FileManager.default.setAttributes(
            [.posixPermissions: 0], ofItemAtPath: source.appendingPathComponent("locked.txt").path)
        var skipped: [String] = []

        let archive = try fullZip(password: password) { skipped.append($0.lastPathComponent) }

        #expect(skipped == ["locked.txt"])
        #expect(ZipArchiver.entryNames(in: archive) == ["readable.txt"])
    }

    @Test
    func largeStreamedFilesStayValid() throws {
        defer { cleanUp() }
        let big = source.appendingPathComponent("big.bin")
        FileManager.default.createFile(atPath: big.path, contents: nil)
        let handle = try FileHandle(forWritingTo: big)
        try handle.truncate(atOffset: 65 * 1024 * 1024)
        try handle.close()
        try write("small.txt", "after")

        let inspection = ArchiveInspector.inspect(try fullZip())
        #expect(inspection.isValid)
        #expect(inspection.entries.count == 2)
    }

    @Test
    func aSecondBackupInTheSameMinuteKeepsTheFirst() throws {
        defer { cleanUp() }
        try write("one.txt", "1")
        let first = try fullZip()
        let second = try fullZip()
        #expect(first != second)
        #expect(ZipArchiver.entryNames(in: first) == ["one.txt"])
    }

    @Test
    func incrementalBackupIncludesOldFilesThatAreNew() throws {
        defer { cleanUp() }
        let old = Date(timeIntervalSince1970: 1_000_000_000)
        try write("known.txt", "1", modified: old)
        try write("copied-in.txt", "2", modified: old)
        let later = Date().addingTimeInterval(60)

        let archive = try #require(try incrementalZip(after: later, known: ["known.txt"]))
        #expect(ZipArchiver.entryNames(in: archive) == ["copied-in.txt"])

        #expect(try incrementalZip(after: later, known: ["known.txt", "copied-in.txt"]) == nil)
        let retried = try #require(try incrementalZip(after: later, known: ["known.txt", "copied-in.txt"], retry: ["known.txt"]))
        #expect(ZipArchiver.entryNames(in: retried) == ["known.txt"])
    }

    @Test
    func incrementalBackupIncludesReplacedFilesWithOldDate() throws {
        defer { cleanUp() }
        let start = Date()
        try write("replaced.txt", "older version", modified: Date(timeIntervalSince1970: 1_000_000_000))
        let archive = try #require(try incrementalZip(after: start, known: ["replaced.txt"]))
        #expect(ZipArchiver.entryNames(in: archive) == ["replaced.txt"])
    }

    // MARK: - Aufbewahrung

    private func record(_ day: Int, incremental: Bool, name: String? = nil) -> BackupRecord {
        BackupRecord(
            date: Date(timeIntervalSince1970: Double(day) * 86_400),
            artifactURL: destination.appendingPathComponent(name ?? "\(day).zip"),
            itemCount: 1, archiveSize: 1, isIncremental: incremental
        )
    }

    @Test
    func retentionKeepsTheFullBackupThatLaterArchivesNeed() {
        defer { cleanUp() }
        var config = BackupConfig(locationPath: source.path)
        config.retentionCount = 3
        config.history = [
            record(1, incremental: false), record(2, incremental: true), record(3, incremental: false),
            record(4, incremental: true), record(5, incremental: true), record(6, incremental: true),
        ]
        let split = config.splitHistoryForRetention()
        #expect(split.kept.map(\.artifactURL.lastPathComponent) == ["6.zip", "5.zip", "4.zip", "3.zip"])
        #expect(split.removed.count == 2)
    }

    @Test
    func chainNeedsAMatchingFullBackup() {
        defer { cleanUp() }
        var config = BackupConfig(locationPath: source.path)
        config.retentionCount = 3
        config.history = [record(1, incremental: false, name: "index.json")]
        #expect(config.incrementalChain(destination: destination, source: source).isEmpty)

        config.history = [record(1, incremental: false), record(2, incremental: true)]
        #expect(config.incrementalChain(destination: destination, source: source).count == 2)
        #expect(config.incrementalChain(destination: root, source: source).isEmpty)

        config.history.append(record(3, incremental: true))
        #expect(config.incrementalChain(destination: destination, source: source).isEmpty)
    }

    // MARK: - Verschlüsselung

    @Test
    func encryptedArchivesCanBeUnpackedWithThePassword() throws {
        defer { cleanUp() }
        try write("Übung.txt", String(repeating: "geheim ", count: 1_000))
        try write("empty.txt", "")
        let archive = try fullZip(password: "geheim")
        #expect(ZipArchiver.isEncrypted(archive))
        #expect(!ZipArchiver.isEncrypted(try fullZip()))

        let target = root.appendingPathComponent("Unpacked", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/bsdtar")
        process.arguments = ["-x", "--passphrase", "geheim", "-f", archive.path, "-C", target.path]
        process.standardInput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()

        #expect(process.terminationStatus == 0)
        #expect(FileManager.default.contentsEqual(
            atPath: source.appendingPathComponent("Übung.txt").path, andPath: target.appendingPathComponent("Übung.txt").path))
        #expect(try Data(contentsOf: target.appendingPathComponent("empty.txt")).isEmpty)
    }

    /// Ab 64 MB wird in Teilen verschlüsselt.
    @Test
    func largeEncryptedFilesCanBeUnpacked() throws {
        defer { cleanUp() }
        let content = Data((0..<(65 * 1_048_576 + 5)).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 13) })
        try content.write(to: source.appendingPathComponent("large.bin"))
        let archive = try fullZip(password: "geheim")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/bsdtar")
        process.arguments = ["-x", "--passphrase", "geheim", "-f", archive.path, "-C", destination.path]
        process.standardInput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        #expect(try Data(contentsOf: destination.appendingPathComponent("large.bin")) == content)
    }

    @Test(.timeLimit(.minutes(1)))
    func restoringFromAnEncryptedArchiveKeepsExistingFiles() throws {
        defer { cleanUp() }
        try write("one.txt", "archived")
        let archive = try fullZip(password: "secret")
        let target = root.appendingPathComponent("Restore", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let file = target.appendingPathComponent("one.txt")
        try Data("newer".utf8).write(to: file)

        #expect(throws: ArchiveInspector.ArchiveError.self) {
            try ArchiveInspector.restore(["one.txt"], from: archive, to: target, overwrite: true)
        }
        #expect(try String(contentsOf: file, encoding: .utf8) == "newer")
    }

    @Test
    func datesBeyondTheZipRangeDoNotCrash() throws {
        defer { cleanUp() }
        try write("future.txt", "text", modified: Date(timeIntervalSince1970: 4_500_000_000))
        #expect(ArchiveInspector.inspect(try fullZip()).isValid)
    }

    // MARK: - SHA-256-Manifest

    private func zipWithManifest(_ sources: [URL], shouldCancel: @escaping () -> Bool = { false }) throws -> URL {
        try BackupEngine.writeFullZip(
            sources: sources, destinationDir: destination, timestamp: "test", password: nil,
            shouldCancel: shouldCancel, options: BackupArchiveOptions(hashManifestEnabled: true), progress: { _, _, _ in }
        )
    }

    @Test
    func manifestMatchesSingleFilesEqualNamesAndUnusualNames() throws {
        defer { cleanUp() }
        let names = ["single.txt", " leading.txt", "trailing.txt ", "Icon\r"]
        for name in names { try write(name, name) }
        let other = root.appendingPathComponent("Other/Source", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try Data("other".utf8).write(to: other.appendingPathComponent("single.txt"))

        let archive = try zipWithManifest([source, other, source.appendingPathComponent("single.txt")])
        #expect(ArchiveInspector.inspect(archive).hashManifestVerification == .verified(fileCount: names.count + 2))
    }

    @Test
    func damagedManifestLinesAreReported() throws {
        defer { cleanUp() }
        try write("one.txt", "1")
        try write("two.txt", "2")
        let archive = try zipWithManifest([source])
        let manifest = archive.deletingPathExtension().appendingPathExtension("sha256")
        let text = try String(contentsOf: manifest, encoding: .utf8)
        try (text + "damaged line\n").write(to: manifest, atomically: true, encoding: .utf8)
        guard case .failed = ArchiveInspector.inspect(archive).hashManifestVerification else {
            Issue.record("Beschädigte Zeile wurde nicht gemeldet")
            return
        }
    }

    /// Bricht an jeder möglichen Stelle ab, auch mitten in den Prüfsummen.
    @Test
    func cancellingNeverLeavesFilesBehind() throws {
        defer { cleanUp() }
        try write("one.txt", "1")
        var checks = 0
        _ = try zipWithManifest([source]) { checks += 1; return false }
        for item in try FileManager.default.contentsOfDirectory(at: destination, includingPropertiesForKeys: nil) {
            try FileManager.default.removeItem(at: item)
        }
        try #require(checks > 3)

        for limit in 0..<checks {
            var count = 0
            #expect(throws: ZipArchiver.ZipError.self) {
                _ = try zipWithManifest([source]) { count += 1; return count > limit }
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: destination.path).isEmpty)
        }
    }

    @Test
    func indexBackupsInTheSameMinuteKeepTheirOwnFiles() throws {
        defer { cleanUp() }
        try write("one.txt", "1")
        let first = try BackupEngine.writeIndex(location: source, destinationDir: destination, timestamp: "test").url
        let second = try BackupEngine.writeIndex(location: source, destinationDir: destination, timestamp: "test").url
        #expect(first != second)
        #expect(second.pathExtension == "json")
        #expect(try FileManager.default.contentsOfDirectory(atPath: destination.path).count == 2)
    }

    // MARK: - Ganzer Ablauf

    @MainActor
    @Test
    func managerRunsFullThenIncrementalAndStopsWithoutPassword() async throws {
        defer { cleanUp() }
        let manager = BackupManager()
        var config = BackupConfig(locationPath: source.path(percentEncoded: false))
        config.kind = .fullOnly
        config.incrementalEnabled = true
        config.destinationBookmark = try destination.bookmarkData(options: .withSecurityScope)
        manager.saveConfig(config)
        try write("one.txt", "1", modified: Date(timeIntervalSince1970: 1_000_000_000))

        await manager.runBackup(for: source)
        #expect(manager.backupHistory(for: source).map(\.isIncremental) == [false])

        try write("two.txt", "2", modified: Date(timeIntervalSince1970: 1_000_000_000))
        await manager.runBackup(for: source)
        let history = manager.backupHistory(for: source)
        #expect(history.map(\.isIncremental) == [true, false])
        #expect(ZipArchiver.entryNames(in: try #require(history.first).artifactURL)?.contains("two.txt") == true)

        config = manager.config(for: source)
        config.passwordEnabled = true
        manager.saveConfig(config)
        await manager.runBackup(for: source)
        #expect(manager.backupHistory(for: source).count == 2)
        #expect(manager.completedBackup == nil)
        #expect(manager.statusMessage == appText("Backup stopped: the password is missing. Enter it again in the backup settings."))
    }
}
