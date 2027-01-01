//
//  ResizableSheetFrame.swift
//  FileAtlas
//

import AppKit
import SwiftUI

extension View {
    /// Größe eines Sheets mit langem Inhalt, das sich am Rand größer ziehen lässt.
    /// Auf kleinen Bildschirmen öffnet es niedriger, damit es ganz sichtbar bleibt.
    func resizableSheetFrame(width: CGFloat, height: CGFloat) -> some View {
        let available = (NSScreen.main?.visibleFrame.height ?? height) - 60
        return frame(
            minWidth: width, idealWidth: width, maxWidth: .infinity,
            minHeight: 480, idealHeight: max(480, min(height, available)), maxHeight: .infinity
        )
        .presentationSizing(.fitted)
        .background(ResizableWindowConfiguration())
    }
}

/// SwiftUI legt Sheets ohne veränderbaren Rand an, auch wenn ihr Inhalt flexibel ist.
private struct ResizableWindowConfiguration: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) { view.makeWindowResizable() }

    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            makeWindowResizable()
        }

        func makeWindowResizable() {
            window?.styleMask.insert(.resizable)
        }
    }
}
