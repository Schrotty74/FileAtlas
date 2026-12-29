//
//  InfoContactSettingsSection.swift
//  FileAtlas
//
//  Einstellungen: Version, Updates und Kontakt.
//

import SwiftUI

struct InfoContactSettingsSection: View {
    @Environment(IndexViewModel.self) private var vm
    @Environment(LanguageManager.self) private var language

    var body: some View {
        Form {
            Section(language.text("Info & Kontakt", "Info & Contact")) {
                Text(appVersionText)
                    .foregroundStyle(AppTheme.theme.textPrimary)

                Toggle(language.text("Beim Start nach Updates suchen", "Check for updates on launch"), isOn: Bindable(vm).automaticUpdateChecksEnabled)

                Picker(language.text("Release-Kanal", "Release channel"), selection: Bindable(vm).updateReleaseChannel) {
                    Text(language.text("Nur Final", "Final releases only")).tag(UpdateReleaseChannel.finalOnly)
                    Text(language.text("Beta und Final", "Beta and final releases")).tag(UpdateReleaseChannel.betaAndFinal)
                }
                .disabled(!vm.automaticUpdateChecksEnabled)

                Text(language.text("Die Prüfung kontaktiert ausschließlich GitHub Releases und lädt keine App automatisch herunter.", "The check contacts GitHub Releases only and never downloads the app automatically."))
                    .font(.caption)
                    .foregroundStyle(AppTheme.theme.textSecondary)

                if let availableUpdate = vm.availableUpdate {
                    Button {
                        vm.openAvailableUpdate()
                    } label: {
                        Label(
                            String(
                                format: language.text("Release %@ auf GitHub öffnen", "Open release %@ on GitHub"),
                                availableUpdate.versionTag
                            ),
                            systemImage: "arrow.up.forward.app.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.theme.accentColor)
                }

                Button {
                    Task { await vm.checkForUpdates(force: true) }
                } label: {
                    HStack {
                        if vm.isCheckingForUpdates {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text(language.text("Nach Updates suchen", "Check for updates"))
                    }
                }
                .disabled(vm.isCheckingForUpdates)

                if let updateCheckStatusMessage = vm.updateCheckStatusMessage {
                    Text(updateCheckStatusMessage)
                        .font(.caption)
                        .foregroundStyle(AppTheme.theme.textSecondary)
                }

                if let issuesURL = URL(string: "https://github.com/Schrotty74/FileAtlas/issues") {
                    Link(language.text("Fehler auf GitHub melden", "Report a bug on GitHub"), destination: issuesURL)
                }

                Text(language.text("Bitte Fehler und Vorschläge direkt auf GitHub melden.", "Please report bugs and suggestions directly on GitHub."))
                    .font(.caption)
                    .foregroundStyle(AppTheme.theme.textSecondary)
            }
        }
        .formStyle(.grouped)
    }

    private var appVersionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return language.text("Version \(version ?? build ?? "-")", "Version \(version ?? build ?? "-")")
    }
}
