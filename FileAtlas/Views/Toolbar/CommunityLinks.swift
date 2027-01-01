import AppKit
import SwiftUI

struct GitHubMark: View {
    let size: CGFloat

    var body: some View {
        Button {
            NSWorkspace.shared.open(URL(string: "https://github.com/Schrotty74/FileAtlas")!)
        } label: {
            Image(nsImage: image(named: "github-invertocat-black"))
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .padding(size * 0.12)
                .toolbarLogoTile(size: size)
        }
        .buttonStyle(.plain)
        .fileAtlasTooltip("FileAtlas auf GitHub")
        .accessibilityLabel("FileAtlas auf GitHub")
    }
}

/// Gemeinsame Fläche der Logos in der Werkzeugleiste. Farben kommen aus dem
/// gewählten Farbthema und folgen der hellen oder dunklen Darstellung.
private struct ToolbarLogoTile: ViewModifier {
    @Environment(AppearanceManager.self) private var appearance
    let size: CGFloat
    @Environment(MotionPreferences.self) private var motion
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var isHovered = false

    func body(content: Content) -> some View {
        // Der Zugriff sorgt dafür, dass ein Themenwechsel die Logos neu zeichnet.
        let _ = appearance.colorTheme
        let shape = RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
        content
            .foregroundStyle(AppTheme.toolbarLogo)
            .frame(width: size, height: size)
            .background(AppTheme.surfaceRaised, in: shape)
            .overlay(shape.strokeBorder(isHovered ? AppTheme.toolbarLogo : AppTheme.stroke, lineWidth: 1))
            .scaleEffect(isHovered && !motion.reduceMotion && !systemReduceMotion ? 1.1 : 1)
            .animation(FileAtlasMotion.quick, value: isHovered)
            .onHover { hovering in
                if #available(macOS 27.0, *) { isHovered = hovering }
            }
    }
}

extension View {
    func toolbarLogoTile(size: CGFloat) -> some View {
        modifier(ToolbarLogoTile(size: size))
    }
}

private func image(named name: String) -> NSImage {
    guard let url = Bundle.main.url(forResource: name, withExtension: "svg") else {
        return NSImage()
    }
    return NSImage(contentsOf: url) ?? NSImage()
}
