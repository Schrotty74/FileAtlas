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

    /// macOS verarbeitet die Klicks hier nicht, also wie bei einem Doppelklick oder einer kleinen Mausbewegung.
    @Test
    func aClickIgnoredByMacOSStillSorts() async throws {
        let list = try await makeList(fileCount: 40)
        defer { list.close() }

        try list.press(column: 4)
        try await list.wait { $0.vm.sortField == .size && $0.vm.sortDirection == .ascending }
        try list.press(column: 4, movedBy: 4)
        try await list.wait { $0.vm.sortDirection == .descending }

        // Verschieben, Spaltenrand und Spalten ohne Sortierung.
        try list.press(column: 4, movedBy: 20)
        try list.press(column: 4, atEdge: true)
        try list.press(column: 2)
        try await Task.sleep(for: .milliseconds(200))
        #expect(list.vm.sortField == .size)
        #expect(list.vm.sortDirection == .descending)
    }

    @Test
    func aClickHandledByMacOSSortsOnlyOnce() async throws {
        let list = try await makeList(fileCount: 40)
        defer { list.close() }

        try list.press(column: 4) { try list.clickSizeHeader() }
        try await Task.sleep(for: .milliseconds(200))
        #expect(list.vm.sortField == .size)
        #expect(list.vm.sortDirection == .ascending)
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
        try await list.wait { $0.isReadyForClicks }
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
        // Wie AppKit bei einem Klick. Künstliche Mausklicks kommen nicht auf jedem Rechner an.
        let table = try #require(table)
        let column = try #require(table.tableColumns.dropFirst(4).first?.sortDescriptorPrototype)
        let current = table.sortDescriptors.first
        let next = current?.key == column.key ? current?.reversedSortDescriptor as? NSSortDescriptor : column
        table.sortDescriptors = [try #require(next)]
    }

    /// Meldet Drücken und Loslassen nur an `HeaderClickHelper`.
    func press(
        column: Int, movedBy distance: CGFloat = 0, atEdge: Bool = false, macOS: () throws -> Void = {}
    ) throws {
        let header = try #require(table?.headerView)
        let helper = try #require(window.contentView.flatMap(probe)).headerClicks
        let rect = header.headerRect(ofColumn: column)
        let point = header.convert(NSPoint(x: atEdge ? rect.maxX - 1 : rect.midX, y: rect.midY), to: nil)
        func event(_ type: NSEvent.EventType, x: CGFloat) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: x, y: point.y), modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        helper.handle(try event(.leftMouseDown, x: point.x))
        helper.handle(try event(.leftMouseUp, x: point.x + distance))
        try macOS()
    }

    var isReadyForClicks: Bool { table != nil && window.contentView.flatMap(probe)?.tableView === table }

    private func probe(in view: NSView) -> GlassTableRowBackgroundProbe? {
        (view as? GlassTableRowBackgroundProbe) ?? view.subviews.lazy.compactMap { probe(in: $0) }.first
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
