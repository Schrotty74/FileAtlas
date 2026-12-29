import Foundation
import Testing
@testable import FileAtlas

@MainActor
struct SavedLocationStoreTests {
    @Test
    func unreachableLocationsStaySavedUntilTheyAreRemoved() throws {
        let suiteName = "FileAtlasTests.SavedLocations.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        // Echter Pfad statt des Symlinks /var: Der lässt sich für fehlende Ordner nicht auflösen.
        let temporaryPath = try #require(
            FileManager.default.temporaryDirectory.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath
        )
        let base = URL(filePath: temporaryPath).appending(path: suiteName, directoryHint: .isDirectory)
        let drive = base.appending(path: "Laufwerk", directoryHint: .isDirectory)
        let other = base.appending(path: "Andere", directoryHint: .isDirectory)
        for url in [drive, other] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: base)
        }

        let store = SavedLocationStore(defaults: defaults)
        func savedCount() -> Int { defaults.array(forKey: SavedLocationStore.key)?.count ?? 0 }

        store.add(drive)
        store.add(other)
        store.add(drive)
        #expect(savedCount() == 2)
        #expect(Set(store.load().map(\.lastPathComponent)) == ["Laufwerk", "Andere"])

        // Laufwerk nicht erreichbar: ausgeblendet, aber weiter gespeichert.
        try FileManager.default.removeItem(at: drive)
        #expect(store.load().map(\.lastPathComponent) == ["Andere"])
        #expect(savedCount() == 2)

        // Wieder da: erscheint ohne erneutes Hinzufügen.
        try FileManager.default.createDirectory(at: drive, withIntermediateDirectories: true)
        #expect(Set(store.load().map(\.lastPathComponent)) == ["Laufwerk", "Andere"])

        // Auch ein nicht erreichbarer Ort lässt sich entfernen.
        try FileManager.default.removeItem(at: drive)
        store.remove(drive)
        #expect(savedCount() == 1)
    }
}
