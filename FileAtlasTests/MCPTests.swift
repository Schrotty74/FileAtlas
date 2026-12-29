import Foundation
import Testing
@testable import FileAtlas

struct MCPTests {
    // MARK: - Eintragen

    @Test
    func commandsQuoteThePathAndUseTheChannelName() {
        let executable = URL(filePath: "/Applications/My App's/FileAtlas.app/Contents/MacOS/FileAtlas")
        let final = MCPSetup(executableURL: executable, channel: .final)
        let quoted = "'/Applications/My App'\\''s/FileAtlas.app/Contents/MacOS/FileAtlas'"

        #expect(final.command(for: .claudeCode) == "claude mcp add --scope user fileatlas -- \(quoted) mcp")
        #expect(final.command(for: .codex) == "codex mcp add fileatlas -- \(quoted) mcp")
        #expect(final.command(for: .antigravity) == "agy mcp add fileatlas \(quoted) mcp")
        #expect(MCPSetup(executableURL: executable, channel: .beta).serverName == "fileatlas-beta")
        #expect(MCPSetup(executableURL: executable, channel: .development).serverName == "fileatlas-dev")
    }

    @Test
    func jsonConfigurationContainsTheUnquotedPath() throws {
        let executable = URL(filePath: "/Applications/FileAtlas.app/Contents/MacOS/FileAtlas")
        let json = MCPSetup(executableURL: executable, channel: .final).jsonConfiguration
        let object = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: [String: [String: Any]]])
        let entry = try #require(object["mcpServers"]?["fileatlas"])

        #expect(entry["command"] as? String == "/Applications/FileAtlas.app/Contents/MacOS/FileAtlas")
        #expect(entry["args"] as? [String] == ["mcp"])
    }

    // MARK: - Abfragen

    private func entry(_ path: String, _ size: Int64, group: UUID? = nil) -> FileEntry {
        let url = URL(filePath: path)
        return FileEntry(
            name: url.lastPathComponent, path: url, size: size,
            created: Date(timeIntervalSince1970: 0), modified: Date(timeIntervalSince1970: 0),
            fileExtension: url.pathExtension, isDirectory: false,
            isDuplicate: group != nil, duplicateGroupID: group
        )
    }

    private var queries: MCPQueries {
        let group = UUID()
        let old = Snapshot(date: Date(timeIntervalSince1970: 100), rootPaths: ["/Demo/"], entries: [
            entry("/Demo/removed.txt", 50), entry("/Demo/grown.txt", 100),
        ])
        let new = Snapshot(date: Date(timeIntervalSince1970: 200), rootPaths: ["/Demo/"], entries: [
            entry("/Demo/grown.txt", 300),
            entry("/Demo/A/copy.txt", 70, group: group), entry("/Demo/B/copy.txt", 70, group: group),
            entry("/Demo/A/one.dmg", 1_000), entry("/Demo/B/two.dmg", 1_000),
        ])
        return MCPQueries(scans: [MCPScan(new), MCPScan(old)], unreadable: [])
    }

    private func bytes(_ value: Any?) -> Int64? { (value as? [String: Any])?["bytes"] as? Int64 }

    @Test
    func duplicatesSeparateConfirmedFromPossible() throws {
        let confirmed = try queries.duplicates(MCPArguments(values: [:]))
        #expect(confirmed["total"] as? Int == 1)
        #expect(bytes(confirmed["total_reclaimable"]) == 70)

        let possible = try queries.duplicates(MCPArguments(values: ["kind": "possible"]))
        #expect(possible["total"] as? Int == 1)
        #expect(bytes(possible["total_reclaimable"]) == 1_000)
    }

    @Test
    func storageSumsFolders() throws {
        let result = try queries.storage(MCPArguments(values: ["by": "folders"]))
        let items = try #require(result["items"] as? [[String: Any]])
        #expect(items.compactMap { $0["path"] as? String } == ["/Demo/A", "/Demo/B"])
        #expect(bytes(items.first?["size"]) == 1_070)
    }

    @Test
    func changesCompareTheTwoNewestScans() throws {
        let result = try queries.changes(MCPArguments(values: [:]))
        let summary = try #require(result["summary"] as? [String: Any])
        let counts = ["added", "removed", "changed"].map { (summary[$0] as? [String: Any])?["count"] as? Int }
        #expect(counts == [4, 1, 1])
        #expect(bytes(summary["net_size"]) == 2_290)
    }

    @Test
    func loaderDoesNotCreateAMissingFolder() {
        let missing = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        #expect(throws: MCPToolError.self) { try MCPScanLoader(directory: missing).load() }
        #expect(!FileManager.default.fileExists(atPath: missing.path(percentEncoded: false)))
    }
}
