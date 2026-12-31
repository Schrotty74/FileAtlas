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

    @Test
    func rowsWithASecondLineKeepTheirAutomaticHeight() async throws {
        let window = makeWindow(rowHeight: 60, contentHeight: nil)
        let table = try #require(await connectedTable(in: window))

        #expect(table.usesAutomaticRowHeights)
        #expect(table.rect(ofRow: 0).height == 68)
    }

    private struct Row: Identifiable { let id: Int }

    private func makeWindow(rowHeight: CGFloat, contentHeight: CGFloat?) -> NSWindow {
        let table = Table((0..<1_000).map(Row.init)) {
            TableColumn("Name") { row in Text("\(row.id)").frame(minHeight: rowHeight) }
        }
        .alternatingRowBackgrounds(.disabled)
        .background(GlassTableRowBackgroundConfiguration(isEnabled: true, contentHeight: contentHeight))

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: table)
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
