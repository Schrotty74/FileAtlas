//
//  HelpMenu.swift
//  FileAtlas
//
//  Dauerhafter Zugriff auf Handbuch und KI-Hilfe: Knopf in der Werkzeugleiste
//  und dieselben Einträge im Menü „Hilfe".
//

import SwiftUI

struct HelpMenuItems: View {
    let language: AppLanguage

    private var content: FirstLaunchHelpContent {
        FirstLaunchHelpContent(language: language)
    }

    var body: some View {
        Button {
            FirstLaunchHelpAction.openManual(for: language)
        } label: {
            Label(content.manualButtonTitle, systemImage: "book")
        }

        Section(content.aiMenuHeading) {
            ForEach(FirstLaunchAIService.allCases) { service in
                Button {
                    FirstLaunchHelpAction.copyPromptAndOpen(service, prompt: content.questionPrompt)
                } label: {
                    Label {
                        Text(verbatim: service.title)
                    } icon: {
                        // Menüs zeigen Bilder in ihrer eigenen Größe.
                        Image(nsImage: service.logoImage(size: 16))
                    }
                }
            }
        }
    }
}

struct HelpMenuButton: View {
    @Environment(LanguageManager.self) private var language

    /// So groß wie das GitHub-Logo daneben.
    let size: CGFloat

    private var content: FirstLaunchHelpContent {
        FirstLaunchHelpContent(language: language.effectiveLanguage)
    }

    var body: some View {
        Menu {
            HelpMenuItems(language: language.effectiveLanguage)
        } label: {
            Image(systemName: "sparkles")
                .font(.system(size: size * 0.58, weight: .semibold))
                .toolbarLogoTile(size: size)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .fileAtlasTooltip(text: Text(verbatim: content.helpButtonTooltip))
        .accessibilityLabel(Text(verbatim: content.helpButtonTitle))
    }
}
