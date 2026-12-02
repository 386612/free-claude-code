import Foundation

struct FCCAgentConversationSnapshot {
    let messages: [FCCAgentMessage]
    let claudeHistory: [[String: Any]]
    let codexHistory: [[String: Any]]
    let archivedHistoryData: Data?
}

struct FCCAgentStoredMessage: Codable, Identifiable {
    let id: UUID
    let role: String
    let text: String
    let imageData: Data?
}

struct FCCAgentConversationRecord: Codable, Identifiable {
    let id: UUID
    var title: String
    var modelID: String?
    let createdAt: Date
    var updatedAt: Date
    var messages: [FCCAgentStoredMessage]
    var claudeHistoryData: Data
    var codexHistoryData: Data
    var inputTokens: Int?
    var outputTokens: Int?
    var contextLimitTokens: Int?
    var archivedHistoryData: Data?
}

enum FCCAgentConversationStore {
    private static func storageURL(for agent: FCCAgentKind) -> URL? {
        guard let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let directory = root.appendingPathComponent("FCCAgentConversations", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(agent == .claude ? "claude.json" : "codex.json")
    }

    private static func key(for agent: FCCAgentKind) -> String {
        "fcc.agent.conversations.v2.\(agent == .claude ? "claude" : "codex")"
    }

    private static func legacyKey(for agent: FCCAgentKind) -> String {
        "fcc.agent.conversation.v1.\(agent == .claude ? "claude" : "codex")"
    }

    static func loadAll(for agent: FCCAgentKind) -> [FCCAgentConversationRecord] {
        if let url = storageURL(for: agent),
           let data = try? Data(contentsOf: url),
           let records = try? JSONDecoder().decode([FCCAgentConversationRecord].self, from: data) {
            return records.sorted { $0.updatedAt > $1.updatedAt }
        }
        if let data = UserDefaults.standard.data(forKey: key(for: agent)),
           let records = try? JSONDecoder().decode([FCCAgentConversationRecord].self, from: data) {
            saveAll(records, for: agent)
            UserDefaults.standard.removeObject(forKey: key(for: agent))
            return records.sorted { $0.updatedAt > $1.updatedAt }
        }
        return []
    }

    static func saveAll(_ records: [FCCAgentConversationRecord], for agent: FCCAgentKind) {
        guard let url = storageURL(for: agent),
              let data = try? JSONEncoder().encode(records) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func makeRecord(
        id: UUID,
        title: String,
        modelID: String,
        messages: [FCCAgentMessage],
        claudeHistory: [[String: Any]],
        codexHistory: [[String: Any]],
        inputTokens: Int? = nil,
        outputTokens: Int? = nil,
        contextLimitTokens: Int? = nil,
        archivedHistoryData: Data? = nil,
        existing: FCCAgentConversationRecord?
    ) -> FCCAgentConversationRecord {
        let claudeData = (try? JSONSerialization.data(withJSONObject: claudeHistory, options: [.fragmentsAllowed])) ?? Data("[]".utf8)
        let codexData = (try? JSONSerialization.data(withJSONObject: codexHistory, options: [.fragmentsAllowed])) ?? Data("[]".utf8)
        return FCCAgentConversationRecord(
            id: id,
            title: title,
            modelID: modelID,
            createdAt: existing?.createdAt ?? Date(),
            updatedAt: Date(),
            messages: messages.map { FCCAgentStoredMessage(id: $0.id, role: $0.role, text: $0.text, imageData: $0.imageData) },
            claudeHistoryData: claudeData,
            codexHistoryData: codexData,
            inputTokens: inputTokens ?? existing?.inputTokens,
            outputTokens: outputTokens ?? existing?.outputTokens,
            contextLimitTokens: contextLimitTokens ?? existing?.contextLimitTokens,
            archivedHistoryData: archivedHistoryData ?? existing?.archivedHistoryData
        )
    }

    static func encodedSize(of record: FCCAgentConversationRecord) -> Int? {
        try? JSONEncoder().encode(record).count
    }

    static func snapshot(from record: FCCAgentConversationRecord) -> FCCAgentConversationSnapshot {
        let claude = (try? JSONSerialization.jsonObject(with: record.claudeHistoryData)) as? [[String: Any]] ?? []
        let codex = (try? JSONSerialization.jsonObject(with: record.codexHistoryData)) as? [[String: Any]] ?? []
        let messages = record.messages.map {
            FCCAgentMessage(id: $0.id, role: $0.role, text: $0.text, imageData: $0.imageData)
        }
        return FCCAgentConversationSnapshot(messages: messages, claudeHistory: claude, codexHistory: codex, archivedHistoryData: record.archivedHistoryData)
    }

    // Read the previous single-conversation format for a one-time migration.
    static func load(for agent: FCCAgentKind) -> FCCAgentConversationSnapshot {
        guard let data = UserDefaults.standard.data(forKey: legacyKey(for: agent)),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return FCCAgentConversationSnapshot(messages: [], claudeHistory: [], codexHistory: [], archivedHistoryData: nil)
        }

        let storedMessages = root["messages"] as? [[String: Any]] ?? []
        let messages = storedMessages.compactMap { item -> FCCAgentMessage? in
            guard let role = item["role"] as? String,
                  let text = item["text"] as? String else { return nil }
            let id = UUID(uuidString: item["id"] as? String ?? "") ?? UUID()
            return FCCAgentMessage(id: id, role: role, text: text)
        }
        let claudeHistory = root["claudeHistory"] as? [[String: Any]] ?? []
        let codexHistory = root["codexHistory"] as? [[String: Any]] ?? []
        return FCCAgentConversationSnapshot(messages: messages, claudeHistory: claudeHistory, codexHistory: codexHistory, archivedHistoryData: nil)
    }
}
