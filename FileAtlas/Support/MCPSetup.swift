//
//  MCPSetup.swift
//  FileAtlas
//
//  Befehle, mit denen Nutzer den eingebauten Nur-Lese-MCP in KI-Apps eintragen.
//  FileAtlas ändert deren Einstellungen nie selbst.
//

import Foundation

nonisolated struct MCPSetup {
    let executableURL: URL
    let serverName: String

    init(
        executableURL: URL = Bundle.main.executableURL ?? Bundle.main.bundleURL,
        channel: SnapshotStore.StorageChannel = SnapshotStore.storageChannel
    ) {
        self.executableURL = executableURL
        // Eigene Namen, damit Dev, Beta und Final nebeneinander eingetragen sein können.
        serverName = switch channel {
        case .final: "fileatlas"
        case .beta: "fileatlas-beta"
        case .development, .test: "fileatlas-dev"
        }
    }

    enum Client: String, CaseIterable, Identifiable {
        case claudeCode = "Claude Code"
        case codex = "Codex"
        case antigravity = "Antigravity"

        var id: String { rawValue }
    }

    private var executablePath: String { executableURL.path(percentEncoded: false) }

    func command(for client: Client) -> String {
        let path = "'" + executablePath.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return switch client {
        case .claudeCode: "claude mcp add --scope user \(serverName) -- \(path) mcp"
        case .codex: "codex mcp add \(serverName) -- \(path) mcp"
        case .antigravity: "agy mcp add \(serverName) \(path) mcp"
        }
    }

    /// Eintrag für Claude Desktop und andere Apps mit demselben Format.
    var jsonConfiguration: String {
        let object = ["mcpServers": [serverName: MCPServerEntry(command: executablePath, args: ["mcp"])]]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(object) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Direkt aus dem DMG oder von macOS isoliert gestartet liegt die App auf einem
    /// schreibgeschützten Volume. Ihr Pfad gilt dann nur vorübergehend.
    var isAtTemporaryLocation: Bool {
        (try? executableURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? false
    }

    static func guideURL(isGerman: Bool) -> URL {
        URL(string: "https://github.com/Schrotty74/FileAtlas/blob/main/\(isGerman ? "MCP.de.md" : "MCP.md")")!
    }
}

private nonisolated struct MCPServerEntry: Encodable {
    let command: String
    let args: [String]
}
