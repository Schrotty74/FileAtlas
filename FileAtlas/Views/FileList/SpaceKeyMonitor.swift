//
//  SpaceKeyMonitor.swift
//  FileAtlas
//
//  Leertaste für Quick Look abfangen, ohne Texteingaben zu stören.
//

import AppKit
import SwiftUI

struct SpaceKeyMonitor: NSViewRepresentable {
    let onSpace: () -> Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(onSpace: onSpace)
    }

    func makeNSView(context: Context) -> NSView {
        context.coordinator.install()
        return NSView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onSpace = onSpace
        context.coordinator.install()
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.uninstall()
    }

    final class Coordinator {
        var onSpace: () -> Bool
        private var monitor: Any?

        init(onSpace: @escaping () -> Bool) {
            self.onSpace = onSpace
        }

        func install() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard event.charactersIgnoringModifiers == " ",
                      !Self.isTextInputActive(),
                      event.modifierFlags.intersection([.command, .option, .control]).isEmpty
                else {
                    return event
                }

                guard !event.isARepeat else { return nil }
                return self?.onSpace() == true ? nil : event
            }
        }

        func uninstall() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
            monitor = nil
        }

        private static func isTextInputActive() -> Bool {
            MainActor.assumeIsolated {
                NSApp.keyWindow?.firstResponder is NSTextView
            }
        }
    }
}
