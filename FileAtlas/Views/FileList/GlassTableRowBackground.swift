//
//  GlassTableRowBackground.swift
//  FileAtlas
//
//  Zeilenhintergrund und feste Zeilenhöhe der Dateitabelle.
//

import AppKit
import SwiftUI

/// Applies the theme's alternation to native row views so it spans the full table width,
/// and a fixed row height so the table does not measure every new row while scrolling.
@MainActor
struct GlassTableRowBackgroundConfiguration: NSViewRepresentable {
    let isEnabled: Bool
    /// Rows of the compact list: full width, without alternating backgrounds.
    var isPlainList = false
    /// A new value scrolls back to the first row, because the list shows something else.
    var listID = 0
    /// Counts changes to the entries. Set together with `selectedRows`.
    var revision = 0
    /// Rows to select again after a change. SwiftUI drops the highlight when rows are identified by position.
    var selectedRows: (@MainActor () -> IndexSet)?
    /// Height of the cell content if it is the same in every row, otherwise `nil`.
    var contentHeight: CGFloat?

    func makeNSView(context: Context) -> GlassTableRowBackgroundProbe {
        GlassTableRowBackgroundProbe()
    }

    func updateNSView(_ nsView: GlassTableRowBackgroundProbe, context: Context) {
        nsView.configure(isEnabled: isEnabled, isPlainList: isPlainList, contentHeight: contentHeight)
        nsView.entriesChanged(listID: listID, revision: revision, selectedRows: selectedRows)
    }
}

@MainActor
final class GlassTableRowBackgroundProbe: NSView {
    private(set) weak var tableView: NSTableView? {
        didSet {
            if tableView !== oldValue { observeStyle() }
        }
    }
    private var styleObservations: [NSKeyValueObservation] = []
    private var isRestoringStyle = false
    private var isEnabled = false
    private var isPlainList = false
    private var listID: Int?
    private var revision: Int?
    private var contentHeight: CGFloat?
    /// SwiftUI legt oben und unten je 4 Punkte um den Zelleninhalt.
    static let verticalCellPadding: CGFloat = 8
    static let glassColors = [NSColor.clear, NSColor(Color(
        light: .white.opacity(0.45),
        dark: Color(red: 0.025, green: 0.06, blue: 0.11).opacity(0.46)
    ))]
    /// Einmal je Ansicht: Ein Themenwechsel baut die Liste neu auf, und gleiche Objekte ersparen das Neuzeichnen.
    private lazy var themeColors = AppTheme.usesWindowGlass
        ? Self.glassColors
        : [NSColor.clear, NSColor(AppTheme.surfaceRaised.opacity(0.5))]

    private var drawObserver: CFRunLoopObserver?
    private(set) lazy var headerClicks = HeaderClickHelper { [weak self] in self?.tableView }

    /// Neue Zeilen entstehen beim Scrollen, Sortieren und Vergrößern des Fensters ohne eigene Meldung.
    /// Deshalb bekommen sie ihre Farbe kurz bevor Core Animation zeichnet (Reihenfolge 2.000.000).
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let drawObserver { CFRunLoopObserverInvalidate(drawObserver) }
        drawObserver = nil
        guard window != nil else {
            headerClicks.stop()
            return
        }
        headerClicks.start()

