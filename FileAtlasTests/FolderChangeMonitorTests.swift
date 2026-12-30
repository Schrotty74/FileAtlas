import Foundation
import Testing
@testable import FileAtlas

@MainActor
@Suite("Folder change monitor")
struct FolderChangeMonitorTests {
    @Test("Reports changes, and nothing after it was stopped")
    func reportsUntilStopped() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var count = 0
        let monitor = FolderChangeMonitor(roots: [folder]) { count += 1 }
        monitor.start()
        try await waitUntil(writingTo: folder) { count > 0 }
        #expect(count > 0)

        monitor.stop()
        // Eine Meldung von vor dem Stopp kann noch auf dem Main Actor warten.
        try await Task.sleep(for: .milliseconds(200))
        let countAfterStop = count
        try Data().write(to: folder.appending(path: "after-stop.txt"))
        try await Task.sleep(for: .seconds(1.5))
        #expect(count == countAfterStop)
    }

    @Test("Can be stopped and released while events arrive")
    func stopsWhileEventsArrive() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var count = 0
        var monitors = (0..<150).map { _ in FolderChangeMonitor(roots: [folder]) { count += 1 } }
        monitors.forEach { $0.start() }
        // Sobald die ersten Meldungen eintreffen, treffen auch die der übrigen Monitore ein.
        try await waitUntil(writingTo: folder) { count > 0 }
        while let monitor = monitors.popLast() {
            monitor.stop()
        }
        #expect(count > 0)
        #expect(monitors.isEmpty)
    }

    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "FileAtlasTests-FolderMonitor-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.resolvingSymlinksInPath()
    }

    private func waitUntil(writingTo folder: URL, _ condition: () -> Bool) async throws {
        for index in 0..<500 where !condition() {
            try Data().write(to: folder.appending(path: "file-\(index).txt"))
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
