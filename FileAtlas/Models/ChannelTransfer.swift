//
//  ChannelTransfer.swift
//  FileAtlas
//
//  Übernimmt Einstellungen, Orte und Scans zwischen Final und Beta. Beide haben
//  getrennte Daten. Die andere Version wird nur gelesen, nie verändert.
//

import Foundation

/// Die gespeicherten Daten einer anderen FileAtlas-Version auf diesem Mac.
nonisolated struct ChannelTransfer: Sendable {
    let channel: SnapshotStore.StorageChannel
    let defaultsSuite: String
    let directory: URL

    /// Die Version, aus der diese App Daten übernehmen kann.
    static var current: ChannelTransfer? {
        source(for: SnapshotStore.storageChannel)
    }

    /// Final und Beta übernehmen voneinander. Die Dev-App liest zum Testen aus der Final,
    /// umgekehrt liest nichts aus der Dev-App.
    static func source(
        for channel: SnapshotStore.StorageChannel,
        applicationSupport: URL = .applicationSupportDirectory
    ) -> ChannelTransfer? {
        let source: SnapshotStore.StorageChannel
        let suite: String
        switch channel {
        case .final: (source, suite) = (.beta, "app.fileatlas.FileAtlas.beta")
        case .beta, .development: (source, suite) = (.final, "app.fileatlas.FileAtlas")
        case .test: return nil
        }
        return ChannelTransfer(
            channel: source,
            defaultsSuite: suite,
            directory: applicationSupport.appending(path: source.applicationSupportFolderName, directoryHint: .isDirectory)
        )
    }

    /// Eigennamen, in beiden Sprachen gleich.
    var name: String { channel == .beta ? "Beta" : "Final" }

    private var defaults: UserDefaults? { UserDefaults(suiteName: defaultsSuite) }
    private var snapshotsDirectory: URL { directory.appending(path: "snapshots", directoryHint: .isDirectory) }

    /// Erst mit einem Ort oder Scan lohnt sich eine Übernahme. Einen Filterbestand legt
    /// jede Version schon beim ersten Start an.
    var hasContent: Bool {
        defaults?.array(forKey: SavedLocationStore.key)?.isEmpty == false
            || !Self.snapshotFiles(in: snapshotsDirectory).isEmpty
    }

    // MARK: - Einstellungen

    /// Schlüssel, unter denen auch bereits veröffentlichte Versionen speichern.
    private enum Key {
        static let customTags = "FileAtlas.customTags"
        static let extensionTags = "FileAtlas.extensionTags"
        static let skippedFolders = "FileAtlas.skippedFolders"
        static let recentScanRoots = "FileAtlas.recentScanRoots"
        static let appearanceMode = "FileAtlas.appearanceMode"
        static let colorTheme = "FileAtlas.colorTheme"
        static let glassOpacity = "FileAtlas.glassOpacity"
        static let language = "FileAtlas.language"
        static let rowDensity = "FileAtlas.rowDensity"
        static let iconDisplayMode = "FileAtlas.iconDisplayMode"
        static let reduceMotion = "FileAtlas.reduceMotion"
        static let showTooltips = "FileAtlas.showTooltips"
        static let autoScanOnLaunchMode = "FileAtlas.autoScanOnLaunchMode"
        static let rescansOnFolderChange = "FileAtlas.rescansOnFolderChange"
        static let compareDuplicates = "FileAtlas.compareDuplicatesAcrossLocations"
        static let showsDuplicateBadges = "FileAtlas.showsDuplicateBadges"
        static let restoreActiveFilter = "FileAtlas.restoreActiveFilterOnLaunch"
        static let automaticUpdateChecks = "FileAtlas.automaticUpdateChecksEnabled"
        static let activePresetIDs = "FileAtlas.activePresetIDs"
        /// Bis 1.11.0 war nur ein Filterset gleichzeitig aktiv.
        static let activePresetID = "FileAtlas.activePresetID"
        static let columnLayout = "FileListColumnCustomization"
    }

    /// Liest die Einstellungen der anderen Version. Was dort nie geändert wurde, fehlt
    /// und bleibt beim Übernehmen unverändert. Der Update-Kanal gehört zur jeweiligen
    /// Version und wird nicht übernommen. Eine beschädigte Datei bricht das Lesen ab.
    func settings() throws -> SettingsBackup {
        guard let defaults else { return SettingsBackup() }
        func bool(_ key: String) -> Bool? { defaults.object(forKey: key) as? Bool }

        let activePresets = defaults.stringArray(forKey: Key.activePresetIDs)
            ?? defaults.string(forKey: Key.activePresetID).map { [$0] }

        return SettingsBackup(
            presets: try decoded([FilterPreset].self, from: "presets.json"),
            alertRules: try decoded([AlertRule].self, from: "alert-rules.json"),
            smartCollections: try decoded([SmartCollection].self, from: "smart-collections.json"),
            customTags: defaults.stringArray(forKey: Key.customTags),
            extensionTags: defaults.dictionary(forKey: Key.extensionTags) as? [String: [String]],
            skippedFolders: defaults.stringArray(forKey: Key.skippedFolders),
            savedLocations: (defaults.array(forKey: SavedLocationStore.key) as? [Data])?
                .compactMap(SavedLocationStore.path(inForeignBookmark:)),
            quickAccess: defaults.stringArray(forKey: Key.recentScanRoots),
            folderBackups: try decoded([BackupConfig].self, from: "backups.json")?.map { config in
                SettingsBackup.FolderBackup(
                    locationPath: config.locationPath,
                    kind: config.kind,
                    schedule: config.schedule,
                    passwordEnabled: config.passwordEnabled,
                    compressionEnabled: config.compressionEnabled,
                    hashManifestEnabled: config.hashManifestEnabled,
                    incrementalEnabled: config.incrementalEnabled,
                    retentionCount: config.retentionCount,
                    sourcePath: config.sourceBookmark.flatMap(SavedLocationStore.path(inForeignBookmark:)),
                    destinationPath: config.destinationBookmark.flatMap(SavedLocationStore.path(inForeignBookmark:))
                )
            },
            preferences: SettingsBackup.Preferences(
                appearanceMode: defaults.string(forKey: Key.appearanceMode),
                colorTheme: defaults.string(forKey: Key.colorTheme),
                glassOpacity: defaults.object(forKey: Key.glassOpacity) as? Double,
                language: defaults.string(forKey: Key.language),
                rowDensity: defaults.string(forKey: Key.rowDensity),
                iconDisplayMode: defaults.string(forKey: Key.iconDisplayMode),
                reduceMotion: bool(Key.reduceMotion),
                showTooltips: bool(Key.showTooltips),
                autoScanOnLaunchMode: defaults.string(forKey: Key.autoScanOnLaunchMode),
                rescansOnFolderChange: bool(Key.rescansOnFolderChange),
                compareDuplicatesAcrossLocations: bool(Key.compareDuplicates),
                showsDuplicateBadges: bool(Key.showsDuplicateBadges),
                restoreActiveFilterOnLaunch: bool(Key.restoreActiveFilter),
                automaticUpdateChecksEnabled: bool(Key.automaticUpdateChecks),
                activePresetIDs: activePresets?.compactMap(UUID.init(uuidString:)),
                columnLayout: defaults.data(forKey: Key.columnLayout)
            )
        )
    }

    private func decoded<Value: Decodable>(_ type: Value.Type, from filename: String) throws -> Value? {
        let url = directory.appending(path: filename)
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return nil }
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    // MARK: - Scans

    /// Kopiert fehlende Scans. Von den automatischen nur die, die FileAtlas je Ordner
    /// behalten würde, von den gesicherten so viele, dass kein eigener verdrängt wird.
    @concurrent
    func copyScans(to destination: URL) async throws -> Int {
        let own = Self.scans(in: destination)
        let ownIDs = Set(own.map(\.snapshot.id))
        let new = Self.scans(in: snapshotsDirectory).filter { !ownIDs.contains($0.snapshot.id) }
        let all = (own + new).map(\.snapshot)

        let outdated = Set(new.filter { $0.snapshot.source == .automatic }.flatMap {
            SnapshotStore.automaticSnapshotsToPrune(matching: $0.snapshot.rootPaths, from: all).map(\.id)
        })
        let freeManualSlots = max(0, SnapshotStore.maxManualSnapshots - own.count { $0.snapshot.source == .manual })
        let manual = new.filter { $0.snapshot.source == .manual }
            .sorted { $0.snapshot.date > $1.snapshot.date }
            .prefix(freeManualSlots)
        let automatic = new.filter { $0.snapshot.source == .automatic && !outdated.contains($0.snapshot.id) }

        for scan in automatic + manual {
            try Data(contentsOf: scan.file).write(
                to: destination.appending(path: "\(scan.snapshot.id.uuidString).json"), options: .atomic
            )
        }
        return automatic.count + manual.count
    }

    private static func snapshotFiles(in directory: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
    }

    /// Alle lesbaren Scans eines Ordners. Die Dateilisten werden gleich wieder verworfen.
    private static func scans(in directory: URL) -> [(file: URL, snapshot: Snapshot)] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return snapshotFiles(in: directory).compactMap { file in
            guard let full = try? decoder.decode(Snapshot.self, from: Data(contentsOf: file)) else { return nil }
            return (file, Snapshot(id: full.id, date: full.date, rootPaths: full.rootPaths, entries: [], source: full.source))
        }
    }
}

