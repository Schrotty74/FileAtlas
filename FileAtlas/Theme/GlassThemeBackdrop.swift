//
//  GlassThemeBackdrop.swift
//  FileAtlas
//
//  Hintergrund des Themas „Glas“ in der eingestellten Transparenz.
//

import SwiftUI

/// Rechnet den Reglerwert in zwei Schichten um. Bei `standardOpacity` bleibt das Glas unverändert.
nonisolated struct GlassLevel: Equatable {
    static let standardOpacity = 0.5
    /// Auch ganz links bleibt so viel Glas stehen, damit die Schrift lesbar ist.
    static let minimumMaterial = 0.45

    /// Stärke des Milchglases. Unter 1 scheint der Hintergrund auch unscharf gefiltert durch.
    let material: Double
    /// Deckkraft der Farbe, die über dem Glas liegt.
    let cover: Double

    init(opacity: Double, reduceTransparency: Bool) {
        let value = min(max(opacity, reduceTransparency ? Self.standardOpacity : 0), 1)
        material = min(1, Self.minimumMaterial + (1 - Self.minimumMaterial) * value / Self.standardOpacity)
        cover = max(0, (value - Self.standardOpacity) / (1 - Self.standardOpacity))
    }
}

struct GlassThemeBackdrop: View {
    let isGlowAnimated: Bool
    @Environment(AppearanceManager.self) private var appearance
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let level = GlassLevel(opacity: appearance.glassOpacity, reduceTransparency: reduceTransparency)
        FullSurfaceGlassBackdrop(isGlowAnimated: isGlowAnimated && level.cover < 1, materialOpacity: level.material)
            .overlay(AppTheme.glassCover.opacity(level.cover))
            .allowsHitTesting(false)
    }
}
