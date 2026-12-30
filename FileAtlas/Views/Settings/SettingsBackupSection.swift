//
//  SettingsBackupSection.swift
//  FileAtlas
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Sichert alle Einstellungen oder nur Filtersets in eine Datei und liest sie wieder ein.
struct SettingsBackupSection: View {
    @Environment(IndexViewModel.self) private var vm
    @Environment(AppearanceManager.self) private var appearance
    @Environment(LanguageManager.self) private var language
    @Environment(MotionPreferences.self) private var motion
    @Environment(TooltipPreferences.self) private var tooltips
    @Environment(BackupManager.self) private var backup

    private struct Status {
        let message: String
        let isError: Bool
    }

    @State private var pendingImport: SettingsBackup?
    @State private var status: Status?

    private var isGerman: Bool { language.effectiveLanguage == .de }

    private func text(_ german: String, _ english: String) -> String {
        isGerman ? german : english
    }

    var body: some View {
        Form {
            Section {
                Text(text(
                    "Speichert alle Einstellungen in einer kleinen Datei: Filtersets, Regeln, intelligente Sammlungen, Tags, ignorierte Ordner, gespeicherte Orte, Ordner-Backups, Darstellung, Sprache, Scan und Updates.",
                    "Saves all settings in a small file: filter sets, rules, smart collections, tags, ignored folders, saved locations, folder backups, appearance, language, scanning, and updates."
                ))
                HStack {
                    Button(text("Einstellungen sichern…", "Back Up Settings…"), systemImage: "square.and.arrow.up", action: save)
                    Button(text("Einstellungen importieren…", "Import Settings…"), systemImage: "square.and.arrow.down", action: chooseImport)
                        .disabled(backup.isBackingUp)
                }
                if let status {
                    Label(status.message, systemImage: status.isError ? "exclamationmark.triangle" : "checkmark.circle")
                        .foregroundStyle(status.isError ? Color.orange : AppTheme.theme.accentColor)
                }
            } header: {
                Text(text("Alle Einstellungen", "All Settings"))
            } footer: {
                Text(text(
                    "Nicht enthalten sind deine Dateien, Scans, der Backup-Verlauf und Passwörter. Die Datei enthält Ordnerpfade. Fehlt ein Ordner beim Import, nennt FileAtlas ihn danach.",
                    "Your files, scans, backup history, and passwords are not included. The file contains folder paths. If a folder is missing during import, FileAtlas lists it afterwards."
                ))
            }

            ChannelTransferSection()

            Section {
                HStack {
                    Button(text("Alle Filtersets sichern…", "Back Up All Filter Sets…"), systemImage: "square.and.arrow.up") {
                        PresetFileActions(vm: vm, isGerman: isGerman).save(vm.presets)
                    }
                    .disabled(vm.presets.isEmpty)
                    Button(text("Filtersets importieren…", "Import Filter Sets…"), systemImage: "square.and.arrow.down") {
                        PresetFileActions(vm: vm, isGerman: isGerman).importPresets()
                    }
                }
            } header: {
                Text(text("Nur Filtersets", "Filter Sets Only"))
            } footer: {
                Text(text(
                    "Ein einzelnes Filterset sicherst du per Rechtsklick darauf. Beim Import bleiben deine anderen Filtersets erhalten.",
                    "To back up a single filter set, right-click it. Importing keeps your other filter sets."
                ))
            }
        }
        .formStyle(.grouped)
        .alert(
            text("Einstellungen ersetzen?", "Replace Settings?"),
            isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } }),
            presenting: pendingImport
        ) { settings in
            Button(text("Ersetzen", "Replace"), role: .destructive) { restore(settings) }
            Button(text("Abbrechen", "Cancel"), role: .cancel) {}
        } message: { settings in
            Text(confirmationMessage(for: settings))
        }
    }

    private func confirmationMessage(for settings: SettingsBackup) -> String {
        if settings.containsOnlyPresets {
            return text(
                "Die Datei enthält nur Filtersets. Gleichnamige Filtersets werden ersetzt, alles andere bleibt unverändert.",
                "The file contains only filter sets. Filter sets with the same name are replaced; everything else stays unchanged."
            )
        }
        return text(
            "Deine jetzigen Einstellungen werden durch die aus der Datei ersetzt. Das lässt sich nicht rückgängig machen. Gespeicherte Orte werden nur ergänzt. Deine Dateien und Scans bleiben unverändert.",
            "Your current settings will be replaced with those from the file. This cannot be undone. Saved locations are only added. Your files and scans stay unchanged."
        )
    }

    private func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        let day = Date().formatted(.iso8601.year().month().day())
        panel.nameFieldStringValue = text("FileAtlas-Einstellungen", "FileAtlas-Settings") + "-\(day).json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let settings = SettingsBackup(capturing: vm, appearance: appearance, language: language, motion: motion, tooltips: tooltips, backup: backup)
            try settings.encoded().write(to: url, options: .atomic)
            status = Status(message: text("Gesichert: \(url.lastPathComponent)", "Saved: \(url.lastPathComponent)"), isError: false)
        } catch {
            status = Status(message: error.localizedDescription, isError: true)
        }
    }

    private func chooseImport() {
        guard let url = SettingsBackup.chooseFile() else { return }
        status = nil
        do {
            pendingImport = try SettingsBackup.decoded(from: Data(contentsOf: url))
        } catch {
            status = Status(message: SettingsBackup.message(for: error, isGerman: isGerman), isError: true)
        }
    }

    private func restore(_ settings: SettingsBackup) {
        do {
            let report = try settings.apply(to: vm, appearance: appearance, language: language, motion: motion, tooltips: tooltips, backup: backup)
            status = Status(message: message(for: report), isError: report != .init())
        } catch {
            status = Status(message: error.localizedDescription, isError: true)
        }
    }

    private func message(for report: SettingsBackup.ImportReport) -> String {
        var lines = [text("Einstellungen importiert.", "Settings imported.")]
        if !report.missingFolders.isEmpty {
            let list = report.missingFolders.joined(separator: ", ")
            lines.append(text("Nicht gefunden und deshalb nicht verknüpft: \(list)", "Not found and therefore not linked: \(list)"))
        }
        if !report.pausedSchedules.isEmpty {
            let list = report.pausedSchedules.joined(separator: ", ")
            lines.append(text(
                "Zeitplan ausgeschaltet, weil Backup-Passwort oder Quelle fehlt: \(list)",
                "Schedule turned off because the backup password or source is missing: \(list)"
            ))
        }
        return lines.joined(separator: "\n")
    }
}
