import Foundation
import Testing
@testable import FileAtlas

struct SettingsBackupTests {
    @Test
    func roundTripKeepsAllDefinitions() throws {
        let original = SettingsBackup(
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            presets: [FilterPreset(name: "Demo", includedExtensions: ["mkv"], scopedFolderPaths: ["/Catalog/Demo"], minSize: 5)],
            alertRules: [AlertRule(name: "Groß", minimumSize: 10, action: .addToCleanupQueue)],
            smartCollections: [SmartCollection(name: "Neu", modifiedWithinDays: 7)],
            customTags: ["Archiv"],
            extensionTags: ["mkv": ["Archiv"]],
            skippedFolders: ["Cache"],
            savedLocations: ["/Catalog/Demo/"],
            folderBackups: [.init(
                locationPath: "/Catalog/Demo/", kind: .both, schedule: .daily, passwordEnabled: true,
                compressionEnabled: true, hashManifestEnabled: false, incrementalEnabled: false,
                retentionCount: 3, destinationPath: "/Catalog/Ziel/"
            )],
            preferences: .init(colorTheme: "glass", glassOpacity: 0.25, showTooltips: false, activePresetIDs: [UUID(), UUID()])
        )
        #expect(!original.containsOnlyPresets)
        #expect(try SettingsBackup.decoded(from: original.encoded()) == original)
    }

    @Test
    func plainPresetFileImportsOnlyFilterSets() throws {
        let presets = [FilterPreset(name: "Demo", includedExtensions: ["app"])]
        let backup = try SettingsBackup.decoded(from: JSONEncoder().encode(presets))
        #expect(backup == SettingsBackup(presets: presets))
        #expect(backup.containsOnlyPresets)
    }

    @Test
    func rejectsForeignAndNewerFiles() throws {
        let rules = try JSONEncoder().encode([AlertRule(name: "Regel", minimumSize: 1)])
        for data in [Data("{}".utf8), Data("[]".utf8), Data("kein JSON".utf8), rules] {
            #expect(throws: SettingsBackup.ReadError.notASettingsFile) { try SettingsBackup.decoded(from: data) }
        }
        let newer = try SettingsBackup(version: 2).encoded()
        #expect(throws: SettingsBackup.ReadError.newerVersion) { try SettingsBackup.decoded(from: newer) }
    }
}