// MARK: - Übernehmen

@MainActor
extension ChannelTransfer {
    struct Report: Equatable {
        var scanCount = 0
        var missingFolders: [String] = []
        /// Orte, deren Backup-Zeitplan in dieser App ausgeschaltet ist.
        var pausedSchedules: [String] = []
    }

    /// Übernimmt alles in die laufende App. Eigene Orte, Scans und Ordner-Backups bleiben.
    func run(
        into vm: IndexViewModel,
        appearance: AppearanceManager,
        language: LanguageManager,
        motion: MotionPreferences,
        tooltips: TooltipPreferences,
        backup: BackupManager
    ) async throws -> Report {
        var settings = try settings()
        var report = Report()
        report.scanCount = try await copyScans(to: SnapshotStore.snapshotsDirectory)

        // Zeitpläne bleiben aus, damit nicht beide Versionen dasselbe sichern. Schon
        // eingerichtete Ordner-Backups dieser App behalten ihre Einstellungen.
        settings.folderBackups = settings.folderBackups?.filter { !backup.hasConfig(for: $0.locationPath) }.map {
            var item = $0
            if item.schedule != .off {
                item.schedule = .off
                report.pausedSchedules.append(item.locationPath)
            }
            return item
        }

        let result = try settings.apply(
            to: vm, appearance: appearance, language: language, motion: motion, tooltips: tooltips, backup: backup
        )
        report.missingFolders = result.missingFolders
        vm.showStoredScansIfEmpty()
        return report
    }
}
