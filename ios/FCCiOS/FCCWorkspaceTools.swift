import Foundation

enum FCCWorkspaceTools {
    typealias WriteApproval = (String, String) async -> Bool

    static func claudeDefinitions() -> [[String: Any]] {
        [
            [
                "name": "list_files",
                "description": "List files and folders inside the selected workspace. The path is relative to the workspace root; omit it to list the root.",
                "input_schema": [
                    "type": "object",
                    "properties": ["path": ["type": "string"]],
                    "required": []
                ]
            ],
            [
                "name": "read_file",
                "description": "Read a UTF-8 text file inside the selected workspace.",
                "input_schema": [
                    "type": "object",
                    "properties": ["path": ["type": "string"]],
                    "required": ["path"]
                ]
            ],
            [
                "name": "write_file",
                "description": "Create or replace a UTF-8 text file inside the selected workspace. The user must approve every write.",
                "input_schema": [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string"],
                        "content": ["type": "string"]
                    ],
                    "required": ["path", "content"]
                ]
            ],
            [
                "name": "search_files",
                "description": "Search text files in the selected workspace for a case-insensitive phrase.",
                "input_schema": [
                    "type": "object",
                    "properties": ["query": ["type": "string"]],
                    "required": ["query"]
                ]
            ]
        ]
    }

    static func responsesDefinitions() -> [[String: Any]] {
        claudeDefinitions().map { tool in
            [
                "type": "function",
                "name": tool["name"] as? String ?? "",
                "description": tool["description"] as? String ?? "",
                "parameters": tool["input_schema"] as? [String: Any] ?? ["type": "object"],
                "strict": false
            ]
        }
    }

    static func execute(
        name: String,
        arguments: [String: Any],
        workspace: URL?,
        approveWrite: @escaping WriteApproval
    ) async throws -> String {
        guard let workspace else {
            throw toolError("作業フォルダーが選択されていません。先にフォルダーを選択してください。")
        }

        switch name {
        case "list_files":
            let path = arguments["path"] as? String ?? ""
            guard path.utf8.count <= 1024 else {
                throw toolError("フォルダーパスが長すぎます。")
            }
            guard !isSensitivePath(path) else {
                throw toolError("機密情報を含む可能性があるフォルダーは一覧表示できません。")
            }
            let folder = try resolve(path, in: workspace)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                throw toolError("フォルダーが見つかりません: \(path)")
            }
            let entries = try FileManager.default.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
            let names = try entries
                .filter { ![".git", "node_modules", ".venv", "__pycache__"].contains($0.lastPathComponent) }
                .filter { !isSensitivePath($0.lastPathComponent) }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                .prefix(200)
                .map { url -> String in
                    let isDirectory = try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
                    return url.lastPathComponent + (isDirectory ? "/" : "")
                }
            return names.isEmpty ? "(empty)" : names.joined(separator: "\n")

        case "read_file":
            guard let path = arguments["path"] as? String else {
                throw toolError("path is required")
            }
            guard path.utf8.count <= 1024 else {
                throw toolError("ファイルパスが長すぎます。")
            }
            guard !isSensitivePath(path) else {
                throw toolError("機密情報を含む可能性があるファイルは読み取れません: \\(path)")
            }
            let file = try resolve(path, in: workspace)
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true else {
                throw toolError("通常ファイルではありません: \(path)")
            }
            guard (values.fileSize ?? 0) <= 1_000_000 else {
                throw toolError("ファイルが大きすぎます（上限1 MB）: \(path)")
            }
            let data = try Data(contentsOf: file)
            guard let text = String(data: data, encoding: .utf8) else {
                throw toolError("UTF-8テキストではありません: \(path)")
            }
            return text

        case "write_file":
            guard let path = arguments["path"] as? String,
                  let content = arguments["content"] as? String else {
                throw toolError("path and content are required")
            }
            guard path.utf8.count <= 1024 else {
                throw toolError("ファイルパスが長すぎます。")
            }
            guard content.utf8.count <= 262_144 else {
                throw toolError("書き込み内容が大きすぎます（上限256 KB）。")
            }
            guard !isSensitivePath(path) else {
                throw toolError("機密情報を含む可能性があるファイルへの書き込みは許可されていません: \\(path)")
            }
            let file = try resolve(path, in: workspace)
            let parent = file.deletingLastPathComponent()
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: parent.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                throw toolError("親フォルダーが存在しません: \(parent.lastPathComponent)")
            }
            guard await approveWrite(path, content) else {
                return "User denied the file change. Do not retry this write unless the user asks."
            }
            try Data(content.utf8).write(to: file, options: .atomic)
            return "Wrote \(content.utf8.count) bytes to \(path)."

        case "search_files":
            guard let query = arguments["query"] as? String, !query.isEmpty else {
                throw toolError("query is required")
            }
            guard query.utf8.count <= 256 else {
                throw toolError("検索語が長すぎます（上限256 bytes）。")
            }
            let root = workspace.resolvingSymlinksInPath().standardizedFileURL
            let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            )
            var matches: [String] = []
            var inspected = 0
            var visited = 0
            var totalBytes = 0
            while let file = enumerator?.nextObject() as? URL,
                  visited < 2_000, inspected < 300, matches.count < 80 {
                visited += 1
                if [".git", "node_modules", ".venv", "__pycache__", ".ssh"].contains(file.lastPathComponent) {
                    enumerator?.skipDescendants()
                    continue
                }
                let relativePath = file.path.replacingOccurrences(of: root.path + "/", with: "")
                guard !isSensitivePath(relativePath),
                      let safeFile = try? resolve(relativePath, in: workspace) else {
                    continue
                }
                let values = try? safeFile.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                let fileSize = values?.fileSize ?? 0
                guard values?.isRegularFile == true,
                      fileSize <= 1_000_000,
                      totalBytes + fileSize <= 20_000_000 else {
                    continue
                }
                inspected += 1
                totalBytes += fileSize
                guard let text = try? String(contentsOf: safeFile, encoding: .utf8) else { continue }
                for (index, line) in text.components(separatedBy: .newlines).enumerated() where line.localizedCaseInsensitiveContains(query) {
                    let relative = file.path.replacingOccurrences(of: root.path + "/", with: "")
                    matches.append("\(relative):\(index + 1): \(line.prefix(240))")
                    if matches.count >= 80 { break }
                }
            }
            return matches.isEmpty ? "No matches found." : matches.joined(separator: "\n")

        default:
            throw toolError("Unsupported workspace tool: \(name)")
        }
    }

    private static func isSensitivePath(_ path: String) -> Bool {
        let components = path.split(separator: "/").map { $0.lowercased() }
        let blockedDirectories: Set<String> = [".git", ".ssh", ".aws", ".azure", ".config"]
        if components.contains(where: { blockedDirectories.contains($0) }) {
            return true
        }
        guard let name = components.last else { return false }
        if name == ".env" || (name.hasPrefix(".env.") && name != ".env.example") {
            return true
        }
        let blockedSuffixes = [".pem", ".key", ".p8", ".der", ".p12", ".pfx", ".mobileprovision"]
        if blockedSuffixes.contains(where: { name.hasSuffix($0) }) {
            return true
        }
        return [".netrc", ".npmrc", ".pypirc", "credentials.json", "secrets.json", "secret.json", "token.json", "auth.json", "oauth.json", "id_rsa", "id_ed25519", ".git-credentials"].contains(name)
    }

    private static func resolve(_ relativePath: String, in workspace: URL) throws -> URL {
        guard !relativePath.hasPrefix("/"),
              !relativePath.split(separator: "/", omittingEmptySubsequences: false).contains("..") else {
            throw toolError("絶対パスと親フォルダーへの移動は許可されていません。")
        }
        let root = workspace.resolvingSymlinksInPath().standardizedFileURL
        let candidate = root.appendingPathComponent(relativePath).standardizedFileURL
            .resolvingSymlinksInPath()
        let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        guard candidate.path == root.path || candidate.path.hasPrefix(prefix) else {
            throw toolError("作業フォルダー外へのアクセスは許可されていません。")
        }
        return candidate
    }

    private static func toolError(_ message: String) -> NSError {
        NSError(domain: "FCCWorkspaceTools", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
