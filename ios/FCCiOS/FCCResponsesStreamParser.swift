import Foundation

enum FCCResponsesStreamParser {
    static func parse(_ body: String) throws -> [String: Any] {
        if let data = body.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let error = object["error"] as? [String: Any] {
                throw parserError(error["message"] as? String ?? "Codex APIリクエストに失敗しました。")
            }
            return object
        }

        let normalized = body
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var completedResponse: [String: Any]?
        var failureMessage: String?

        for chunk in normalized.components(separatedBy: "\n\n") {
            var eventType: String?
            var dataLines: [String] = []

            for line in chunk.components(separatedBy: "\n") {
                if line.hasPrefix("event:") {
                    eventType = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                } else if line.hasPrefix("data:") {
                    dataLines.append(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
                }
            }

            guard !dataLines.isEmpty else { continue }
            let payloadText = dataLines.joined(separator: "\n")
            guard payloadText != "[DONE]",
                  let payloadData = payloadText.data(using: .utf8),
                  let payload = (try? JSONSerialization.jsonObject(with: payloadData)) as? [String: Any]
            else { continue }

            switch eventType ?? (payload["type"] as? String ?? "") {
            case "response.completed":
                completedResponse = payload["response"] as? [String: Any] ?? payload
            case "response.failed", "error":
                let responseObject = payload["response"] as? [String: Any] ?? payload
                let nestedError = responseObject["error"] as? [String: Any]
                    ?? payload["error"] as? [String: Any]
                failureMessage = nestedError?["message"] as? String
                    ?? responseObject["message"] as? String
                    ?? "Codex応答の生成に失敗しました。"
            case "response.incomplete":
                let responseObject = payload["response"] as? [String: Any] ?? payload
                failureMessage = (responseObject["incomplete_details"] as? [String: Any])?["reason"] as? String
                    ?? "Codex応答が途中で終了しました。"
            default:
                break
            }
        }

        if let failureMessage {
            throw parserError(failureMessage)
        }
        guard let completedResponse else {
            throw parserError("Codexストリームにresponse.completedイベントがありません。")
        }
        return completedResponse
    }

    private static func parserError(_ message: String) -> NSError {
        NSError(domain: "FCCResponsesStreamParser", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
