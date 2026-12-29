//
//  PresetFileActions.swift
//  FileAtlas
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension SettingsBackup {
    @MainActor
    static func chooseFile() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func message(for error: Error, isGerman: Bool) -> String {
        switch error as? ReadError {
        case .newerVersion:
            isGerman
                ? "Die Datei stammt aus einer neueren FileAtlas-Version. Aktualisiere FileAtlas und versuche es noch einmal."
                : "The file was created by a newer version of FileAtlas. Update FileAtlas and try again."
        case .notASettingsFile:
            isGerman
                ? "Die Datei enthält keine passenden FileAtlas-Einstellungen. Es wurde nichts geändert."
                : "The file contains no matching FileAtlas settings. Nothing was changed."
        case nil:
            error.localizedDescription
        }
    }
}

/// Sichert einzelne oder alle Filtersets und importiert sie wieder.
@MainActor
struct PresetFileActions {
    let vm: IndexViewModel
    let isGerman: Bool

    private func text(_ german: String, _ english: String) -> String {
        isGerman ? german : english
    }

    func save(_ presets: [FilterPreset]) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        let name = presets.count == 1 ? presets[0].name : text("Alle Filtersets", "All Filter Sets")
        let safeName = name.replacing("/", with: "-").replacing(":", with: "-")
        panel.nameFieldStringValue = "FileAtlas-Filter - \(safeName).json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SettingsBackup(createdAt: Date(), presets: presets).encoded().write(to: url, options: .atomic)
        } catch {
            show(text("Sichern fehlgeschlagen", "Backup Failed"), error.localizedDescription)
        }
    }

    func importPresets() {
        guard let url = SettingsBackup.chooseFile() else { return }
        do {
            // Aus einer vollständigen Sicherung werden hier nur die Filtersets übernommen.
            guard let presets = try SettingsBackup.decoded(from: Data(contentsOf: url)).presets, !presets.isEmpty else {
                throw SettingsBackup.ReadError.notASettingsFile
            }
            let replaced = vm.presetNamesReplaced(by: presets)
            if !replaced.isEmpty {
                let alert = NSAlert()
                alert.messageText = text("Vorhandene Filtersets ersetzen?", "Replace Existing Filter Sets?")
                alert.informativeText = replaced.joined(separator: ", ")
                alert.addButton(withTitle: text("Ersetzen", "Replace"))
                alert.addButton(withTitle: text("Abbrechen", "Cancel"))
                guard alert.runModal() == .alertFirstButtonReturn else { return }
            }
            try vm.mergePresets(presets)
        } catch {
            show(text("Import fehlgeschlagen", "Import Failed"), SettingsBackup.message(for: error, isGerman: isGerman))
        }
    }

    private func show(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }
}

/// Einträge für das Kontextmenü eines Filtersets.
struct PresetBackupMenuItems: View {
    let preset: FilterPreset

    @Environment(IndexViewModel.self) private var vm
    @Environment(LanguageManager.self) private var language

    private var isGerman: Bool { language.effectiveLanguage == .de }

    var body: some View {
        let actions = PresetFileActions(vm: vm, isGerman: isGerman)
        Button(isGerman ? "Filterset sichern…" : "Back Up Filter Set…", systemImage: "square.and.arrow.up") {
            actions.save([preset])
        }
        Button(isGerman ? "Filtersets importieren…" : "Import Filter Sets…", systemImage: "square.and.arrow.down") {
            actions.importPresets()
        }
    }
}
