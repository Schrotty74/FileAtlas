//
//  RuleSettingsSections.swift
//  FileAtlas
//
//  Einstellungen: Regeln und intelligente Sammlungen.
//

import SwiftUI

struct RulesSettingsSection: View {
    @Environment(IndexViewModel.self) private var vm
    @Environment(LanguageManager.self) private var language

    /// `nil` legt eine neue Regel an.
    let edit: (AlertRule?) -> Void

    var body: some View {
        Form {
            Section(language.text("Regeln", "Rules")) {
                Text(language.text("Regeln werden nach jedem abgeschlossenen Scan geprüft und melden nur Treffer. Sie blenden keine Dateien aus und löschen nichts.", "Rules are checked after every completed scan and only report matches; they do not hide or delete files."))
                    .font(.caption)
                    .foregroundStyle(AppTheme.theme.textSecondary)

                if vm.alertRules.isEmpty {
                    Text(language.text("Keine Regeln erstellt", "No rules created"))
                        .foregroundStyle(AppTheme.theme.textSecondary)
                } else {
                    ForEach(vm.alertRules) { rule in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rule.name)
                                Text(ruleDescription(rule))
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.theme.textSecondary)
                            }
                            Spacer()
                            Toggle("", isOn: ruleEnabledBinding(for: rule))
                                .labelsHidden()
                            Button(language.text("Bearbeiten…", "Edit…")) {
                                edit(rule)
                            }
                            Button(role: .destructive) {
                                vm.deleteAlertRule(rule)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack {
                    Button {
                        edit(nil)
                    } label: {
                        Label(language.text("Neue Regel…", "New Rule…"), systemImage: "plus")
                    }
                    Button(language.text("Regeln jetzt ausführen", "Run Rules Now")) { vm.evaluateAlertRulesNow() }
                        .disabled(vm.entries.isEmpty || vm.alertRules.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func ruleDescription(_ rule: AlertRule) -> String {
        var parts: [String] = []
        if !rule.extensions.isEmpty { parts.append(rule.extensions.map { $0.uppercased() }.joined(separator: ", ")) }
        if let minimumSize = rule.minimumSize {
            let size = ByteCountFormatter.string(fromByteCount: minimumSize, countStyle: .file)
            parts.append(language.text("ab \(size)", "from \(size)"))
        }
        if let olderThanDays = rule.olderThanDays {
            parts.append(language.text("älter als \(olderThanDays) Tage", "older than \(olderThanDays) days"))
        }
        return parts.joined(separator: " · ")
    }

    private func ruleEnabledBinding(for rule: AlertRule) -> Binding<Bool> {
        Binding(
            get: { vm.alertRules.first(where: { $0.id == rule.id })?.isEnabled ?? false },
            set: { isEnabled in
                var updated = rule
                updated.isEnabled = isEnabled
                vm.saveAlertRule(updated)
            }
        )
    }
}

struct SmartCollectionsSettingsSection: View {
    @Environment(IndexViewModel.self) private var vm
    @Environment(LanguageManager.self) private var language
    @Environment(UIState.self) private var ui

    var body: some View {
        Form {
            Section(language.text("Intelligente Sammlungen", "Smart Collections")) {
                Text(language.text("Sammlungen aktualisieren sich aus dem aktuellen Index und verschieben, verbergen oder löschen keine Dateien.", "Collections update from the current index and never move, hide, or delete files."))
                    .font(.caption)
                    .foregroundStyle(AppTheme.theme.textSecondary)

                if vm.smartCollections.isEmpty {
                    Text(language.text("Keine intelligenten Sammlungen erstellt", "No smart collections created"))
                        .foregroundStyle(AppTheme.theme.textSecondary)
                } else {
                    ForEach(vm.smartCollections) { collection in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(collection.name)
                                Text(smartCollectionDescription(collection))
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.theme.textSecondary)
                            }
                            Spacer()
                            Text(vm.smartCollectionMatchCount(for: collection).formatted())
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(AppTheme.theme.textSecondary)
                            Button(language.text("Bearbeiten…", "Edit…")) {
                                ui.editingSmartCollection = collection
                                ui.isPresentingSmartCollectionEditor = true
                            }
                            Button(role: .destructive) {
                                vm.deleteSmartCollection(collection)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Button {
                    ui.editingSmartCollection = nil
                    ui.isPresentingSmartCollectionEditor = true
                } label: {
                    Label(language.text("Neue intelligente Sammlung…", "New Smart Collection…"), systemImage: "plus")
                }
            }
        }
        .formStyle(.grouped)
    }

    private func smartCollectionDescription(_ collection: SmartCollection) -> String {
        var parts: [String] = []
        if !collection.extensions.isEmpty {
            parts.append(collection.extensions.map { $0.uppercased() }.joined(separator: ", "))
        }
        if let minimumSize = collection.minimumSize {
            let size = ByteCountFormatter.string(fromByteCount: minimumSize, countStyle: .file)
            parts.append(language.text("ab \(size)", "from \(size)"))
        }
        if let modifiedWithinDays = collection.modifiedWithinDays {
            parts.append(language.text("letzte \(modifiedWithinDays) Tage", "last \(modifiedWithinDays) days"))
        }
        if collection.duplicatesOnly { parts.append(language.text("Duplikate", "duplicates")) }
        return parts.joined(separator: " · ")
    }
}
