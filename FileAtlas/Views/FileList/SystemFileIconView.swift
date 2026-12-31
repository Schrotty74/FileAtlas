//
//  SystemFileIconView.swift
//  FileAtlas
//
//  Lazy geladene System-Icons für Dateien, Apps und Ordner.
//

import SwiftUI
import AppKit

struct SystemFileIconView: View {
    let entry: FileEntry
    var size: CGFloat = 16
    var iconDisplayMode: IconDisplayMode = .real

    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @State private var loadedIcon: (key: String, image: CGImage)?

    var body: some View {
        let usesFallbackIcon = SystemFileIconCache.usesFallbackIcon(for: entry)
        let request = iconDisplayMode == .real && !usesFallbackIcon
            ? SystemFileIconRequest(entry: entry, pixelSize: Int((size * displayScale).rounded(.up)), isDark: colorScheme == .dark)
            : nil

        Group {
            if let request, let icon = availableIcon(for: request) {
                Image(decorative: icon, scale: displayScale)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                genericIcon(usesFallbackIcon: iconDisplayMode == .real && usesFallbackIcon)
            }
        }
        .frame(width: size, height: size)
        .task(id: request?.key) {
            guard let request, availableIcon(for: request) == nil,
                  let icon = await SystemFileIconCache.shared.icon(for: request)
            else { return }
            loadedIcon = (request.key, icon)
        }
    }

    /// Schon geladene Symbole erscheinen beim Scrollen sofort.
    private func availableIcon(for request: SystemFileIconRequest) -> CGImage? {
        if let loadedIcon, loadedIcon.key == request.key { return loadedIcon.image }
        return SystemFileIconCache.cachedIcon(for: request)
    }

    private func genericIcon(usesFallbackIcon: Bool) -> some View {
        Image(systemName: usesFallbackIcon ? "film" : FileRowView.icon(for: entry))
            .font(.system(size: max(12, size - 2)))
            .foregroundStyle(usesFallbackIcon ? AppTheme.gold : AppTheme.theme.accentColor)
    }
}

nonisolated struct SystemFileIconRequest: Sendable {
    let key: String
    let path: String
    let pixelSize: Int
    let isDark: Bool

    init(entry: FileEntry, pixelSize: Int, isDark: Bool) {
        path = entry.path.path(percentEncoded: false)
        self.pixelSize = pixelSize
        self.isDark = isDark

        let ext = FilterPreset.normalize(entry.fileExtension)
        // Ordner und Apps können ein eigenes Symbol haben. Mit dem Änderungsdatum
        // wird ein neu gesetztes Symbol nach dem nächsten Scan geladen.
        let source = entry.isDirectory || ext == "app" || ext.isEmpty
            ? "path:\(entry.modified.timeIntervalSinceReferenceDate):\(path)"
            : "ext:\(ext)"
        key = "\(pixelSize):\(isDark):\(source)"
    }
}

/// Lädt Symbole abseits des Hauptthreads und verkleinert sie gleich auf die Anzeigegröße.
/// Sonst müsste das große Original beim Scrollen gezeichnet werden.
actor SystemFileIconCache {
    static let shared = SystemFileIconCache()
    private nonisolated static let fallbackIconExtensions: Set<String> = ["mkv"]

    /// NSCache ist threadsicher. Ein Symbol belegt in der Dateiliste etwa 4 KB.
    private nonisolated(unsafe) static let icons: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 64 * 1_024 * 1_024
        return cache
    }()

    nonisolated static func cachedIcon(for request: SystemFileIconRequest) -> CGImage? {
        icons.object(forKey: request.key as NSString)
    }

    func icon(for request: SystemFileIconRequest) -> CGImage? {
        if let cached = Self.cachedIcon(for: request) { return cached }
        // Die Zeile wurde schon weitergescrollt.
        guard !Task.isCancelled, let icon = Self.render(request) else { return nil }
        Self.icons.setObject(icon, forKey: request.key as NSString, cost: icon.bytesPerRow * icon.height)
        return icon
    }

    private nonisolated static func render(_ request: SystemFileIconRequest) -> CGImage? {
        guard request.pixelSize > 0,
              let colorSpace = CGColorSpace(name: CGColorSpace.displayP3),
              let context = CGContext(
                data: nil, width: request.pixelSize, height: request.pixelSize, bitsPerComponent: 8, bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              )
        else { return nil }
        context.interpolationQuality = .high

        let image = NSWorkspace.shared.icon(forFile: request.path)
        let appearance = NSAppearance(named: request.isDark ? .darkAqua : .aqua) ?? .currentDrawing()
        appearance.performAsCurrentDrawingAppearance {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            image.draw(in: NSRect(x: 0, y: 0, width: request.pixelSize, height: request.pixelSize))
            NSGraphicsContext.restoreGraphicsState()
        }
        return context.makeImage()
    }

    nonisolated static func usesFallbackIcon(for entry: FileEntry) -> Bool {
        fallbackIconExtensions.contains(FilterPreset.normalize(entry.fileExtension))
    }
}
