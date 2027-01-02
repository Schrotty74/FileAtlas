import AppKit
import SwiftUI
import Testing
@testable import FileAtlas

/// Zeilenhöhe und Streifen der Dateitabelle.
@MainActor
struct FileTableRowTests {
    @Test(arguments: [24, 32, 44] as [CGFloat])
    func rowsHaveAFixedHeightAndKeepTheirStripesWhileScrolling(contentHeight: CGFloat) async throws {
        let window = makeWindow(rowHeight: contentHeight, contentHeight: contentHeight)
        let table = try #require(await connectedTable(in: window))

        #expect(!table.usesAutomaticRowHeights)
        // Gleich hoch wie bei automatischer Höhe: Inhalt plus 8 Punkte.
        #expect(table.rect(ofRow: 0).height == contentHeight + 8)

        let clipView = try #require(table.enclosingScrollView?.contentView)
        for jump in 1...5 {
            clipView.scroll(to: NSPoint(x: 0, y: Double(jump) * 1_100))
            // Andere Tests belegen den Hauptthread mitunter länger.
            for _ in 0..<60 where rowsWithWrongStripe(in: table) > 0 {
                try await Task.sleep(for: .milliseconds(50))
            }
            #expect(rowsWithWrongStripe(in: table) == 0)
        }
    }

