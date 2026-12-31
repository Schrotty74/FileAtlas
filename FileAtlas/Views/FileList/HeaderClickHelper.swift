//
//  HeaderClickHelper.swift
//  FileAtlas
//
//  Holt Klicks auf Spaltenüberschriften nach, die macOS nicht zum Sortieren nutzt.
//

import AppKit

/// macOS wertet einen schnellen zweiten Klick als Doppelklick und einen Klick mit ein paar Punkten
/// Mausbewegung als Verschieben der Spalte. Beides sortiert nicht und wirkt, als käme der Klick nicht an.
@MainActor
final class HeaderClickHelper {
    private struct Press {
        weak var table: NSTableView?
        let column: Int
        let location: NSPoint
        let order: Order?
    }

    /// Die Sortierangaben von SwiftUI lassen sich nicht direkt vergleichen.
    private struct Order: Equatable {
        let key: String?
        let ascending: Bool

        @MainActor
        init?(_ table: NSTableView) {
            guard let first = table.sortDescriptors.first else { return nil }
            key = first.key
            ascending = first.ascending
        }
    }

    /// Weiter bewegt ist es wirklich ein Verschieben.
    private static let allowedMovement: CGFloat = 8
    /// Am Rand einer Spalte ändert man ihre Breite.
    private static let dividerWidth: CGFloat = 6

    private let table: () -> NSTableView?
    private var monitor: Any?
    private var press: Press?

    init(table: @escaping () -> NSTableView?) {
        self.table = table
    }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        press = nil
    }

    func handle(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            press = makePress(event)
            return
        }
        guard let press, let table = press.table else { return }
        self.press = nil
        let location = event.locationInWindow
        guard hypot(location.x - press.location.x, location.y - press.location.y) <= Self.allowedMovement else { return }
        // Erst nachdem macOS den Klick selbst verarbeitet hat.
        DispatchQueue.main.async {
            guard Order(table) == press.order else { return }
            Self.sort(table, by: press.column)
        }
    }

    private func makePress(_ event: NSEvent) -> Press? {
        guard !event.modifierFlags.contains(.control),
              let table = table(), let header = table.headerView,
              event.windowNumber == table.window?.windowNumber
        else { return nil }
        let point = header.convert(event.locationInWindow, from: nil)
        guard header.visibleRect.contains(point) else { return nil }
        let column = header.column(at: point)
        guard column >= 0,
              header.headerRect(ofColumn: column).insetBy(dx: Self.dividerWidth, dy: 0).contains(point)
        else { return nil }
        return Press(
            table: table, column: column, location: event.locationInWindow, order: Order(table))
    }

    /// Wie macOS: Eine neue Spalte beginnt aufsteigend, dieselbe Spalte dreht die Reihenfolge um.
    private static func sort(_ table: NSTableView, by column: Int) {
        guard table.tableColumns.indices.contains(column),
              let prototype = table.tableColumns[column].sortDescriptorPrototype
        else { return }
        let current = table.sortDescriptors.first
        let reversed = current?.reversedSortDescriptor as? NSSortDescriptor
        table.sortDescriptors = [current?.key == prototype.key ? reversed ?? prototype : prototype]
    }
}
