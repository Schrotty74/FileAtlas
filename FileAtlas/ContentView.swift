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
                GlassThemeBackdrop(isGlowAnimated: motionEnabled && !vm.isScanning)
                    .ignoresSafeArea()
            } else {
                AppTheme.windowBackground
                    .ignoresSafeArea()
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
            .fileAtlasGlassButtons()
        }
        .id(appearance.colorTheme)
        .animation(motionEnabled ? FileAtlasMotion.standard : nil, value: vm.hasUserContent)
        .animation(motionEnabled ? FileAtlasMotion.standard : nil, value: ui.isSidebarVisible)
        .toolbar {
            MainToolbar(vm: vm, ui: ui, searchText: $vm.searchText, searchAllFolders: $vm.searchAllFolders)
        }
        .sheet(isPresented: $ui.showFilterPanel) {
            FilterPanel()
                .usesAppLanguage()
                .themedWindowBackground()
        }
        .sheet(isPresented: $ui.isPresentingPresetEditor) {
            PresetEditorView(original: ui.editingPreset)
                .usesAppLanguage()
                .themedWindowBackground()
        }
        .sheet(isPresented: $ui.isPresentingSmartCollectionEditor) {
            SmartCollectionEditorView(original: ui.editingSmartCollection)
                .usesAppLanguage()
                .themedWindowBackground()
        }
        .sheet(isPresented: $ui.showSnapshotPicker) {
            SnapshotPickerView()
                .usesAppLanguage()
                .themedWindowBackground()
        }
        .sheet(isPresented: $ui.showDiff) {
            SnapshotDiffView()
                .usesAppLanguage()
                .themedWindowBackground()
        }
        .sheet(isPresented: $ui.showFolderCompare) {
            FolderCompareView()
                .usesAppLanguage()
                .themedWindowBackground()
        }
        .sheet(isPresented: $ui.showCleanupQueue) {
            CleanupQueueView()
                .usesAppLanguage()
                .themedWindowBackground()
        }
        .sheet(isPresented: $ui.showAlertRuleResults) {
            AlertRuleResultsView()
                .usesAppLanguage()
                .themedWindowBackground()
        }
        .sheet(isPresented: $ui.showSettingsPanel) {
            MainSettingsPanel()
                .usesAppLanguage()
        }
        .sheet(isPresented: $ui.showBackupSettings) {
            if let location = ui.backupLocation {
                BackupSettingsView(location: location)
                    .usesAppLanguage()
                    .themedWindowBackground()
            }
        }
        .sheet(isPresented: $ui.showSelectionBackup) {
            SelectionBackupView(entries: ui.selectionBackupEntries)
                .usesAppLanguage()
                .themedWindowBackground()
        }
        .sheet(isPresented: $ui.showArchiveInspector) {
            if let archiveURL = ui.archiveURL {
                ArchiveInspectorView(archiveURL: archiveURL)
                    .usesAppLanguage()
                    .themedWindowBackground()
            }
        }
        .sheet(isPresented: $ui.showSimilarImages) {
            SimilarImagesView()
                .usesAppLanguage()
                .themedWindowBackground()
        }
        .sheet(isPresented: $ui.showBatchRename) {
            BatchRenameView(entries: ui.batchRenameEntries)
                .usesAppLanguage()
                .themedWindowBackground()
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
