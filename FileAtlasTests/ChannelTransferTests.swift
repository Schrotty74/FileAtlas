import Foundation
import Testing
@testable import FileAtlas

@MainActor
@Suite(.serialized)
struct ChannelTransferTests {
    @Test
    func finalAndBetaReadFromEachOther() {
        let base = URL(filePath: "/Demo", directoryHint: .isDirectory)
        func source(_ channel: SnapshotStore.StorageChannel) -> ChannelTransfer? {
            ChannelTransfer.source(for: channel, applicationSupport: base)
        }
        #expect(source(.beta)?.defaultsSuite == "app.fileatlas.FileAtlas")
        #expect(source(.beta)?.directory.lastPathComponent == "FileAtlas")
        #expect(source(.final)?.defaultsSuite == "app.fileatlas.FileAtlas.beta")
        #expect(source(.final)?.directory.lastPathComponent == "FileAtlas-beta")
        #expect(source(.development)?.channel == .final)
        #expect(source(.test) == nil)
    }

    @Test
    func emptyOrFilterOnlyVersionIsNotOffered() throws {
        let other = try OtherVersion()
        defer { other.remove() }
        try other.write([FilterPreset(name: "Demo")], to: "presets.json")
        #expect(!other.transfer.hasContent)
        #expect(try other.transfer.settings().savedLocations == nil)

        try other.write(snapshot(root: "/Demo", day: 1))
        #expect(other.transfer.hasContent)
    }

    @Test
    func damagedFileStopsTheTransfer() throws {
        let other = try OtherVersion()
        defer { other.remove() }
        try Data("kaputt".utf8).write(to: other.directory.appending(path: "presets.json"))
        #expect(throws: (any Error).self) { try other.transfer.settings() }
    }

