//
//  SettingsBackup.swift
//  FileAtlas
//
//  Sicherungsdatei für alle Einstellungen oder nur für Filtersets. Enthält bewusst
//  keine Scans, Passwörter oder Bookmarks. Ordner stehen als Pfad in der Datei und
//  werden beim Import neu verknüpft, wenn sie vorhanden sind.
//

import Foundation

nonisolated struct SettingsBackup: Codable, Equatable, Sendable {
    static let formatIdentifier = "FileAtlas.settings"
    static let currentVersion = 1

    /// Alle Werte sind optional: Was in der Datei fehlt, bleibt beim Import unverändert.
    struct Preferences: Codable, Equatable, Sendable {
        var appearanceMode: String?
        var colorTheme: String?
        var glassOpacity: Double?
        var language: String?
        var rowDensity: String?
        var iconDisplayMode: String?
        var reduceMotion: Bool?
        var showTooltips: Bool?
        var autoScanOnLaunchMode: String?
        var rescansOnFolderChange: Bool?
        var compareDuplicatesAcrossLocations: Bool?
        var showsDuplicateBadges: Bool?
        var restoreActiveFilterOnLaunch: Bool?
        var automaticUpdateChecksEnabled: Bool?
        var updateReleaseChannel: String?
        var activePresetIDs: [UUID]?
        /// Nur in älteren Sicherungen mit einem einzigen aktiven Filterset.
        var activePresetID: UUID?
        var columnLayout: Data?
    }

    /// Backup-Einstellungen eines Ortes ohne Verlauf und Passwort.
    struct FolderBackup: Codable, Equatable, Sendable {
        var locationPath: String
        var kind: BackupKind
        var schedule: BackupSchedule
        var passwordEnabled: Bool
        var compressionEnabled: Bool
        var hashManifestEnabled: Bool
        var incrementalEnabled: Bool
        var retentionCount: Int
        var sourcePath: String?
        var destinationPath: String?
    }

    /// Was beim Import nicht vollständig übernommen werden konnte.
    struct ImportReport: Equatable, Sendable {
        var missingFolders: [String] = []
        /// Orte, deren Zeitplan aus bleibt, weil Backup-Passwort oder Quelle fehlt.
        var pausedSchedules: [String] = []
    }

    enum ReadError: Error, Equatable {
        case notASettingsFile
        case newerVersion
    }

    var format = Self.formatIdentifier
    var version = Self.currentVersion
    var createdAt: Date? = nil
    var presets: [FilterPreset]? = nil
    var alertRules: [AlertRule]? = nil
    var smartCollections: [SmartCollection]? = nil
    var customTags: [String]? = nil
    var extensionTags: [String: [String]]? = nil
    var skippedFolders: [String]? = nil
    var savedLocations: [String]? = nil
    var quickAccess: [String]? = nil
    var folderBackups: [FolderBackup]? = nil
    var preferences: Preferences? = nil

    /// Reine Filterdateien ergänzen die vorhandenen Filtersets, statt sie zu ersetzen.
    var containsOnlyPresets: Bool {
        self == SettingsBackup(version: version, createdAt: createdAt, presets: presets) && presets?.isEmpty == false
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    /// Liest eine Sicherungsdatei. Eine von Hand kopierte `presets.json` wird ebenfalls
    /// als reine Filterdatei angenommen.
    static func decoded(from data: Data) throws -> SettingsBackup {
        struct Header: Decodable {
            let format: String
            let version: Int
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let header = try? decoder.decode(Header.self, from: data), header.format == formatIdentifier {
            guard header.version <= currentVersion else { throw ReadError.newerVersion }
            guard let backup = try? decoder.decode(SettingsBackup.self, from: data) else {
                throw ReadError.notASettingsFile
            }
            return backup
        }

        // `includedExtensions` unterscheidet Filtersets von Regeln und Sammlungen,
        // die sich sonst ebenfalls als Filterset lesen ließen.
        if let objects = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
           !objects.isEmpty,
           objects.allSatisfy({ $0["includedExtensions"] != nil }),
           let presets = try? decoder.decode([FilterPreset].self, from: data) {
            return SettingsBackup(presets: presets)
        }
        throw ReadError.notASettingsFile
    }
}

@MainActor
extension SettingsBackup {
    static let columnLayoutKey = "FileListColumnCustomization"

    /// Fasst die aktuellen Einstellungen der App zusammen.
    init(
        capturing vm: IndexViewModel,
        appearance: AppearanceManager,
        language: LanguageManager,
        motion: MotionPreferences,
        tooltips: TooltipPreferences,
        backup: BackupManager
    ) {
        self.init(
            createdAt: Date(),
            presets: vm.presets,
            alertRules: vm.alertRules,
            smartCollections: vm.smartCollections,
            customTags: vm.customTags.map(\.title),
            extensionTags: vm.extensionTags.mapValues { $0.map(\.title).sorted() },
            skippedFolders: vm.skippedFolderNames,
            savedLocations: vm.scanRoots.map { $0.path(percentEncoded: false) },
            quickAccess: vm.recentScanRoots.map { $0.path(percentEncoded: false) },
            folderBackups: backup.exportedFolderSettings(),
            preferences: Preferences(
                appearanceMode: appearance.mode.rawValue,
                colorTheme: appearance.colorTheme.rawValue,
                glassOpacity: appearance.glassOpacity,
                language: language.language.rawValue,
                rowDensity: vm.rowDensity.rawValue,
                iconDisplayMode: vm.iconDisplayMode.rawValue,
                reduceMotion: motion.reduceMotion,
                showTooltips: tooltips.showTooltips,
                autoScanOnLaunchMode: vm.autoScanOnLaunchMode.rawValue,
                rescansOnFolderChange: vm.rescansOnFolderChange,
                compareDuplicatesAcrossLocations: vm.compareDuplicatesAcrossLocations,
                showsDuplicateBadges: vm.showsDuplicateBadges,
                restoreActiveFilterOnLaunch: vm.restoreActiveFilterOnLaunch,
                automaticUpdateChecksEnabled: vm.automaticUpdateChecksEnabled,
                updateReleaseChannel: vm.updateReleaseChannel.rawValue,
                activePresetIDs: vm.activeFilterSets.ids,
                columnLayout: UserDefaults.standard.data(forKey: Self.columnLayoutKey)
            )
        )
    }

    /// Ersetzt die aktuellen Einstellungen. Unbekannte Werte werden übersprungen.
    func apply(
        to vm: IndexViewModel,
        appearance: AppearanceManager,
        language: LanguageManager,
        motion: MotionPreferences,
        tooltips: TooltipPreferences,
        backup: BackupManager
    ) throws -> ImportReport {
        if containsOnlyPresets {
            try vm.mergePresets(presets ?? [])
            return ImportReport()
        }

        // Zuerst der Teil, der beim Schreiben fehlschlagen kann.
        try vm.replaceUserDefinitions(from: self)

        var report = ImportReport()
        report.missingFolders = vm.addSavedLocations(savedLocations ?? [])
        if let quickAccess { vm.replaceQuickAccess(quickAccess) }
        if let folderBackups {
            let result = backup.importFolderSettings(folderBackups)
            report.missingFolders += result.missingFolders.filter { !report.missingFolders.contains($0) }
            report.pausedSchedules = result.pausedSchedules
        }

        guard let preferences else { return report }
        if let value = preferences.appearanceMode.flatMap(AppearanceMode.init(rawValue:)) { appearance.mode = value }
        if let value = preferences.colorTheme.flatMap(ColorTheme.init(rawValue:)) { appearance.colorTheme = value }
        if let value = preferences.glassOpacity { appearance.glassOpacity = min(max(value, 0), 1) }
        if let value = preferences.language.flatMap(AppLanguage.init(rawValue:)) { language.language = value }
        if let value = preferences.rowDensity.flatMap(FileRowDensity.init(rawValue:)) { vm.rowDensity = value }
        if let value = preferences.iconDisplayMode.flatMap(IconDisplayMode.init(rawValue:)) { vm.iconDisplayMode = value }
        if let value = preferences.reduceMotion { motion.reduceMotion = value }
        if let value = preferences.showTooltips { tooltips.showTooltips = value }
        if let value = preferences.autoScanOnLaunchMode.flatMap(AutoScanOnLaunchMode.init(rawValue:)) { vm.autoScanOnLaunchMode = value }
        if let value = preferences.rescansOnFolderChange { vm.rescansOnFolderChange = value }
        if let value = preferences.compareDuplicatesAcrossLocations { vm.compareDuplicatesAcrossLocations = value }
        if let value = preferences.showsDuplicateBadges { vm.showsDuplicateBadges = value }
        if let value = preferences.restoreActiveFilterOnLaunch { vm.restoreActiveFilterOnLaunch = value }
        if let value = preferences.automaticUpdateChecksEnabled { vm.automaticUpdateChecksEnabled = value }
        if let value = preferences.updateReleaseChannel.flatMap(UpdateReleaseChannel.init(rawValue:)) { vm.updateReleaseChannel = value }
        if let value = preferences.columnLayout { UserDefaults.standard.set(value, forKey: Self.columnLayoutKey) }
        if let ids = preferences.activePresetIDs ?? preferences.activePresetID.map({ [$0] }) {
            vm.setActivePresets(ids)
        }
        return report
    }
}
