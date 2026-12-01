import SwiftUI
import Foundation

enum FCCAgentKind: Equatable {
    case claude
    case codex

    var title: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "Codex"
        }
    }

    var modelView: String {
        switch self {
        case .claude: return "messages"
        case .codex: return "responses"
        }
    }

    var endpoint: String {
        switch self {
        case .claude: return "v1/messages"
        case .codex: return "v1/responses"
        }
    }
}

private struct FCCAgentModel: Identifiable {
    let id: String
    let name: String
}

private struct FCCAgentMessage: Identifiable {
    let id = UUID()
    let role: String
    let text: String
}

struct AgentChatView: View {
    let agent: FCCAgentKind
    let serverURL: URL

    @State private var models: [FCCAgentModel] = []
    @State private var selectedModel = ""
    @State private var messages: [FCCAgentMessage] = []
    @State private var draft = ""
    @State private var proxyToken = ""
    @State private var isLoadingModels = false
    @State private var isSending = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(agent.title)
                        .font(.headline)
                    Spacer()
                    Button {
                        Task { await loadModels() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(isLoadingModels || isSending)
                }

                if models.isEmpty {
                    HStack {
                        Text(isLoadingModels ? "モデルを読み込み中…" : "利用可能なモデルがありません")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if !isLoadingModels {
                            Button("再読み込み") {
                                Task { await loadModels() }
                            }
                            .font(.caption)
                        }
                    }
                } else {
                    Picker("モデル", selection: $selectedModel) {
                        ForEach(models) { model in
                            Text(model.name).tag(model.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }

                SecureField("FCCプロキシトークン（認証有効時のみ）", text: $proxyToken)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            .padding(.horizontal)
            .padding(.vertical, 10)

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if messages.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "bubble.left.and.bubble.right")
                                    .font(.largeTitle)
                                    .foregroundStyle(.secondary)
                                Text("\(agent.title)にメッセージを送信")
                                    .font(.headline)
                                Text("FCCで設定済みのプロバイダーモデルを使用します。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 48)
                        }

                        ForEach(messages) { message in
                            HStack {
                                if message.role == "assistant" {
                                    messageBubble(message, isAssistant: true)
                                    Spacer(minLength: 36)
                                } else {
                                    Spacer(minLength: 36)
                                    messageBubble(message, isAssistant: false)
                                }
                            }
                            .id(message.id)
                        }

                        if isSending {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("応答を生成中…")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 6)
                        }
                    }
                    .padding()
                }
                .onChange(of: messages.count) { _ in
                    guard let last = messages.last else { return }
                    withAnimation {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.vertical, 6)
            }

            Divider()

