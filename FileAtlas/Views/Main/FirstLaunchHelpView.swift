//
//  FirstLaunchHelpView.swift
//  FileAtlas
//
//  Startansicht, solange noch kein Ort hinterlegt ist.
//

import AppKit
import SwiftUI

struct FirstLaunchHelpView: View {
    @Environment(IndexViewModel.self) private var vm
    @Environment(LanguageManager.self) private var language
    @Environment(MotionPreferences.self) private var motion
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var hasAppeared = false

    private var content: FirstLaunchHelpContent {
        FirstLaunchHelpContent(language: language.effectiveLanguage)
    }

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "folder.badge.gearshape")
                .font(.system(size: 58, weight: .medium))
                .foregroundStyle(AppTheme.theme.accentColor)

            Text(content.title)
                .font(.largeTitle.bold())

            Text(content.introduction)
                .font(.title3)
                .foregroundStyle(AppTheme.theme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 580)

            HStack(spacing: 12) {
                Button {
                    vm.addFolders()
                } label: {
                    Label(content.addFolderTitle, systemImage: "folder.badge.plus")
                }
                .fileAtlasPrimaryActionStyle()

                Button {
                    FirstLaunchHelpAction.openManual(for: language.effectiveLanguage)
                } label: {
                    Label(content.manualButtonTitle, systemImage: "book")
                }
                .buttonStyle(.bordered)
            }

            VStack(spacing: 10) {
                Text(content.aiHeading)
                    .font(.headline)

                HStack(spacing: 12) {
                    ForEach(FirstLaunchAIService.allCases) { service in
                        FirstLaunchAIServiceButton(service: service) {
                            FirstLaunchHelpAction.copyPromptAndOpen(
                                service,
                                language: language.effectiveLanguage
                            )
                        }
                        .fileAtlasTooltip(text: Text(verbatim: content.serviceHelp(service)))
                    }
                }
            }

            Text(content.privacyNote)
                .font(.callout)
                .foregroundStyle(AppTheme.theme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 620)
        }
        .opacity(hasAppeared || !motionEnabled ? 1 : 0)
        .offset(y: hasAppeared || !motionEnabled ? 0 : 18)
        .scaleEffect(hasAppeared || !motionEnabled ? 1 : 0.985)
        .animation(motionEnabled ? FileAtlasMotion.staged : nil, value: hasAppeared)
        .padding(36)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { hasAppeared = true }
    }

    private var motionEnabled: Bool {
        !motion.reduceMotion && !systemReduceMotion
    }
}

private struct FirstLaunchAIServiceButton: View {
    @Environment(MotionPreferences.self) private var motion
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    let service: FirstLaunchAIService
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                AIServiceLogo(service: service)
                    .offset(y: isMotionEnabled && isHovered ? -1 : 0)
                Text(service.title)
            }
        }
        .buttonStyle(.bordered)
        .scaleEffect(isMotionEnabled && isHovered ? 1.025 : 1)
        .offset(y: isMotionEnabled && isHovered ? -2 : 0)
        .shadow(
            color: isMotionEnabled && isHovered ? AppTheme.theme.accentColor.opacity(0.24) : .clear,
            radius: 7,
            y: 3
        )
        .animation(isMotionEnabled ? FileAtlasMotion.quick : nil, value: isHovered)
        .onHover { isHovered = $0 }
    }

    private var isMotionEnabled: Bool {
        !motion.reduceMotion && !systemReduceMotion
    }
}

private struct AIServiceLogo: View {
    let service: FirstLaunchAIService

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .scaledToFit()
            .frame(width: 18, height: 18)
            .accessibilityHidden(true)
    }

    private var image: NSImage {
        guard let url = Bundle.main.url(
            forResource: service.logoResource.name,
            withExtension: service.logoResource.fileExtension
        ) else {
            return NSImage()
        }
        return NSImage(contentsOf: url) ?? NSImage()
    }
}
