import Foundation

struct FCCAgentConversationSnapshot {
    let messages: [FCCAgentMessage]
    let claudeHistory: [[String: Any]]
    let codexHistory: [[String: Any]]
}

enum FCCAgentConversationStore {
    private static func key(for agent: FCCAgentKind) -> String {
        "fcc.agent.conversation.v1.\\(agent == .claude ? "claude" : "codex")"
    }

    static func load(for agent: FCCAgentKind) -> FCCAgentConversationSnapshot {
        guard let data = UserDefaults.standard.data(forKey: key(for: agent)),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return FCCAgentConversationSnapshot(messages: [], claudeHistory: [], codexHistory: [])
        }

        let storedMessages = root["messages"] as? [[String: Any]] ?? []
        let messages = storedMessages.compactMap { item -> FCCAgentMessage? in
            guard let role = item["role"] as? String,
                  let text = item["text"] as? String else { return nil }
            return FCCAgentMessage(role: role, text: text)
        }
        let claudeHistory = root["claudeHistory"] as? [[String: Any]] ?? []
        let codexHistory = root["codexHistory"] as? [[String: Any]] ?? []
        return FCCAgentConversationSnapshot(
            messages: messages,
            claudeHistory: claudeHistory,
            codexHistory: codexHistory
        )
    }

    static func save(
        for agent: FCCAgentKind,
        messages: [FCCAgentMessage],
        claudeHistory: [[String: Any]],
        codexHistory: [[String: Any]]
    ) {
        let root: [String: Any] = [
            "messages": messages.map { ["id": $0.id.uuidString, "role": $0.role, "text": $0.text] },
            "claudeHistory": claudeHistory,
            "codexHistory": codexHistory
        ]
        guard JSONSerialization.isValidJSONObject(root),
              let data = try? JSONSerialization.data(withJSONObject: root) else {
            return
        }
        UserDefaults.standard.set(data, forKey: key(for: agent))
    }
}
