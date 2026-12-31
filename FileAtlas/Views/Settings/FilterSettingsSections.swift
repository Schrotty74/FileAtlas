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
                Toggle(language.text("Aktive Filter beim Start wiederherstellen", "Restore active filters on launch"), isOn: $vm.restoreActiveFilterOnLaunch)
                    .tint(AppTheme.theme.accentColor)
                Text(language.text("Wenn aktiviert, bleiben die eingeschalteten Filtersets auch nach dem Beenden und Neustart aktiv. Gelten mehrere für denselben Ordner, ergänzen sie sich.", "When enabled, active filter sets stay on after quitting and restarting. If several apply to the same folder, they add to each other."))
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
                            Toggle(preset.name, isOn: activeBinding(for: preset))
                                .labelsHidden()
                                .tint(AppTheme.theme.accentColor)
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

    private func activeBinding(for preset: FilterPreset) -> Binding<Bool> {
        Binding(
            get: { vm.isPresetActive(preset) },
            set: { vm.setPreset(preset, active: $0) }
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
                Toggle(language.text("Duplikate markieren", "Mark duplicates"), isOn: $vm.showsDuplicateBadges)
                    .tint(AppTheme.theme.accentColor)
                Text(language.text("Zeigt bei doppelten Dateien die gelbe Markierung „Duplikat“. FileAtlas sucht auch dann nach Duplikaten, wenn das aus ist.", "Shows the yellow “Duplicate” label on duplicate files. FileAtlas looks for duplicates even when this is off."))
                    .font(.caption)
                    .foregroundStyle(AppTheme.theme.textSecondary)
            }

            Section(language.text("Tags", "Tags")) {
                Picker(language.text("Tag-Filter", "Tag filter"), selection: $vm.selectedTagFilter) {
                    Text(language.text("Alle Tags", "All tags")).tag(FileTag?.none)
                    ForEach(vm.availableTags) { tag in
                        tag.label.tag(FileTag?.some(tag))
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
