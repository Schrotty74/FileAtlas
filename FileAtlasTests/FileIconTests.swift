import AppKit
import Testing
@testable import FileAtlas

/// Symbole der Dateiliste.
struct FileIconTests {
    @Test
    func iconsAreStoredInDisplaySize() async throws {
        let request = SystemFileIconRequest(entry: folder(modified: Date()), pixelSize: 32, isDark: true)
        #expect(SystemFileIconCache.cachedIcon(for: request) == nil)

        let icon = try #require(await SystemFileIconCache.shared.icon(for: request))

        #expect(icon.width == 32 && icon.height == 32)
        #expect(SystemFileIconCache.cachedIcon(for: request) === icon)
    }

    @Test
    func onlyFoldersAndAppsGetTheirOwnIcon() {
        let day = Date(timeIntervalSince1970: 0)
        #expect(key(file("a.txt")) == key(file("b.TXT")))
        #expect(key(file("a.app")) != key(file("b.app")))
        // Ein neu gesetztes Symbol ändert das Datum des Ordners.
        #expect(key(folder(modified: day)) != key(folder(modified: day.addingTimeInterval(1))))
        #expect(key(folder(modified: day)) == key(folder(modified: day)))
    }

    private func key(_ entry: FileEntry) -> String {
        SystemFileIconRequest(entry: entry, pixelSize: 32, isDark: false).key
    }

    private func folder(modified: Date) -> FileEntry {
        FileEntry(
            name: "tmp", path: URL(fileURLWithPath: "/private/tmp"), size: 0, created: modified,
            modified: modified, fileExtension: "", isDirectory: true)
    }

    private func file(_ name: String) -> FileEntry {
        let url = URL(fileURLWithPath: "/tmp/\(name)")
        return FileEntry(
            name: name, path: url, size: 1, created: .distantPast, modified: .distantPast,
            fileExtension: url.pathExtension, isDirectory: false)
    }
}
