import Foundation
import Testing
@testable import FileAtlas

@MainActor
@Suite(.serialized)
struct IndexViewModelTests {
    @Test
    func hugeSizeSearchDoesNotOverflow() {
        #expect(SizeQuery.parse("> 99999999 TB")?.bytes == .max)
        #expect(SizeQuery.parse("< " + String(repeating: "9", count: 400))?.bytes == .max)
        #expect(SizeQuery.parse("> 1,5 KB")?.bytes == 1536)
    }

    @Test
    func rescanWithSameFileCountRefreshesLocationSize() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("a.bin")
        let vm = IndexViewModel()

        try Data(count: 10).write(to: file)
        try await scan(root, with: vm)
        #expect(vm.locationStats(for: root)?.totalSize == 10)

        try Data(count: 25).write(to: file)
        try await scan(root, with: vm)
        #expect(vm.locationStats(for: root)?.totalSize == 25)
    }

    @Test
    func removedLocationIsNoLongerMonitored() async throws {
        let kept = try temporaryDirectory()
        let removed = try temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: kept)
            try? FileManager.default.removeItem(at: removed)
        }
        let vm = IndexViewModel()
        vm.scanRoots = [kept, removed]
        try await scan(kept, with: vm)
        #expect(vm.folderMonitor?.roots == [kept, removed])

        vm.removeRoot(removed)
        #expect(vm.folderMonitor?.roots == [kept])

        vm.removeRoot(kept)
        #expect(vm.folderMonitor == nil)
    }

    @Test
    func manualUpdateCheckShowsDismissedUpdateAgain() throws {
        let vm = IndexViewModel()
        let url = try #require(URL(string: "https://example.com/release"))
        vm.updateCachedRelease(tag: "v999.0", releaseURL: url)
        vm.dismissAvailableUpdate()

        vm.updateCachedRelease(tag: "v999.0", releaseURL: url)
        #expect(vm.availableUpdate == nil)

        vm.updateCachedRelease(tag: "v999.0", releaseURL: url, includingDismissed: true)
        #expect(vm.availableUpdate?.versionTag == "v999.0")
    }

    @Test
    func scanCancelledAtTheEndIsNotStored() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["a.bin", "b.bin"] {
            try Data(repeating: 7, count: 64).write(to: root.appendingPathComponent(name))
        }
        let vm = IndexViewModel()
        vm.startScan(roots: [root])
        for _ in 0..<1_000_000 where vm.entries.count < 2 { await Task.yield() }
        try #require(vm.isScanning && vm.entries.count == 2)

        // Der Main Actor bleibt belegt, bis der fertige Scan auf ihn wartet.
        blockMainActor(seconds: 1)
        vm.cancelScan()
        try await Task.sleep(for: .milliseconds(300))

        // Duplikate werden erst beim Speichern des fertigen Scans markiert.
        #expect(vm.entries.allSatisfy { !$0.isDuplicate })
        #expect(!vm.isScanning)
    }

    private func blockMainActor(seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    private func scan(_ root: URL, with vm: IndexViewModel) async throws {
        vm.startScan(roots: [root])
        for _ in 0..<500 where vm.isScanning { try await Task.sleep(for: .milliseconds(20)) }
        try #require(!vm.isScanning)
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("FileAtlasTests-ViewModel-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let path = try #require(url.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath)
        return URL(fileURLWithPath: path, isDirectory: true)
    }
}