        let observer = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 1_999_999
        ) { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.applyRowStyle()
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        drawObserver = observer
    }

    func configure(isEnabled: Bool, isPlainList: Bool, contentHeight: CGFloat?) {
        self.isEnabled = isEnabled
        self.isPlainList = isPlainList
        self.contentHeight = contentHeight
        DispatchQueue.main.async { [weak self] in
            self?.applyRowStyle()
        }
    }

    func entriesChanged(listID: Int, revision: Int, selectedRows: (@MainActor () -> IndexSet)?) {
        let isOtherList = self.listID != nil && self.listID != listID
        let isChanged = self.revision != nil && self.revision != revision
        self.listID = listID
        self.revision = revision
        guard isOtherList || isChanged else { return }
        // Erst nachdem SwiftUI die Tabelle angepasst hat.
        DispatchQueue.main.async { [weak self] in
            guard let tableView = self?.tableView, tableView.numberOfRows > 0 else { return }
            if let rows = selectedRows?(), rows != tableView.selectedRowIndexes, (rows.last ?? 0) < tableView.numberOfRows {
                tableView.selectRowIndexes(rows, byExtendingSelection: false)
            }
            if isOtherList { tableView.scrollRowToVisible(0) }
        }
    }

    private func applyRowStyle() {
        guard let window else { return }
        // Beim Wechsel der Liste steht die alte Tabelle noch kurz im Fenster und kann zuerst gefunden werden.
        if tableView?.window !== window { tableView = findTableView() }
        // SwiftUI setzt die Höhe beim Aufbau der Tabelle nachträglich zurück.
        applyRowHeight()
        // Sonst entstehen neue Zeilen erst beim Zeichnen und wären ein Bild lang ohne Farbe.
        tableView?.layoutSubtreeIfNeeded()
        applyRowBackgrounds()
    }

    /// Öffnet sich ein Sheet, setzt SwiftUI Höhe, Streifen und Stil der Tabelle zurück. Bis zum nächsten
    /// `beforeWaiting` vergeht dann die ganze Einblendung, und die Liste springt sichtbar. Deshalb sofort.
    private func observeStyle() {
        guard let tableView else {
            styleObservations = []
            return
        }
        func observe<Value>(_ keyPath: KeyPath<NSTableView, Value>) -> NSKeyValueObservation {
            tableView.observe(keyPath) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.restoreStyle() }
            }
        }
        styleObservations = [
            observe(\.rowHeight), observe(\.usesAutomaticRowHeights),
            observe(\.style), observe(\.usesAlternatingRowBackgroundColors)
        ]
    }

    private func restoreStyle() {
        guard window != nil, !isRestoringStyle else { return }
        isRestoringStyle = true
        defer { isRestoringStyle = false }
        applyRowHeight()
        applyRowBackgrounds()
    }

    private func applyRowHeight() {
        guard let tableView else { return }

        guard let contentHeight else {
            if !tableView.usesAutomaticRowHeights { tableView.usesAutomaticRowHeights = true }
            return
        }
        let rowHeight = contentHeight + Self.verticalCellPadding
        if tableView.usesAutomaticRowHeights { tableView.usesAutomaticRowHeights = false }
        if tableView.rowHeight != rowHeight { tableView.rowHeight = rowHeight }
    }

    private func applyRowBackgrounds() {
        guard let tableView else { return }

        if isPlainList {
            if tableView.style != .plain { tableView.style = .plain }
            return
        }

        // Läuft vor jedem Zeichnen: nur vorhandene Zeilen und nur echte Änderungen.
        if tableView.usesAlternatingRowBackgroundColors == isEnabled {
            tableView.usesAlternatingRowBackgroundColors = !isEnabled
        }

        let colors = isEnabled ? themeColors : NSColor.alternatingContentBackgroundColors
        tableView.enumerateAvailableRowViews { rowView, row in
            guard row >= 0 else { return }
            let color = colors[row % colors.count]
            if rowView.backgroundColor != color { rowView.backgroundColor = color }
        }
    }

    private func findTableView() -> NSTableView? {
        var view: NSView? = superview

        while let current = view {
            if let tableView = firstTableView(in: current) {
                return tableView
            }
            view = current.superview
        }

        return nil
    }

    /// Schließt andere Tabellen im Fenster aus, zum Beispiel die Seitenleiste.
    private func isInFront(_ tableView: NSTableView) -> Bool {
        guard let scrollView = tableView.enclosingScrollView else { return false }
        return convert(scrollView.bounds, from: scrollView).contains(NSPoint(x: bounds.midX, y: bounds.midY))
    }

    private func firstTableView(in view: NSView) -> NSTableView? {
        for subview in view.subviews {
            if let tableView = subview as? NSTableView, isInFront(tableView) {
                return tableView
            }
            if let tableView = firstTableView(in: subview) {
                return tableView
            }
        }
        return nil
    }
}
