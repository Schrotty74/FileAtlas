//
//  ThemedWindowBackground.swift
//  FileAtlas
//

import SwiftUI

extension View {
    /// Hinterlegt Fenster, Sheets und Popover mit der Farbe des gewählten Themas und gibt ihnen Glas-Knöpfe.
    /// Ohne das bleiben sie im neutralen Grau von macOS.
    /// Sheets und Popover sind im dunklen Modus heller als das abgedunkelte Fenster dahinter,
    /// damit ihr Rand erkennbar bleibt. Eigene Fenster brauchen das nicht (`isRaised: false`).
    func themedWindowBackground(isRaised: Bool = true) -> some View {
        modifier(ThemedWindowBackground(isRaised: isRaised))
    }
}

private struct ThemedWindowBackground: ViewModifier {
    let isRaised: Bool
    @Environment(AppearanceManager.self) private var appearance

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .fileAtlasGlassButtons()
            .background { background.ignoresSafeArea() }
    }

    /// Liest `appearance`, damit ein Themenwechsel das offene Fenster sofort umfärbt.
    @ViewBuilder
    private var background: some View {
        if appearance.colorTheme == .glass {
            // Ohne Bewegung, damit Listen und Formulare ruhig lesbar bleiben.
            GlassThemeBackdrop(isGlowAnimated: false)
                .overlay(color)
                .allowsHitTesting(false)
        } else {
            color
        }
    }

    private var color: Color {
        isRaised
            ? Color(light: AppTheme.windowBackground, dark: AppTheme.surfaceRaised)
            : AppTheme.windowBackground
    }
}
