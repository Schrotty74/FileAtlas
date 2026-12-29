//
//  MCPSettingsSection.swift
//  FileAtlas
//

import AppKit
import SwiftUI

/// Erklärt den eingebauten Nur-Lese-MCP und kopiert die Befehle zum Eintragen.
struct MCPSettingsSection: View {
    @Environment(LanguageManager.self) private var language
    @State private var copiedItem: String?

    private let setup = MCPSetup()

    private var isGerman: Bool { language.effectiveLanguage == .de }

    private func text(_ german: String, _ english: String) -> String {
        isGerman ? german : english
    }

    var body: some View {
        Form {
            Section(text("FileAtlas mit KI-Agenten nutzen", "Use FileAtlas with AI agents")) {
                Text(text(
                    "Frag Claude, Codex oder Antigravity nach doppelten Dateien, Speicherfressern und Änderungen in deinen gescannten Ordnern. FileAtlas muss dafür nicht geöffnet sein.",
                    "Ask Claude, Codex, or Antigravity about duplicate files, what takes up space, and changes in your scanned folders. FileAtlas does not need to be open."
                ))
                Label(
                    text("Nur Lesezugriff: Dateien löschen, verschieben oder ändern ist nicht möglich.",
                         "Read-only: files cannot be deleted, moved, or changed."),
                    systemImage: "lock"
                )
            }

            if setup.isAtTemporaryLocation {
                Section {
                    Label(text("Bitte FileAtlas zuerst in den Ordner „Programme“ verschieben und neu öffnen. Am jetzigen Ort würde der Eintrag später nicht mehr funktionieren.",
                               "Move FileAtlas to the Applications folder and reopen it first. At its current location, the entry would stop working later."),
                          systemImage: "exclamationmark.triangle")
                }
            } else {
                commands
            }

            Section(text("Datenschutz", "Privacy")) {
                Text(text(
                    "Datei- und Ordnernamen, Pfade, Größen und Datumsangaben aus den Antworten gehen an die KI-App und bei Cloud-Diensten an deren Anbieter. Der Inhalt deiner Dateien wird nicht gelesen.",
                    "File and folder names, paths, sizes, and dates in the answers go to the AI app and, for cloud services, to its provider. The contents of your files are not read."
                ))
                Link(text("Anleitung auf GitHub öffnen", "Open the guide on GitHub"), destination: MCPSetup.guideURL(isGerman: isGerman))
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var commands: some View {
        Section {
            ForEach(MCPSetup.Client.allCases) { client in
                copyRow(client.rawValue, title: text("Befehl kopieren", "Copy Command"), content: setup.command(for: client))
            }
        } header: {
            Text(text("Im Terminal eintragen", "Add in Terminal"))
        } footer: {
            Text(text("Befehl kopieren, im Terminal einfügen und mit der Eingabetaste ausführen. Danach die KI-App neu starten.",
                      "Copy the command, paste it into Terminal, and press Return. Then restart the AI app."))
        }

        Section {
            copyRow(text("Claude Desktop und andere", "Claude Desktop and others"),
                    title: text("Eintrag kopieren", "Copy Entry"), content: setup.jsonConfiguration)
        } header: {
            Text(text("In einer Konfigurationsdatei eintragen", "Add to a configuration file"))
        } footer: {
            Text(text("Den Eintrag in die MCP-Konfigurationsdatei der App einfügen. Vorhandene Einträge dabei behalten.",
                      "Paste the entry into the app’s MCP configuration file. Keep any existing entries."))
        }
    }

    private func copyRow(_ name: String, title: String, content: String) -> some View {
        LabeledContent(name) {
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(content, forType: .string)
                copiedItem = name
            } label: {
                if copiedItem == name {
                    Label(text("Kopiert", "Copied"), systemImage: "checkmark")
                } else {
                    Label(title, systemImage: "doc.on.doc")
                }
            }
            .accessibilityLabel("\(name): \(copiedItem == name ? text("Kopiert", "Copied") : title)")
        }
    }
}
