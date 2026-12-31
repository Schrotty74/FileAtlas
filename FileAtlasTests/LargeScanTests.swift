import Foundation
import Testing
@testable import FileAtlas

/// Scans mit vielen Dateien bei ausgewähltem Ort.
@MainActor
@Suite(.serialized)
struct LargeScanTests {
    @Test
    func largeScanOnlyAppendsToAShortenedList() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try makeFiles(count: 30_000, in: root)
        let vm = IndexViewModel()
        vm.setActivePresets([])
        vm.startScan(roots: [root])

        // Bedienbar bleibt die App, weil sie die Liste beim Scannen kürzt und nur unten ergänzt.
        // Das gilt auf jedem Rechner, eine Zeitmessung hinge auch von dessen Auslastung ab.
        let start = ContinuousClock.now
        var shown: [FileEntry.ID] = []
        var revision = vm.displayedEntriesRevision
        var sawShortenedList = false
        while vm.isScanning, start.duration(to: .now) < .seconds(300) {
            try await Task.sleep(for: .milliseconds(10))
            // Unten stehen immer alle Treffer, auch wenn die Liste noch gekürzt ist.
            #expect(vm.matchCount == vm.entries.count)
            guard vm.displayedEntriesRevision != revision else { continue }
            revision = vm.displayedEntriesRevision
            // Am Ende erscheint einmal die vollständige, sortierte Liste.
            if vm.withheldScanCount == 0, vm.displayedEntries.count == 30_030 { continue }
            let ids = vm.displayedEntries.map(\.id)
            #expect(ids.count <= IndexViewModel.scanDisplayLimit)
            #expect(ids.starts(with: shown))
            shown = ids
            if vm.withheldScanCount > 0 { sawShortenedList = true }
        }

