import Foundation
import Testing
@testable import FileAtlas

/// Sortieren über die Spaltenüberschriften.
@MainActor
@Suite(.serialized)
struct ColumnSortTests {
    @Test
    func everyColumnSortsInBothDirectionsWithTheNameAsTieBreaker() async throws {
        let (vm, root) = try await scannedModel()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(names(vm) == ["a2.txt", "a10.TXT", "b.pdf", "Ordner"])

        #expect(try await sorted(vm, .name, .descending) == ["Ordner", "b.pdf", "a10.TXT", "a2.txt"])
        // Ordner zuerst, „TXT“ und „txt“ sind dieselbe Art.
        #expect(try await sorted(vm, .type, .ascending) == ["Ordner", "b.pdf", "a2.txt", "a10.TXT"])
        #expect(try await sorted(vm, .type, .descending) == ["a2.txt", "a10.TXT", "b.pdf", "Ordner"])
        #expect(try await sorted(vm, .size, .ascending) == ["Ordner", "a2.txt", "b.pdf", "a10.TXT"])
        // Gleich große Dateien bleiben auch absteigend nach Name geordnet.
        #expect(try await sorted(vm, .size, .descending) == ["a10.TXT", "a2.txt", "b.pdf", "Ordner"])
        #expect(try await sorted(vm, .modified, .ascending) == ["b.pdf", "a10.TXT", "a2.txt", "Ordner"])
        #expect(try await sorted(vm, .modified, .descending) == ["Ordner", "a2.txt", "a10.TXT", "b.pdf"])
    }

    @Test
    func theChosenOrderSurvivesFiltersAndTheNextScan() async throws {
        let (vm, root) = try await scannedModel()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try await sorted(vm, .size, .descending)

        vm.dateFrom = .distantPast
        #expect(names(vm) == ["a10.TXT", "a2.txt", "b.pdf", "Ordner"])

        try Data(count: 500).write(to: root.appendingPathComponent("c.bin"))
        vm.startScan(roots: [root])
        try await waitForScan(vm)
        #expect(names(vm) == ["c.bin", "a10.TXT", "a2.txt", "b.pdf", "Ordner"])
    }

    @Test
    func sortingDuringAScanAppliesAtTheEnd() async throws {
        let (vm, root) = try await scannedModel()
        defer { try? FileManager.default.removeItem(at: root) }
        vm.startScan(roots: [root])
        vm.sort(by: .size, direction: .descending)
        try await waitForScan(vm)
        #expect(names(vm) == ["a10.TXT", "a2.txt", "b.pdf", "Ordner"])
    }

    @Test
    func onlyTheLastOfSeveralQuickClicksCounts() async throws {
        let (vm, root) = try await scannedModel()
        defer { try? FileManager.default.removeItem(at: root) }
        vm.sort(by: .size, direction: .ascending)
        vm.sort(by: .size, direction: .descending)
        #expect(try await sorted(vm, .modified, .ascending) == ["b.pdf", "a10.TXT", "a2.txt", "Ordner"])
        try await Task.sleep(for: .milliseconds(200))
        #expect(names(vm) == ["b.pdf", "a10.TXT", "a2.txt", "Ordner"])
    }

    private func scannedModel() async throws -> (IndexViewModel, URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FileAtlasTests.\(UUID().uuidString)", isDirectory: true)
        let folder = root.appendingPathComponent("Ordner", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, file) in [("b.pdf", 10), ("a10.TXT", 100), ("a2.txt", 10)].enumerated() {
            let url = root.appendingPathComponent(file.0)
            try Data(count: file.1).write(to: url)
            try setDate(1_000 * Double(index + 1), of: url)
        }
        try setDate(9_000, of: folder)
        let vm = IndexViewModel()
        vm.setActivePresets([])
        vm.startScan(roots: [root])
        try await waitForScan(vm)
        return (vm, root)
    }

    private func setDate(_ seconds: Double, of url: URL) throws {
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 1_700_000_000 + seconds)], ofItemAtPath: url.path)
    }

    private func waitForScan(_ vm: IndexViewModel) async throws {
        for _ in 0..<500 where vm.isScanning { try await Task.sleep(for: .milliseconds(10)) }
        try #require(!vm.isScanning)
    }

    private func names(_ vm: IndexViewModel) -> [String] { vm.displayedEntries.map(\.name) }

    private func sorted(_ vm: IndexViewModel, _ field: SortField, _ direction: SortDirection) async throws -> [String] {
        let revision = vm.displayedEntriesRevision
        vm.sort(by: field, direction: direction)
        for _ in 0..<500 where vm.displayedEntriesRevision == revision { try await Task.sleep(for: .milliseconds(5)) }
        return names(vm)
    }
}