    /// Dunkle Streifen machen die dunkle Schrift im hellen Glas-Thema unlesbar.
    @Test(arguments: [(NSAppearance.Name.aqua, true), (.darkAqua, false)])
    func glassStripesFollowTheAppearance(name: NSAppearance.Name, isLight: Bool) throws {
        var stripe: NSColor?
        try #require(NSAppearance(named: name)).performAsCurrentDrawingAppearance {
            stripe = GlassTableRowBackgroundProbe.glassColors[1].usingColorSpace(.sRGB)
        }
        #expect((try #require(stripe).brightnessComponent > 0.5) == isLight)
    }

    @Test
    func rowsWithASecondLineKeepTheirAutomaticHeight() async throws {
        let window = makeWindow(rowHeight: 60, contentHeight: nil)
        let table = try #require(await connectedTable(in: window))

        #expect(table.usesAutomaticRowHeights)
        #expect(table.rect(ofRow: 0).height == 68)
    }

    @Test
    func compactListRowsAreFullWidthWithAFixedHeight() async throws {
        let window = makeWindow(rowHeight: 16, contentHeight: 16, isPlainList: true)
        let table = try #require(await connectedTable(in: window))

        #expect(table.style == .plain)
        #expect(!table.usesAutomaticRowHeights)
        #expect(table.rect(ofRow: 0).height == 24)
    }

    /// Öffnet sich ein Sheet, setzt SwiftUI diese Werte zurück. Ohne sofortige Korrektur springt die Liste.
    @Test(arguments: [false, true])
    func aResetStyleIsRestoredAtOnce(isPlainList: Bool) async throws {
        let window = makeWindow(rowHeight: 24, contentHeight: 24, isPlainList: isPlainList)
        let table = try #require(await connectedTable(in: window))
        for _ in 0..<60 where table.rowHeight != 32 { try await Task.sleep(for: .milliseconds(50)) }
        let style = table.style

        // Ohne `await` dazwischen: Die Korrektur darf nicht erst beim nächsten Zeichnen kommen.
        table.rowHeight = 24
        #expect(table.rowHeight == 32)
        table.usesAutomaticRowHeights = true
        #expect(!table.usesAutomaticRowHeights)
        if isPlainList {
            table.style = .inset
            #expect(table.style == .plain)
        } else {
            table.usesAlternatingRowBackgroundColors = true
            #expect(!table.usesAlternatingRowBackgroundColors)
            #expect(rowsWithWrongStripe(in: table) == 0)
            #expect(table.style == style)
        }
    }

    /// Die sofortige Korrektur darf eine neu gewählte Zeilenhöhe nicht aufhalten.
    @Test
    func aNewRowHeightIsApplied() async throws {
        let model = RowHeightModel()
        let window = makeWindow(rootView: RowHeightView(model: model))
        let table = try #require(await connectedTable(in: window))
        for height in [44, 24] as [CGFloat] {
            model.height = height
            for _ in 0..<60 where table.rect(ofRow: 0).height != height + 8 {
                try await Task.sleep(for: .milliseconds(50))
            }
            #expect(table.rect(ofRow: 0).height == height + 8)
        }
    }

    @Observable
    final class RowHeightModel { var height: CGFloat = 32 }

    private struct RowHeightView: View {
        let model: RowHeightModel

        var body: some View {
            Table((0..<100).map(Row.init)) {
                TableColumn("Name") { row in Text("\(row.id)").frame(minHeight: model.height) }
            }
            .background(GlassTableRowBackgroundConfiguration(isEnabled: true, contentHeight: model.height))
        }
    }

    /// Neue Ergebnisse ersetzen die Tabelle, während die alte noch ausgeblendet wird.
    @Test
    func aReplacedTableIsStyledAgain() async throws {
        let model = ReplacedTableModel()
        let window = makeWindow(rootView: ReplacedTableView(model: model))
        let first = try #require(await connectedTable(in: window))
        #expect(first.style == .plain)

        withAnimation(.linear(duration: 0.2)) { model.listID += 1 }
        var second: NSTableView?
        for _ in 0..<60 {
            try await Task.sleep(for: .milliseconds(50))
            second = window.contentView.flatMap(firstTable)
            if let second, second !== first, second.style == .plain, !second.usesAutomaticRowHeights { break }
        }
        let replaced = try #require(second)
        #expect(replaced !== first)
        #expect(replaced.style == .plain)
        #expect(!replaced.usesAutomaticRowHeights)
    }

    @Observable
    final class ReplacedTableModel { var listID = 0 }

    private struct ReplacedTableView: View {
        let model: ReplacedTableModel

        var body: some View {
            VStack {
                Table((0..<100).map(Row.init)) {
                    TableColumn("Name") { row in Text("\(row.id)") }
                }
                .background(GlassTableRowBackgroundConfiguration(isEnabled: false, isPlainList: true, contentHeight: 16))
                .id(model.listID)
            }
        }
    }

    private struct Row: Identifiable { let id: Int }

    private func makeWindow(rowHeight: CGFloat, contentHeight: CGFloat?, isPlainList: Bool = false) -> NSWindow {
        let table = Table((0..<1_000).map(Row.init)) {
            TableColumn("Name") { row in Text("\(row.id)").frame(minHeight: rowHeight) }
        }
        .alternatingRowBackgrounds(.disabled)
        .background(GlassTableRowBackgroundConfiguration(
            isEnabled: !isPlainList, isPlainList: isPlainList, contentHeight: contentHeight))

        return makeWindow(rootView: table)
    }

    private func makeWindow(rootView: some View) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: rootView)
        window.layoutIfNeeded()
        return window
    }

    private func connectedTable(in window: NSWindow) async -> NSTableView? {
        try? await Task.sleep(for: .milliseconds(300))
        return window.contentView.flatMap(firstTable)
    }

    private func firstTable(in view: NSView) -> NSTableView? {
        (view as? NSTableView) ?? view.subviews.lazy.compactMap { firstTable(in: $0) }.first
    }

    private func rowsWithWrongStripe(in table: NSTableView) -> Int {
        var count = 0
        let visibleRows = table.rows(in: table.visibleRect)
        table.enumerateAvailableRowViews { rowView, row in
            guard visibleRows.contains(row) else { return }
            let isStriped = rowView.backgroundColor.alphaComponent > 0.1
            if isStriped == row.isMultiple(of: 2) { count += 1 }
        }
        return count
    }
}
