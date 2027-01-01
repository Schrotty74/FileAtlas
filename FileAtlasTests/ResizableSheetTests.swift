//
//  ResizableSheetTests.swift
//  FileAtlasTests
//

import AppKit
import SwiftUI
import Testing
@testable import FileAtlas

@MainActor
struct ResizableSheetTests {
    @Observable
    final class Model { var text = "Inhalt" }

    private struct Host: View {
        let model: Model

        var body: some View {
            Color.clear.frame(width: 400, height: 300)
                .sheet(isPresented: .constant(true)) {
                    Form { Text(verbatim: model.text) }
                        .formStyle(.grouped)
                        .resizableSheetFrame(width: 460, height: 720)
                }
        }
    }

    @Test func sheetOpensAtIdealHeightAndCanBeResized() async throws {
        let model = Model()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Host(model: model))
        window.orderBack(nil)
        defer { window.close() }

        for _ in 0..<40 where window.attachedSheet == nil { try await Task.sleep(for: .milliseconds(50)) }
        let sheet = try #require(window.attachedSheet)
        #expect(sheet.styleMask.contains(.resizable))
        #expect(sheet.contentLayoutRect.size == CGSize(width: 460, height: 720))

        // Die selbst gewählte Größe bleibt, wenn sich der Inhalt ändert.
        sheet.setContentSize(NSSize(width: 600, height: 800))
        model.text = "Neuer Inhalt"
        try await Task.sleep(for: .milliseconds(500))
        #expect(sheet.contentLayoutRect.size == CGSize(width: 600, height: 800))
        #expect(sheet.styleMask.contains(.resizable))
        window.endSheet(sheet)
    }
}
