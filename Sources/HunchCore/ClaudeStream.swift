import Foundation

/// The line-by-line JSON that `claude -p --input-format stream-json` speaks.
public enum ClaudeStream {
    public static func question(_ text: String, jpegs: [Data]) throws -> Data {
        var content: [[String: Any]] = []
        for jpeg in jpegs {
            content.append(["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString()]])
        }
        content.append(["type": "text", "text": text])
        let message: [String: Any] = ["type": "user", "message": ["role": "user", "content": content]]
        return try JSONSerialization.data(withJSONObject: message) + Data("\n".utf8)
    }

    private struct Line: Decodable {
        let type: String
        let result: String?
        let is_error: Bool?
    }

    /// The final answer, or the problem Claude reported, if this line holds one.
    public static func result(in line: String) -> (text: String, failed: Bool)? {
        guard line.contains("\"result\""), let line = try? JSONDecoder().decode(Line.self, from: Data(line.utf8)),
              line.type == "result" else { return nil }
        return (line.result ?? "", line.is_error ?? false)
    }
}
