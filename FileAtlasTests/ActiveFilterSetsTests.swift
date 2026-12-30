import Foundation
import Testing
@testable import FileAtlas

struct ActiveFilterSetsTests {
    private let videos = FilterPreset(name: "Videos", includedExtensions: ["mkv"], appliesToAllFolders: false, scopedFolderPaths: ["/Demo/Serien"])
    private let images = FilterPreset(name: "Bilder", includedExtensions: ["jpg"])
    private let apps = FilterPreset(name: "Apps", extensionWhitelistEnabled: true, extensionWhitelist: ["app"], appliesToAllFolders: false, scopedFolderPaths: ["/Demo/Apps"])
    private let noSamples = FilterPreset(name: "Ohne Text", excludedExtensions: ["txt"])
    private let large = FilterPreset(name: "Groß", minSize: 100)
    private var presets: [FilterPreset] { [videos, images, apps, noSamples, large] }

    private let series = URL(filePath: "/Demo/Serien/")
    private let appsFolder = URL(filePath: "/Demo/Apps/")

    private func active(_ order: FilterPreset...) -> ActiveFilterSets {
        ActiveFilterSets(ids: order.map(\.id))
    }

    /// Welche der Beispieldateien der Ordner zeigt.
    private func shown(_ sets: ActiveFilterSets, in root: URL?) -> [String] {
        let filter = sets.filter(for: root, in: presets)
        return [("film.mkv", 500), ("bild.jpg", 5), ("programm.app", 500), ("notiz.txt", 500)]
            .map { name, size in
                FileEntry(
                    name: name, path: URL(filePath: "/Demo/" + name), size: Int64(size), created: .distantPast,
                    modified: .distantPast, fileExtension: String(name.suffix(3)), isDirectory: false
                )
            }
            .filter(filter.allows).map(\.name)
    }

    @Test
    func filterSetsForTheSameFolderAddToEachOther() {
        var sets = ActiveFilterSets()
        sets.activate(videos.id)
        #expect(shown(sets, in: series) == ["film.mkv"])
        sets.activate(images.id)
        #expect(shown(sets, in: series) == ["film.mkv", "bild.jpg"])
        #expect(sets.filter(for: series, in: presets).name == "Videos, Bilder")
        sets.deactivate(videos.id)
        #expect(shown(sets, in: series) == ["bild.jpg"])
        sets.deactivate(images.id)
        #expect(sets.filter(for: series, in: presets).isEmpty)
        #expect(shown(sets, in: series).count == 4)
    }

    @Test
    func filterSetsApplyOnlyToTheirFolders() {
        let sets = active(videos, images, apps)
        #expect(shown(sets, in: series) == ["film.mkv", "bild.jpg"])
        #expect(shown(sets, in: appsFolder) == ["bild.jpg", "programm.app"])
        #expect(shown(sets, in: URL(filePath: "/Demo/Andere/")) == ["bild.jpg"])
        #expect(shown(sets, in: nil) == ["bild.jpg"])
    }

    @Test
    func hidingFilterSetsAlwaysApply() {
        #expect(shown(active(noSamples), in: series) == ["film.mkv", "bild.jpg", "programm.app"])
        #expect(shown(active(noSamples, large), in: series) == ["film.mkv", "programm.app"])
        #expect(shown(active(videos, images, large), in: series) == ["film.mkv"])
    }

    @Test
    func deletedAndReplacedFilterSetsAreHandled() {
        var sets = active(apps, videos, videos)
        sets.removeDeleted(in: [videos])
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
