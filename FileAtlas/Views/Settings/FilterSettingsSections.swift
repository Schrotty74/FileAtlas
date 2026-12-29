//
//  FilterSettingsSections.swift
//  FileAtlas
//
//  Einstellungen: Filtersets und Filter.
//

import SwiftUI

struct FilterSetsSettingsSection: View {
    @Environment(IndexViewModel.self) private var vm
    @Environment(LanguageManager.self) private var language

    /// `nil` legt ein neues Filterset an.
    let edit: (FilterPreset?) -> Void

    var body: some View {
        @Bindable var vm = vm

        return Form {
            Section(language.text("Filtersets", "Filter Sets")) {
                Picker(language.text("Aktives Filterset", "Active filter set"), selection: activePresetBinding) {
                    Text(language.text("Keine", "None")).tag(FilterPreset.ID?.none)
                    ForEach(vm.presets) { preset in
                        Text(preset.name).tag(FilterPreset.ID?.some(preset.id))
                    }
                }

                Toggle(language.text("Aktiven Filter beim Start wiederherstellen", "Restore active filter on launch"), isOn: $vm.restoreActiveFilterOnLaunch)
                    .tint(AppTheme.theme.accentColor)
                Text(language.text("Wenn aktiviert, bleibt das zuletzt ausgewählte Filterset auch nach dem Beenden und Neustart aktiv.", "When enabled, the last selected filter set remains active after quitting and restarting."))
                    .font(.caption)
                    .foregroundStyle(AppTheme.theme.textSecondary)

                if vm.presets.isEmpty {
                    Text(language.text("Keine Filtersets gespeichert", "No filter sets saved"))
                        .foregroundStyle(AppTheme.theme.textSecondary)
                } else {
                    ForEach(vm.presets) { preset in
                        HStack {
                            Text(preset.name)
                            Spacer()
                            Button(language.text("Bearbeiten…", "Edit…")) {
                                edit(preset)
                            }
                            Button(role: .destructive) {
                                vm.deletePreset(preset)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.plain)
                        }
                        .contentShape(Rectangle())
                        .contextMenu { PresetBackupMenuItems(preset: preset) }
                    }
                }

                Button {
                    edit(nil)
                } label: {
                    Label(language.text("Neues Filterset…", "New Filter Set…"), systemImage: "plus")
                }
            }
        }
        .formStyle(.grouped)
    }

    private var activePresetBinding: Binding<FilterPreset.ID?> {
        Binding(
            get: { vm.activePresetID },
            set: { vm.activePresetID = $0 }
        )
    }
}

struct FilterSettingsSection: View {
    @Environment(IndexViewModel.self) private var vm
    @Environment(LanguageManager.self) private var language

    @Binding var filterByDate: Bool

    var body: some View {
        @Bindable var vm = vm

        return Form {
            Section(language.text("Änderungsdatum", "Modified date")) {
                Toggle(language.text("Nach Änderungsdatum filtern", "Filter by modified date"), isOn: $filterByDate)
                    .onChange(of: filterByDate) { _, on in
                        if !on {
                            vm.dateFrom = nil
                            vm.dateTo = nil
                        } else {
                            vm.dateFrom = vm.dateFrom ?? Date.distantPast
                            vm.dateTo = vm.dateTo ?? Date()
                        }
                    }
                if filterByDate {
                    DatePicker(language.text("Von", "From"), selection: Binding(
                        get: { vm.dateFrom ?? Date.distantPast },
                        set: { vm.dateFrom = $0 }), displayedComponents: .date)
                    DatePicker(language.text("Bis", "To"), selection: Binding(
                        get: { vm.dateTo ?? Date() },
                        set: { vm.dateTo = $0 }), displayedComponents: .date)
                }
            }

            Section(language.text("Duplikate", "Duplicates")) {
                Toggle(language.text("Nur Duplikate", "Only duplicates"), isOn: $vm.showOnlyDuplicates)
                    .tint(AppTheme.theme.accentColor)
            }

            Section(language.text("Tags", "Tags")) {
                Picker(language.text("Tag-Filter", "Tag filter"), selection: $vm.selectedTagFilter) {
                    Text(language.text("Alle Tags", "All tags")).tag(FileTag?.none)
                    ForEach(vm.availableTags) { tag in
                        Text(tag.title).tag(FileTag?.some(tag))
                    }
                }
            }

            Section {
                Text(language.text("Tipp: „> 10 MB“ oder „< 500 KB“ im Suchfeld eingeben, um nach Größe zu filtern.", "Tip: type “> 10 MB” or “< 500 KB” in the search field to filter by size."))
                    .font(.caption)
                    .foregroundStyle(AppTheme.theme.textSecondary)
            }
        }
        .formStyle(.grouped)
    }
}
