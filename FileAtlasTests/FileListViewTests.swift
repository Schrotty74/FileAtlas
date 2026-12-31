import AppKit
import SwiftUI
import Testing
@testable import FileAtlas

/// Die echte Dateiliste in einem Fenster: Klicks auf Überschriften, Auswahl und Scrollposition.
/// Kurze Listen erkennen Zeilen an der Datei, lange an der Position.
@MainActor
@Suite(.serialized)
struct FileListViewTests {
    @Test(arguments: [40, 2_500])
    func everyClickOnAColumnHeaderTurnsTheOrderAround(fileCount: Int) async throws {
        let list = try await makeList(fileCount: fileCount)
        defer { list.close() }

        try list.clickSizeHeader()
        #expect(list.vm.sortField == .size)
        #expect(list.vm.sortDirection == .ascending)
        // Ohne Pause: Die erste Sortierung läuft noch.
        try list.clickSizeHeader()
        #expect(list.vm.sortDirection == .descending)
        try await list.wait { $0.vm.displayedEntries.first?.size == Int64(min(fileCount, 97) - 1) }
        try list.clickSizeHeader()
        #expect(list.vm.sortDirection == .ascending)
        try await list.wait { $0.vm.displayedEntries.first?.size == 0 }
    }

    @Test(arguments: [40, 2_500])
    func theSelectedFileStaysSelectedWhenItMoves(fileCount: Int) async throws {
        let list = try await makeList(fileCount: fileCount)
        defer { list.close() }
        let table = try #require(list.table)

        table.selectRowIndexes([3], byExtendingSelection: false)
        try await list.wait { $0.vm.selection == [$0.vm.displayedEntries[3].id] }
        let selection = list.vm.selection

        list.vm.sort(by: .name, direction: .descending)
        try await list.wait { $0.table?.selectedRowIndexes == [fileCount - 4] }
        #expect(list.vm.displayedEntries[fileCount - 4].name == "datei-00003.txt")
        #expect(list.vm.selection == selection)
    }

    @Test
    func aLongListKeepsItsTableAndStartsAtTheTopAfterSorting() async throws {
        let list = try await makeList(fileCount: 2_500)
        defer { list.close() }
        let table = try #require(list.table)
        table.scrollRowToVisible(1_500)
        try await list.wait { $0.firstVisibleRow > 1_000 }

        list.vm.sort(by: .name, direction: .descending)
        try await list.wait { $0.vm.displayedEntries.first?.name == "datei-02499.txt" && $0.firstVisibleRow == 0 }
        // Ein Neuaufbau der Tabelle machte jeden Klick träge.
        #expect(list.table === table)
    }

    private func makeList(fileCount: Int) async throws -> HostedList {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FileAtlasTests-List-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for index in 0..<fileCount {
            let name = String(format: "datei-%05d.txt", index)
            _ = FileManager.default.createFile(
                atPath: root.appendingPathComponent(name).path(percentEncoded: false), contents: Data(count: index % 97))
        }
        let vm = IndexViewModel()
        vm.setActivePresets([])
        vm.startScan(roots: [root])
        for _ in 0..<6_000 where vm.isScanning { try await Task.sleep(for: .milliseconds(10)) }
        try #require(!vm.isScanning)

        let ui = UIState()
        ui.fileListViewMode = .table
        let view = FileListView()
            .environment(vm)
            .environment(AppearanceManager())
            .environment(LanguageManager())
            .environment(MotionPreferences())
            .environment(TooltipPreferences())
            .environment(ui)
            .environment(BackupManager())
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_000, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.layoutIfNeeded()
        let list = HostedList(vm: vm, window: window, root: root)
        for _ in 0..<1_500 where list.table?.numberOfRows != fileCount { try await Task.sleep(for: .milliseconds(20)) }
        try #require(list.table?.numberOfRows == fileCount)
        return list
    }
}

@MainActor
private struct HostedList {
    let vm: IndexViewModel
    let window: NSWindow
    let root: URL

    var table: NSTableView? { window.contentView.flatMap(firstTable) }

    var firstVisibleRow: Int { table.map { $0.rows(in: $0.visibleRect).location } ?? -1 }

    func clickSizeHeader() throws {
        let header = try #require(table?.headerView)
        let point = header.convert(NSPoint(x: header.headerRect(ofColumn: 4).midX, y: header.bounds.midY), to: nil)
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        // `mouseDown` wartet auf das Loslassen, deshalb liegt es schon bereit.
        NSApp.postEvent(try event(.leftMouseUp), atStart: false)
        header.mouseDown(with: try event(.leftMouseDown))
    }

    /// Großzügige Grenze: Auf langsamen Rechnern dauert alles länger.
    func wait(until condition: (HostedList) -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        for _ in 0..<3_000 where !condition(self) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(condition(self), sourceLocation: sourceLocation)
    }

    func close() {
        window.close()
        try? FileManager.default.removeItem(at: root)
    }

    private func firstTable(in view: NSView) -> NSTableView? {
        (view as? NSTableView) ?? view.subviews.lazy.compactMap { firstTable(in: $0) }.first
    }
}
