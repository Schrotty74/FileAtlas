//
//  MainToolbar.swift
//  FileAtlas
//
//  Werkzeugleiste: Suchfeld, Scan/Abbrechen, Filter, Vergleich, Export.
//

import AppKit
import SwiftUI

struct MainToolbar: ToolbarContent {
    let vm: IndexViewModel
    let ui: UIState
    @Binding var searchText: String
    @Binding var searchAllFolders: Bool
    @Environment(TooltipPreferences.self) private var tooltips
    @Environment(LanguageManager.self) private var language
    @Environment(\.openWindow) private var openWindow

    var body: some ToolbarContent {
        @Bindable var ui = ui

        ToolbarItem(placement: .navigation) {
            HStack(spacing: 8) {
                Text("FileAtlas")
                    .font(.title3.weight(.semibold))
                    .fixedSize()
                    .padding(.trailing, 6)
                HelpMenuButton(size: 30)
                GitHubMark(size: 30)
            }
            .padding(.horizontal, 8)
        }

        ToolbarItem(placement: .principal) {
            SearchField(text: $searchText, searchAllFolders: $searchAllFolders)
                .frame(maxWidth: 520)
        }

        ToolbarItemGroup(placement: .primaryAction) {
            ViewModeSegmentedControl(
                selection: $ui.fileListViewMode,
                showTooltips: tooltips.showTooltips,
                language: language.effectiveLanguage
            )
            .frame(width: 92)

            if vm.isScanning {
                Button(role: .cancel) {
                    vm.cancelScan()
                } label: {
                    Label("Cancel Scan", systemImage: "xmark.circle")
                }
                .fileAtlasTooltip("Cancel Scan")
            } else {
                Button {
                    vm.rescanSelectedRoot()
                } label: {
                    Label(vm.entries.isEmpty ? "Scan" : "Rescan", systemImage: "arrow.clockwise")
                }
                .disabled(vm.scanRoots.isEmpty)
                .fileAtlasTooltip(vm.entries.isEmpty ? "Scan" : "Rescan")
            }

            Button {
                openWindow(id: "storage-analysis")
            } label: {
                Label("Storage Analysis", systemImage: "chart.bar.xaxis")
            }
            .disabled(vm.entries.isEmpty)
            .fileAtlasTooltip("Storage Analysis")

            Button {
                ui.showCleanupQueue = true
            } label: {
                Label("Cleanup Queue", systemImage: "trash")
            }
            .fileAtlasTooltip("Cleanup Queue")

            Button {
                ui.showSettingsPanel = true
            } label: {
                Label("Settings", systemImage: "gearshape")
            }
            .fileAtlasTooltip("Settings")

            Menu {
                Button("Export as Excel…") { vm.export(format: .xlsx) }
                Button("Export as PDF…") { vm.export(format: .pdf) }
                Button("Export as CSV…") { vm.export(format: .csv) }
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .disabled(vm.displayedEntries.isEmpty)
            .fileAtlasTooltip("Export")
        }
    }

}

private struct ViewModeSegmentedControl: NSViewRepresentable {
    @Binding var selection: FileListViewMode
    let showTooltips: Bool
    let language: AppLanguage

    func makeCoordinator() -> Coordinator {
        Coordinator(selection: $selection)
    }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl()
        control.segmentCount = FileListViewMode.allCases.count
        control.trackingMode = .selectOne
        control.target = context.coordinator
        control.action = #selector(Coordinator.selectSegment(_:))

        for (index, mode) in FileListViewMode.allCases.enumerated() {
            control.setImage(
                NSImage(systemSymbolName: mode.systemImage, accessibilityDescription: localizedTitle(for: mode)),
                forSegment: index
            )
            control.setWidth(46, forSegment: index)
        }

        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.selection = $selection
        control.setAccessibilityLabel(appText("View Mode", language: language))
        control.selectedSegment = FileListViewMode.allCases.firstIndex(of: selection) ?? 0

        for (index, mode) in FileListViewMode.allCases.enumerated() {
            control.setToolTip(showTooltips ? localizedTitle(for: mode) : nil, forSegment: index)
            control.image(forSegment: index)?.accessibilityDescription = localizedTitle(for: mode)
        }
    }

    private func localizedTitle(for mode: FileListViewMode) -> String {
        switch mode {
        case .table: return appText("Table", language: language)
        case .list: return appText("List", language: language)
        }
    }

    final class Coordinator: NSObject {
        var selection: Binding<FileListViewMode>

        init(selection: Binding<FileListViewMode>) {
            self.selection = selection
        }

        @MainActor @objc func selectSegment(_ sender: NSSegmentedControl) {
            guard FileListViewMode.allCases.indices.contains(sender.selectedSegment) else { return }
            selection.wrappedValue = FileListViewMode.allCases[sender.selectedSegment]
        }
    }
}
