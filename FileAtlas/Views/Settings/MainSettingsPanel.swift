//
//  MainSettingsPanel.swift
//  FileAtlas
//

import SwiftUI

struct MainSettingsPanel: View {
    @Environment(IndexViewModel.self) private var vm
    @Environment(LanguageManager.self) private var language
    @Environment(BackupManager.self) private var backup
    @Environment(\.dismiss) private var dismiss

    @State private var selectedSection: SettingsSection? = .appearance
    @State private var newIgnoredFolder = ""
    @State private var filterByDate = false
    @State private var backupSettingsTarget: BackupSettingsTarget?
    @State private var editingPreset: FilterPreset?
    @State private var showPresetEditor = false
    @State private var cacheClearMessage: String?
    @State private var editingAlertRule: AlertRule?
    @State private var showAlertRuleEditor = false

    var body: some View {
        HStack(spacing: 0) {
            List {
                ForEach(SettingsSection.allCases) { section in
                    Button {
                        selectedSection = section
                    } label: {
                        Label(section.title(isGerman: language.effectiveLanguage == .de), systemImage: section.systemImage)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(selectedSection == section ? AppTheme.theme.accentColor : AppTheme.theme.textPrimary)
                    .listRowBackground(
                        selectedSection == section
                        ? AppTheme.theme.accentColor.opacity(0.14)
                        : Color.clear
                    )
                }
            }
            .listStyle(.sidebar)
            .frame(width: 210)

            Divider()

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text((selectedSection ?? .appearance).title(isGerman: language.effectiveLanguage == .de))
                        .font(.headline)
                    Spacer()
                    Button(language.text("Fertig", "Done")) { dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
                .padding()

                Divider()

                sectionContent(selectedSection ?? .appearance)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 720, idealWidth: 760, minHeight: 500, idealHeight: 540)
        // `item` übergibt den Ort direkt. Mit `isPresented` und getrenntem Zustand
        // blieb das Sheet beim ersten Öffnen leer.
        .sheet(item: $backupSettingsTarget) { target in
            BackupSettingsView(location: target.location)
        }
        .sheet(isPresented: $showPresetEditor) {
            PresetEditorView(original: editingPreset)
        }
        .sheet(isPresented: $showAlertRuleEditor) {
            AlertRuleEditorView(original: editingAlertRule)
        }
        .onAppear { filterByDate = vm.dateFrom != nil || vm.dateTo != nil }
    }

    @ViewBuilder
    private func sectionContent(_ section: SettingsSection) -> some View {
        switch section {
        case .appearance:
            AppearanceSettingsSection()
        case .language:
            LanguageSettingsSection()
        case .scan:
            ScanSettingsSection(cacheClearMessage: $cacheClearMessage)
        case .ignoredFolders:
            IgnoredFoldersSettingsSection(newIgnoredFolder: $newIgnoredFolder)
        case .filterSets:
            FilterSetsSettingsSection { preset in
                editingPreset = preset
                showPresetEditor = true
            }
        case .filter:
            FilterSettingsSection(filterByDate: $filterByDate)
        case .rules:
            RulesSettingsSection { rule in
                editingAlertRule = rule
                showAlertRuleEditor = true
            }
        case .smartCollections:
            SmartCollectionsSettingsSection()
        case .snapshots:
            snapshotsSection
        case .backup:
            backupSection
        case .settingsBackup:
            SettingsBackupSection()
        case .export:
            exportSection
        case .aiAgents:
            MCPSettingsSection()
        case .infoContact:
            InfoContactSettingsSection()
        }
    }

    private var snapshotsSection: some View {
        SnapshotPickerView(showsChrome: false)
    }

    private var backupSection: some View {
        Form {
            Section(language.text("Ordner-Backup", "Folder Backup")) {
                if vm.scanRoots.isEmpty {
                    Text(language.text("Keine Scan-Orte konfiguriert", "No scan locations configured"))
                        .foregroundStyle(AppTheme.theme.textSecondary)
                } else {
                    ForEach(vm.scanRoots, id: \.self) { url in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(url.lastPathComponent)
                                if let destination = backup.destinationDisplayName(for: url) {
                                    Text(destination)
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.theme.textSecondary)
                                }
                            }
                            Spacer()
                            Button(language.text("Einstellungen", "Settings")) {
                                backupSettingsTarget = BackupSettingsTarget(location: url)
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var exportSection: some View {
        Form {
            Section(language.text("Export", "Export")) {
                HStack {
                    Button(language.text("Excel exportieren", "Export Excel")) { vm.export(format: .xlsx) }
                    Button(language.text("PDF exportieren", "Export PDF")) { vm.export(format: .pdf) }
                    Button(language.text("CSV exportieren", "Export CSV")) { vm.export(format: .csv) }
                }
                .disabled(!vm.hasExportableContent)
            }
        }
        .formStyle(.grouped)
    }
}

private struct BackupSettingsTarget: Identifiable {
    let location: URL
    var id: URL { location }
}