        try #require(!vm.isScanning)
        #expect(vm.selectedScanRoot == root)
        #expect(vm.entries.count == 30_030)
        #expect(vm.displayedEntries.count == 30_030)
        #expect(vm.withheldScanCount == 0)
        // Während des Scans wird nur angehängt, am Ende ist die Liste sortiert.
        #expect(zip(vm.displayedEntries, vm.displayedEntries.dropFirst()).allSatisfy {
            $0.name.localizedStandardCompare($1.name) != .orderedDescending
        })
        #expect(sawShortenedList)
    }

    @Test
    func cancellingALargeRescanRestoresTheLastList() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try makeFiles(count: 50, in: root)
        let vm = IndexViewModel()
        vm.setActivePresets([])
        vm.startScan(roots: [root])
        for _ in 0..<500 where vm.isScanning { try await Task.sleep(for: .milliseconds(20)) }
        let before = Set(vm.displayedEntries.map(\.id))

        try makeFiles(count: 30_000, in: root)
        vm.startScan(roots: [root])
        for _ in 0..<2_000 where vm.entries.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        try #require(vm.isScanning && !vm.entries.isEmpty)
        vm.cancelScan()

        #expect(!vm.isScanning)
        #expect(Set(vm.displayedEntries.map(\.id)) == before)
        try await Task.sleep(for: .milliseconds(500))
        #expect(Set(vm.displayedEntries.map(\.id)) == before)
    }

    @Test
    func scannerDeliversTheSamePathAsTheFileSystem() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Übung", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(count: 1).write(to: folder.appendingPathComponent("a.bin"))
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("link.bin"), withDestinationURL: folder.appendingPathComponent("a.bin"))
        let linkedRoot = root.deletingLastPathComponent().appendingPathComponent("\(root.lastPathComponent)-link")
        try FileManager.default.createSymbolicLink(at: linkedRoot, withDestinationURL: root)
        defer { try? FileManager.default.removeItem(at: linkedRoot) }

        for scanned in [root, linkedRoot.appendingPathComponent("Übung", isDirectory: true)] {
            var entries: [FileEntry] = []
            for await case .found(let entry) in IndexEngine().scan(roots: [scanned]) { entries.append(entry) }
            #expect(!entries.isEmpty)
            for entry in entries {
                #expect(entry.resolvedPath == entry.path.resolvedLocationPath)
            }
            #expect(IndexViewModel.entries(entries, inside: [scanned]).count == entries.count)
        }
    }

    @Test
    func resolvedPathIsNotPartOfSavedScans() throws {
        let entry = FileEntry(
            name: "a.bin", path: URL(fileURLWithPath: "/tmp/a.bin"), size: 1, created: .now, modified: .now,
            fileExtension: "bin", isDirectory: false)
        var resolved = entry
        resolved.resolvedPath = "/tmp/a.bin"
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(try encoder.encode(resolved) == encoder.encode(entry))
    }

    @Test
    func onlyLargeReorderingRebuildsTheList() {
        let entries = (0..<5_000).map { index in
            FileEntry(
                name: "\(index)", path: URL(fileURLWithPath: "/tmp/\(index)"), size: 1, created: .now,
                modified: .now, fileExtension: "", isDirectory: false)
        }
        var withoutOne = entries
        withoutOne.remove(at: 2_500)

        #expect(IndexViewModel.changedRowCount(from: entries, to: entries) == 0)
        #expect(IndexViewModel.changedRowCount(from: entries, to: withoutOne) == 1)
        #expect(IndexViewModel.changedRowCount(from: entries, to: entries.reversed()) == 5_000)
        #expect(IndexViewModel.changedRowCount(from: [], to: entries) == 5_000)
        #expect(IndexViewModel.changedRowCount(from: [], to: []) == 0)
    }

    @Test
    func sortingALargeListKeepsTheAppResponsive() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try makeFiles(count: 30_000, in: root)
        let vm = IndexViewModel()
        vm.setActivePresets([])
        vm.startScan(roots: [root])
        for _ in 0..<3_000 where vm.isScanning { try await Task.sleep(for: .milliseconds(20)) }
        try #require(!vm.isScanning)

        // Die alte Liste bleibt stehen, bis das Ergebnis aus dem Hintergrund kommt. Eine Zeitmessung
        // hinge von der Auslastung des Rechners ab.
        let revision = vm.displayedEntriesRevision
        vm.sort(by: .name, direction: .descending)
        #expect(vm.displayedEntriesRevision == revision)
        for _ in 0..<6_000 where vm.displayedEntriesRevision == revision { try await Task.sleep(for: .milliseconds(10)) }

        #expect(vm.displayedEntries.count == 30_030)
        #expect(zip(vm.displayedEntries, vm.displayedEntries.dropFirst()).allSatisfy {
            $0.name.localizedStandardCompare($1.name) != .orderedAscending
        })
    }

    @Test
    func changingToALargeLocationSortsInTheBackground() async throws {
        let large = try temporaryDirectory()
        let small = try temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: large)
            try? FileManager.default.removeItem(at: small)
        }
        try makeFiles(count: 5_000, in: large)
        try Data(count: 1).write(to: small.appendingPathComponent("klein.txt"))
        let vm = IndexViewModel()
        vm.setActivePresets([])
        vm.startScan(roots: [large, small])
        for _ in 0..<6_000 where vm.isScanning { try await Task.sleep(for: .milliseconds(10)) }
        try #require(!vm.isScanning)

        vm.selectOrScanRoot(small)
        #expect(vm.displayedEntries.map(\.name) == ["klein.txt"])
        vm.selectOrScanRoot(large)
        #expect(vm.selectedScanRoot == large)
        #expect(vm.displayedEntries.count == 1)
        // Ein Klick auf eine Überschrift währenddessen gilt schon für den neuen Ort.
        vm.sort(by: .name, direction: .descending)
        for _ in 0..<6_000 where vm.displayedEntries.count == 1 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(vm.displayedEntries.count == 5_005)
        #expect(zip(vm.displayedEntries, vm.displayedEntries.dropFirst()).allSatisfy {
            $0.name.localizedStandardCompare($1.name) != .orderedAscending
        })

        // Schnell zurück: Das verspätete Ergebnis des großen Orts darf nicht mehr erscheinen.
        vm.selectOrScanRoot(large)
        vm.selectOrScanRoot(small)
        try await Task.sleep(for: .milliseconds(500))
        #expect(vm.displayedEntries.map(\.name) == ["klein.txt"])
    }

    private func makeFiles(count: Int, in root: URL) throws {
        for folder in 0..<max(1, count / 1_000) {
            let directory = root.appendingPathComponent("ordner-\(folder)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for file in 0..<min(1_000, count) {
                _ = FileManager.default.createFile(
                    atPath: directory.path(percentEncoded: false) + "datei-\(file).txt", contents: nil)
            }
        }
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("FileAtlasTests-LargeScan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let path = try #require(url.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath)
        return URL(fileURLWithPath: path, isDirectory: true)
    }
}
