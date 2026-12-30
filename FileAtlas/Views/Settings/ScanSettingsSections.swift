//
//  ScanSettingsSections.swift
//  FileAtlas
//
//  Einstellungen: Scan und ignorierte Ordner.
//

import SwiftUI

struct ScanSettingsSection: View {
    @Environment(IndexViewModel.self) private var vm
    @Environment(LanguageManager.self) private var language

    @Binding var cacheClearMessage: String?
    @State private var showClearCacheConfirmation = false

    var body: some View {
        @Bindable var vm = vm

        return Form {
            Section(language.text("Scan-Einstellungen", "Scan Settings")) {
                Picker(language.text("Automatisch beim Start scannen", "Auto-scan on launch"), selection: $vm.autoScanOnLaunchMode) {
                    ForEach(AutoScanOnLaunchMode.allCases) { mode in
                        Text(autoScanOnLaunchTitle(for: mode)).tag(mode)
                    }
                }
                .pickerStyle(.radioGroup)

                Toggle(language.text("Bei Änderungen automatisch scannen", "Scan automatically when files change"), isOn: $vm.rescansOnFolderChange)
                    .tint(AppTheme.theme.accentColor)
                Text(language.text("Scannt alle Orte neu, sobald sich in einem davon etwas ändert. Ist das aus, siehst du Änderungen erst nach dem nächsten Scan.", "Rescans all locations as soon as something changes in one of them. When this is off, changes appear after the next scan."))
                    .font(.caption)
                    .foregroundStyle(AppTheme.theme.textSecondary)

                Toggle(language.text("Duplikate über alle Orte vergleichen", "Compare duplicates across all locations"), isOn: $vm.compareDuplicatesAcrossLocations)
                    .tint(AppTheme.theme.accentColor)
                Text(language.text("Aus vergleicht Duplikate nur innerhalb desselben gespeicherten Orts. Aktivieren, um Kopien zwischen Orten wie iCloud und einem lokalen Backup zu vergleichen. Gilt ab dem nächsten Scan.", "Off compares duplicates only within the same saved location. Turn this on to compare copies between locations such as iCloud and a local backup. Applies on the next scan."))
                    .font(.caption)
                    .foregroundStyle(AppTheme.theme.textSecondary)

                Button(language.text("Jetzt erneut scannen", "Rescan now")) { vm.startScan() }
                    .disabled(vm.scanRoots.isEmpty || vm.isScanning)
                Button(language.text("Cache leeren", "Clear Cache"), role: .destructive) {
                    showClearCacheConfirmation = true
                }
                .disabled(vm.isScanning)
                .confirmationDialog(language.text("Cache leeren?", "Clear Cache?"), isPresented: $showClearCacheConfirmation, titleVisibility: .visible) {
                    Button(language.text("Cache leeren", "Clear Cache"), role: .destructive) {
                        vm.clearIndexCache()
                        cacheClearMessage = appText("Cache cleared.")
                    }
                    Button(language.text("Abbrechen", "Cancel"), role: .cancel) {}
                } message: {
                    Text(language.text("Dadurch werden zwischengespeicherte Scan-Ergebnisse gelöscht. Dateien auf dem Datenträger bleiben unverändert.", "This clears cached scan results. Files on disk are not changed."))
                }
                if let cacheClearMessage {
                    Text(cacheClearMessage)
                        .font(.caption)
                        .foregroundStyle(AppTheme.theme.accentColor)
                }
                Text(language.text("Regeln für ignorierte Ordner gelten ab dem nächsten Scan.", "Ignored folder rules apply on the next scan."))
                    .font(.caption)
                    .foregroundStyle(AppTheme.theme.textSecondary)
            }
        }
        .formStyle(.grouped)
    }

    private func autoScanOnLaunchTitle(for mode: AutoScanOnLaunchMode) -> String {
        switch mode {
        case .off: return language.text("Aus", "Off")
        case .allSavedAndRecent: return language.text("Alle Orte und Schnellzugriff scannen", "Scan all saved and quick-access folders")
        case .restoreCached: return language.text("Zuletzt zwischengespeicherte Ordner wiederherstellen", "Restore last cached folders")
        }
    }
}

struct IgnoredFoldersSettingsSection: View {
    @Environment(IndexViewModel.self) private var vm
    @Environment(LanguageManager.self) private var language

    @Binding var newIgnoredFolder: String

    var body: some View {
        Form {
            Section(language.text("Ignorierte Ordner", "Ignored Folders")) {
                Text(language.text("Ordner, deren Name mit einem dieser Werte beginnt (Präfixvergleich, Groß-/Kleinschreibung egal), werden als einzelner Eintrag angezeigt und nicht durchsucht. Beispiel: „Firmware“ passt auch auf „Firmware.19.0.1“. Gilt ab dem nächsten Scan.", "Folders whose name starts with one of these (prefix match, case-insensitive) are shown as a single entry and not scanned — e.g. “Firmware” also matches “Firmware.19.0.1”. Applies on next scan."))
                    .font(.caption)
                    .foregroundStyle(AppTheme.theme.textSecondary)

                if !vm.skippedFolderNames.isEmpty {
                    let columns = [GridItem(.adaptive(minimum: 100), spacing: 6)]
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                        ForEach(vm.skippedFolderNames, id: \.self) { name in
                            HStack(spacing: 4) {
                                Text(name).font(.caption)
                                Button {
                                    vm.removeSkippedFolder(name)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(AppTheme.theme.accentColor.opacity(0.15), in: Capsule())
                            .foregroundStyle(AppTheme.theme.accentColor)
                        }
                    }
                }

                HStack {
                    TextField(language.text("Ignorierter Ordner", "Ignored folder"), text: $newIgnoredFolder)
                        .onSubmit(addIgnoredFolder)
                    Button(language.text("Hinzufügen", "Add")) { addIgnoredFolder() }
                        .disabled(newIgnoredFolder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button(language.text("Auswählen…", "Choose…")) { vm.addSkippedFoldersViaPanel() }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func addIgnoredFolder() {
        vm.addSkippedFolder(newIgnoredFolder)
        newIgnoredFolder = ""
    }
}