    @Test
    func copyKeepsOwnScansAndTheUsualLimits() async throws {
        let other = try OtherVersion()
        defer { other.remove() }
        let destination = other.base.appending(path: "ziel", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

        // Eigene: neun gesicherte und ein automatischer Scan, neuer als zwei der fremden.
        let own = (1...9).map { snapshot(root: "/Demo", day: $0, source: .manual) } + [snapshot(root: "/Demo", day: 20)]
        for item in own { try OtherVersion.write(item, in: destination) }
        let newest = snapshot(root: "/Demo", day: 30)
        let manual = snapshot(root: "/Demo", day: 12, source: .manual)
        for item in [snapshot(root: "/Demo", day: 10), snapshot(root: "/Demo", day: 11), newest,
                     manual, snapshot(root: "/Demo", day: 5, source: .manual)] {
            try other.write(item)
        }
        try Data("kaputt".utf8).write(to: other.snapshots.appending(path: "kaputt.json"))

        #expect(try await other.transfer.copyScans(to: destination) == 2)
        let ids = try Set(FileManager.default.contentsOfDirectory(atPath: destination.path(percentEncoded: false))
            .compactMap { UUID(uuidString: String($0.dropLast(5))) })
        #expect(ids == Set(own.map(\.id) + [newest.id, manual.id]))
        #expect(try await other.transfer.copyScans(to: destination) == 0)
    }

    /// Schreibt Einstellungen und läuft deshalb nur mit den eigenen Testdaten aus `test-unit.sh`.
    @Test(.enabled(if: SnapshotStore.storageChannel == .test))
    func transferFillsAnEmptyAppAndLeavesTheSourceUntouched() async throws {
        let other = try OtherVersion()
        defer { other.remove() }
        let folder = other.base.appending(path: "Ordner", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(count: 5).write(to: folder.appending(path: "film.mkv"))
        let path = folder.path(percentEncoded: false)
        let preset = FilterPreset(name: "Übernommen", includedExtensions: ["mkv"])
        var planned = BackupConfig(locationPath: path)
        planned.schedule = .daily
        var existing = BackupConfig(locationPath: "/Demo/Eigen/")
        existing.schedule = .weekly

        SavedLocationStore(defaults: other.defaults).add(folder)
        other.defaults.set(true, forKey: "FileAtlas.restoreActiveFilterOnLaunch")
        other.defaults.set(preset.id.uuidString, forKey: "FileAtlas.activePresetID")
        other.defaults.set("compact", forKey: "FileAtlas.rowDensity")
        other.defaults.set("finalOnly", forKey: "FileAtlas.updateReleaseChannel")
        try other.write([preset], to: "presets.json")
        try other.write([planned, existing], to: "backups.json")
        let scan = snapshot(root: path, day: 1)
        try other.write(scan)
        let before = try other.contents()

        let vm = IndexViewModel()
        let backup = BackupManager()
        var own = BackupConfig(locationPath: "/Demo/Eigen")
        own.schedule = .weekly
        backup.saveConfig(own)
        let updateChannel = vm.updateReleaseChannel
        let language = LanguageManager()
        defer {
            let copy = SnapshotStore.snapshotsDirectory.appending(path: "\(scan.id.uuidString).json")
            try? FileManager.default.removeItem(at: copy)
            vm.removeRoot(folder)
        }

        let report = try await other.transfer.run(
            into: vm, appearance: AppearanceManager(), language: language,
            motion: MotionPreferences(), tooltips: TooltipPreferences(), backup: backup
        )

        #expect(report == .init(scanCount: 1, pausedSchedules: [path]))
        #expect(vm.scanRoots.contains { $0.lastPathComponent == "Ordner" })
        #expect(vm.entries.contains { $0.name == "film.mkv" })
        #expect(vm.presets == [preset])
        #expect(vm.isPresetActive(preset))
        #expect(vm.rowDensity == .compact)
        #expect(vm.updateReleaseChannel == updateChannel)
        #expect(backup.config(for: folder).schedule == .off)
        #expect(backup.config(for: URL(filePath: "/Demo/Eigen", directoryHint: .notDirectory)).schedule == .weekly)
        #expect(try other.contents() == before)
    }

    private func snapshot(root: String, day: Int, source: SnapshotSource = .automatic) -> Snapshot {
        let date = Date(timeIntervalSince1970: 1_700_000_000 + Double(day) * 86_400)
        let file = FileEntry(
            name: "film.mkv", path: URL(filePath: root).appending(path: "film.mkv"), size: 5,
            created: date, modified: date, fileExtension: "mkv", isDirectory: false
        )
        return Snapshot(date: date, rootPaths: [root], entries: [file], source: source)
    }
}

/// Künstliche Daten einer anderen FileAtlas-Version in einem temporären Ordner.
@MainActor
private struct OtherVersion {
    let suite = "FileAtlasTests.ChannelTransfer.\(UUID().uuidString)"
    let base: URL
    let defaults: UserDefaults
    var directory: URL { base.appending(path: "daten", directoryHint: .isDirectory) }
    var snapshots: URL { directory.appending(path: "snapshots", directoryHint: .isDirectory) }
    var transfer: ChannelTransfer { ChannelTransfer(channel: .final, defaultsSuite: suite, directory: directory) }

    init() throws {
        let temporary = try #require(
            FileManager.default.temporaryDirectory.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath
        )
        base = URL(filePath: temporary, directoryHint: .isDirectory).appending(path: suite, directoryHint: .isDirectory)
        defaults = try #require(UserDefaults(suiteName: suite))
        try FileManager.default.createDirectory(at: snapshots, withIntermediateDirectories: true)
    }

    func write(_ value: some Encodable, to name: String) throws {
        try JSONEncoder().encode(value).write(to: directory.appending(path: name))
    }

    func write(_ snapshot: Snapshot) throws { try Self.write(snapshot, in: snapshots) }

    static func write(_ snapshot: Snapshot, in directory: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(snapshot).write(to: directory.appending(path: "\(snapshot.id.uuidString).json"))
    }

    func contents() throws -> [String: Data] {
        var result: [String: Data] = [:]
        for name in try FileManager.default.subpathsOfDirectory(atPath: directory.path(percentEncoded: false)) {
            result[name] = try? Data(contentsOf: directory.appending(path: name))
        }
        let domain = defaults.persistentDomain(forName: suite) ?? [:]
        result["defaults"] = try PropertyListSerialization.data(fromPropertyList: domain, format: .xml, options: 0)
        return result
    }

    func remove() {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: base)
    }
}