            HStack(alignment: .bottom, spacing: 8) {
                TextField("メッセージを入力", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .textFieldStyle(.roundedBorder)
                    .disabled(isSending || selectedModel.isEmpty)

                Button {
                    Task { await sendMessage() }
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 30))
                }
                .disabled(isSending || selectedModel.isEmpty || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("送信")
            }
            .padding()
        }
        .navigationTitle(agent.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await loadModels()
        }
    }

    private func messageBubble(_ message: FCCAgentMessage, isAssistant: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(isAssistant ? agent.title : "あなた")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(message.text)
                .font(.body)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(isAssistant ? Color(uiColor: .secondarySystemBackground) : Color.accentColor.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .frame(maxWidth: 560, alignment: isAssistant ? .leading : .trailing)
    }

    private func endpointURL(path: String, query: String? = nil) -> URL? {
        guard var components = URLComponents(url: serverURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let rootPath = components.path.hasSuffix("/") ? components.path : components.path + "/"
        components.path = rootPath + path
        if let query {
            components.queryItems = [URLQueryItem(name: "view", value: query)]
        }
        return components.url
    }

    private func makeRequest(url: URL, method: String = "GET") -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !proxyToken.isEmpty {
            if agent == .claude {
                request.setValue(proxyToken, forHTTPHeaderField: "x-api-key")
            } else {
                request.setValue("Bearer \(proxyToken)", forHTTPHeaderField: "Authorization")
            }
        }
        return request
    }

    @MainActor
    private func loadModels() async {
        guard !isLoadingModels else { return }
        guard let url = endpointURL(path: "v1/models", query: agent.modelView) else {
            errorMessage = "モデル一覧のURLを作成できません。"
            return
        }
        isLoadingModels = true
        errorMessage = nil
        defer { isLoadingModels = false }

        do {
            let (data, response) = try await URLSession.shared.data(for: makeRequest(url: url))
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw apiError(from: data)
            }
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let entries = object?["data"] as? [[String: Any]] ?? []
            let loaded = entries.compactMap { item -> FCCAgentModel? in
                guard let id = item["id"] as? String else { return nil }
                let name = item["display_name"] as? String ?? id
                return FCCAgentModel(id: id, name: name)
            }
            models = loaded
            if !loaded.contains(where: { $0.id == selectedModel }) {
                selectedModel = (object?["default_model_id"] as? String)
                    .flatMap { id in loaded.first(where: { $0.id == id })?.id }
                    ?? loaded.first?.id
                    ?? ""
            }
            if loaded.isEmpty {
                errorMessage = "Webタブでプロバイダーとモデルを設定してください。"
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func sendMessage() async {
        let prompt = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !selectedModel.isEmpty, !isSending else { return }
        draft = ""
        messages.append(FCCAgentMessage(role: "user", text: prompt))
        errorMessage = nil
        isSending = true
        defer { isSending = false }

        do {
            guard let url = endpointURL(path: agent.endpoint) else {
                throw NSError(domain: "FCCAgent", code: 1, userInfo: [NSLocalizedDescriptionKey: "API URLを作成できません。"])
            }
            var request = makeRequest(url: url, method: "POST")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let body: [String: Any]
            if agent == .claude {
                let history = messages.map { ["role": $0.role, "content": $0.text] }
                body = [
                    "model": selectedModel,
                    "max_tokens": 4096,
                    "stream": false,
                    "messages": history
                ]
                request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            } else {
                let history = messages.map { message in
                    "\(message.role.uppercased()):\n\(message.text)"
                }.joined(separator: "\n\n")
                body = [
                    "model": selectedModel,
                    "stream": false,
                    "instructions": "You are a helpful coding assistant. Answer in Japanese unless asked otherwise.",
                    "input": history
                ]
            }
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw apiError(from: data)
            }
            let answer = try extractText(from: data)
            guard !answer.isEmpty else {
                throw NSError(domain: "FCCAgent", code: 2, userInfo: [NSLocalizedDescriptionKey: "モデルからテキスト応答が返りませんでした。"])
            }
            messages.append(FCCAgentMessage(role: "assistant", text: answer))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func extractText(from data: Data) throws -> String {
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        if let content = object["content"] as? [[String: Any]] {
            let text = content.compactMap { item -> String? in
                guard item["type"] as? String == "text" else { return nil }
                return item["text"] as? String
            }.joined(separator: "\n")
            if !text.isEmpty { return text }
        }
        if let outputText = object["output_text"] as? String, !outputText.isEmpty {
            return outputText
        }
        if let output = object["output"] as? [[String: Any]] {
            let chunks = output.flatMap { item -> [String] in
                if let text = item["text"] as? String { return [text] }
                let content = item["content"] as? [[String: Any]] ?? []
                return content.compactMap { $0["text"] as? String }
            }
            return chunks.joined(separator: "\n")
        }
        throw apiError(from: data)
    }

    private func apiError(from data: Data) -> NSError {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let nested = object?["error"] as? [String: Any]
        let detail = nested?["message"] as? String
            ?? object?["detail"] as? String
            ?? object?["message"] as? String
            ?? "FCC APIリクエストに失敗しました。"
        return NSError(domain: "FCCAgent", code: 3, userInfo: [NSLocalizedDescriptionKey: detail])
    }
}
