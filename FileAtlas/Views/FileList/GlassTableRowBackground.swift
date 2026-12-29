//
//  GlassTableRowBackground.swift
//  FileAtlas
//
//  Zeilenhintergrund der Dateitabelle im Glas-Theme.
//

import AppKit
import SwiftUI

/// Applies the Glass-theme alternation to native row views so it spans the full table width.
@MainActor
struct GlassTableRowBackgroundConfiguration: NSViewRepresentable {
    let isEnabled: Bool

    func makeNSView(context: Context) -> GlassTableRowBackgroundProbe {
        GlassTableRowBackgroundProbe()
    }

    func updateNSView(_ nsView: GlassTableRowBackgroundProbe, context: Context) {
        nsView.configure(isEnabled: isEnabled)
    }
}

@MainActor
final class GlassTableRowBackgroundProbe: NSView {
    private weak var tableView: NSTableView?
    private var isEnabled = false

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func configure(isEnabled: Bool) {
        self.isEnabled = isEnabled
        DispatchQueue.main.async { [weak self] in
            self?.connectAndApply()
        }
    }

    private func connectAndApply() {
        if tableView == nil {
            guard let tableView = findTableView() else { return }
            self.tableView = tableView

            if let clipView = tableView.enclosingScrollView?.contentView {
                clipView.postsBoundsChangedNotifications = true
                NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(handleVisibleRowsChanged),
                    name: NSView.boundsDidChangeNotification,
                    object: clipView
                )
            }
        }

        applyRowBackgrounds()
    }

    @objc private func handleVisibleRowsChanged() {
        applyRowBackgrounds()
    }

    private func applyRowBackgrounds() {
        guard let tableView else { return }

        tableView.usesAlternatingRowBackgroundColors = !isEnabled

        for row in 0..<tableView.numberOfRows {
            guard let rowView = tableView.rowView(atRow: row, makeIfNecessary: false) else { continue }

            if isEnabled {
                rowView.backgroundColor = row.isMultiple(of: 2)
                    ? .clear
                    : NSColor(red: 0.025, green: 0.06, blue: 0.11, alpha: 0.46)
            } else {
                let colors = NSColor.alternatingContentBackgroundColors
                rowView.backgroundColor = colors[row % colors.count]
            }
        }
    }

    private func findTableView() -> NSTableView? {
        var view: NSView? = superview

        while let current = view {
            if let tableView = current as? NSTableView {
                return tableView
            }
            if let tableView = firstTableView(in: current) {
                return tableView
            }
            view = current.superview
        }

        return nil
    }

    private func firstTableView(in view: NSView) -> NSTableView? {
        for subview in view.subviews {
            if let tableView = subview as? NSTableView {
                return tableView
            }
            if let tableView = firstTableView(in: subview) {
                return tableView
            }
        }
        return nil
    }
}
