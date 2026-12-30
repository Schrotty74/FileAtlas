//
//  UIState.swift
//  FileAtlas
//

import SwiftUI

/// Gemeinsamer UI-Zustand (Sheets, Spaltensichtbarkeit, Preset-Editor).
@Observable
@MainActor
final class UIState {
    private static let fileListViewModeKey = "FileAtlas.fileListViewMode"

    var showFilterPanel = false
    var showSnapshotPicker = false
    var showDiff = false
    var showFolderCompare = false
    var showCleanupQueue = false
    var showAlertRuleResults = false
    var showSettingsPanel = false
    var isPresentingPresetEditor = false
    var editingPreset: FilterPreset? = nil
    var isPresentingSmartCollectionEditor = false
    var editingSmartCollection: SmartCollection? = nil
    var isSidebarVisible = true
    var fileListViewMode: FileListViewMode {
        didSet { UserDefaults.standard.set(fileListViewMode.rawValue, forKey: Self.fileListViewModeKey) }
    }

    // Backup
    var backupLocation: URL? = nil
    var showBackupSettings = false
    var selectionBackupEntries: [FileEntry] = []
    var showSelectionBackup = false
    var archiveURL: URL? = nil
    var showArchiveInspector = false
    var showSimilarImages = false
    var batchRenameEntries: [FileEntry] = []
    var showBatchRename = false

    init() {
        let stored = UserDefaults.standard.string(forKey: Self.fileListViewModeKey)
        self.fileListViewMode = stored.flatMap(FileListViewMode.init(rawValue:)) ?? .list
    }
}
