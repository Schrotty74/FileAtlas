import Foundation
import Testing
@testable import FileAtlas

struct ActiveFilterSetsTests {
    private let apps = FilterPreset(name: "Apps", appliesToAllFolders: false, scopedFolderPaths: ["/Demo/Apps"])
    private let videos = FilterPreset(name: "Videos", appliesToAllFolders: false, scopedFolderPaths: ["/Demo/Videos"])
    private let both = FilterPreset(name: "Beide", appliesToAllFolders: false, scopedFolderPaths: ["/Demo/Apps", "/Demo/Videos"])
    private let everywhere = FilterPreset(name: "Überall")
    private let everywhere2 = FilterPreset(name: "Überall 2")
    private var presets: [FilterPreset] { [apps, videos, both, everywhere, everywhere2] }

    private let appsFolder = URL(filePath: "/Demo/Apps/")
    private let videosFolder = URL(filePath: "/Demo/Videos/")
    private let otherFolder = URL(filePath: "/Demo/Andere/")

    private func active(_ order: FilterPreset...) -> ActiveFilterSets {
        var sets = ActiveFilterSets()
        for preset in order { sets.activate(preset.id, in: presets) }
        return sets
    }

    @Test
    func filterSetsForDifferentFoldersStayActiveTogether() {
        var sets = active(apps, videos)
        #expect(sets.ids == [apps.id, videos.id])
        #expect(sets.preset(for: appsFolder, in: presets) == apps)
        #expect(sets.preset(for: videosFolder, in: presets) == videos)
        #expect(sets.preset(for: otherFolder, in: presets) == nil)
        #expect(sets.preset(for: nil, in: presets) == nil)

        sets.deactivate(videos.id)
        #expect(sets.ids == [apps.id])
    }

    @Test
    func newerFilterSetReplacesOlderOneOnlyWhereItApplies() {
        // Wird überall ersetzt und deshalb ausgeschaltet.
        #expect(active(apps, both).ids == [both.id])

        // Wirkt noch in einem der beiden Ordner.
        let sets = active(both, apps)
        #expect(sets.ids == [both.id, apps.id])
        #expect(sets.preset(for: appsFolder, in: presets) == apps)
        #expect(sets.preset(for: videosFolder, in: presets) == both)
    }

    @Test
    func filterSetForAllFoldersAppliesWhereNoFolderFilterIsActive() {
        let sets = active(apps, everywhere)
        #expect(sets.preset(for: appsFolder, in: presets) == apps)
        #expect(sets.preset(for: videosFolder, in: presets) == everywhere)
        #expect(sets.preset(for: nil, in: presets) == everywhere)
        #expect(active(everywhere, everywhere2).ids == [everywhere2.id])
    }

    @Test
    func deletedAndReplacedFilterSetsAreHandled() {
        var sets = active(apps, videos)
        sets.removeReplaced(in: [videos])
        #expect(sets.ids == [videos.id])

        let newID = UUID()
        sets.replace(videos.id, with: newID)
        #expect(sets.ids == [newID])
    }

    @Test
    func olderBackupWithSingleActiveFilterSetIsStillReadable() throws {
        let id = UUID()
        let json = #"{"format":"FileAtlas.settings","version":1,"preferences":{"activePresetID":"\#(id.uuidString)"}}"#
        let preferences = try #require(try SettingsBackup.decoded(from: Data(json.utf8)).preferences)
        #expect(preferences.activePresetID == id)
        #expect(preferences.activePresetIDs == nil)
    }
}
