//
//  ContentView.swift
//  FileAtlas
//
//  Drei-Spalten-Wurzel: Sidebar | Dateiliste | Detailpanel.
//

import SwiftUI

struct ContentView: View {
    @Environment(IndexViewModel.self) private var vm
    @Environment(UIState.self) private var ui
    @Environment(AppearanceManager.self) private var appearance
    @Environment(MotionPreferences.self) private var motion
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    var body: some View {
        @Bindable var vm = vm
        @Bindable var ui = ui

        ZStack {
            if AppTheme.usesWindowGlass {
                FullSurfaceGlassBackdrop(isGlowAnimated: motionEnabled && !vm.isScanning)
                    .allowsHitTesting(false)
            } else {
                AppTheme.windowBackground
            }

            Group {
                if vm.hasUserContent {
                    HSplitView {
                        if ui.isSidebarVisible {
                            SidebarView()
                                .frame(minWidth: 220, idealWidth: 244, maxWidth: 300)
                        }

                        FileListView()
                            .frame(minWidth: 480, idealWidth: 660)

                        DetailPanelView()
                            .frame(minWidth: 220, idealWidth: 250, maxWidth: 300)
                    }
                } else {
                    FirstLaunchHelpView()
                }
            }
        }
        .id(appearance.colorTheme)
        .animation(motionEnabled ? FileAtlasMotion.standard : nil, value: vm.hasUserContent)
        .animation(motionEnabled ? FileAtlasMotion.standard : nil, value: ui.isSidebarVisible)
        .toolbar {
            MainToolbar(vm: vm, ui: ui, searchText: $vm.searchText, searchAllFolders: $vm.searchAllFolders)
        }
        .sheet(isPresented: $ui.showFilterPanel) {
            FilterPanel()
        }
        .sheet(isPresented: $ui.isPresentingPresetEditor) {
            PresetEditorView(original: ui.editingPreset)
        }
        .sheet(isPresented: $ui.isPresentingSmartCollectionEditor) {
            SmartCollectionEditorView(original: ui.editingSmartCollection)
        }
        .sheet(isPresented: $ui.showSnapshotPicker) {
            SnapshotPickerView()
        }
        .sheet(isPresented: $ui.showDiff) {
            SnapshotDiffView()
        }
        .sheet(isPresented: $ui.showFolderCompare) {
            FolderCompareView()
        }
        .sheet(isPresented: $ui.showCleanupQueue) {
            CleanupQueueView()
        }
        .sheet(isPresented: $ui.showAlertRuleResults) {
            AlertRuleResultsView()
        }
        .sheet(isPresented: $ui.showSettingsPanel) {
            MainSettingsPanel()
        }
        .sheet(isPresented: $ui.showBackupSettings) {
            if let location = ui.backupLocation {
                BackupSettingsView(location: location)
            }
        }
        .sheet(isPresented: $ui.showSelectionBackup) {
            SelectionBackupView(entries: ui.selectionBackupEntries)
        }
        .sheet(isPresented: $ui.showArchiveInspector) {
            if let archiveURL = ui.archiveURL {
                ArchiveInspectorView(archiveURL: archiveURL)
            }
        }
        .sheet(isPresented: $ui.showSimilarImages) {
            SimilarImagesView()
        }
        .sheet(isPresented: $ui.showBatchRename) {
            BatchRenameView(entries: ui.batchRenameEntries)
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                UpdateAvailableBanner()
                AutoRescanBanner()
                ScanChangeSummaryBanner { ui.showDiff = true }
                AlertRuleBanner { ui.showAlertRuleResults = true }
                BackupProgressBanner()
            }
        }
        .modifier(ChannelTransferOffer())
    }

    private var motionEnabled: Bool {
        !motion.reduceMotion && !systemReduceMotion
    }
}

#Preview {
    ContentView()
        .environment(IndexViewModel())
        .environment(AppearanceManager())
        .environment(LanguageManager())
        .environment(MotionPreferences())
        .environment(TooltipPreferences())
        .environment(UIState())
        .environment(BackupManager())
        .frame(width: 1100, height: 720)
        .preferredColorScheme(.dark)
}
