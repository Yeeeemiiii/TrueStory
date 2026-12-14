import Foundation

struct CorrectionResult: Equatable {
    /// "de", "en" or "mixed".
    var language: String
    var correctedText: String
}

enum CorrectionError: LocalizedError {
    case notConfigured
    case unreachable(String)
    case badResponse(String)

    var isUnreachable: Bool {
        if case .unreachable = self { return true }
        return false
    }

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "The AI server address is missing. Add it in Settings."
        case .unreachable(let detail):
            return "Your Mac mini isn't reachable right now (\(detail)). TrueStory will try again on its own."
        case .badResponse(let detail):
            return "The AI gave an answer TrueStory couldn't use: \(detail)"
        }
    }
}

/// Anything that can proofread text. Today that's Ollama on the Mac mini; a cloud
/// provider can be added later by writing another type that follows this protocol.
protocol CorrectionService {
    func correct(_ text: String) async throws -> CorrectionResult
    /// Checks the server and returns a short status line for the Settings screen.
    func testConnection() async throws -> String
}

enum CorrectionServiceFactory {
    /// Builds the service from what's saved in Settings.
    static func current() throws -> CorrectionService {
        let defaults = UserDefaults.standard
        let address = defaults.string(forKey: SettingsKeys.serverURL) ?? SettingsKeys.defaultServerURL
        let model = defaults.string(forKey: SettingsKeys.model) ?? SettingsKeys.defaultModel
        let key = defaults.string(forKey: SettingsKeys.apiKey)
        guard let url = OpenAICompatibleCorrectionService.normalizedBaseURL(address) else {
            throw CorrectionError.notConfigured
        }
        return OpenAICompatibleCorrectionService(
            baseURL: url,
            model: model.trimmingCharacters(in: .whitespaces).isEmpty ? SettingsKeys.defaultModel : model,
            apiKey: (key?.isEmpty ?? true) ? nil : key
        )
    }
}

/// Talks to any server with an OpenAI style chat API. Ollama has one built in at
/// http://<mac>:11434/v1, and so do most cloud providers.
struct OpenAICompatibleCorrectionService: CorrectionService {
    var baseURL: URL
    var model: String
    var apiKey: String?

    static let systemPrompt = """
    You proofread handwritten notes written in German, English, or both. The text comes from \
    handwriting recognition. Detect the language: "de", "en" or "mixed". Fix only clear spelling, \
    grammar, capitalization and punctuation mistakes, including German umlauts and ß. Keep the \
    author's own words, style and line breaks. Never translate, rephrase, summarize or add text. \
    If nothing needs fixing, return the text unchanged. If the text is Yoruba, return it \
    completely unchanged with language "yo". \
    Answer with JSON only, exactly like: {"language": "de", "corrected": "the corrected text"}
    """

    /// Accepts "mac-mini:11434", "http://100.1.2.3:11434/", "https://api.example.com/v1" etc.
    static func normalizedBaseURL(_ raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "http://" + text }
        while text.hasSuffix("/") { text.removeLast() }
        if text.hasSuffix("/v1") { text.removeLast(3) }
        return URL(string: text)
    }

    func correct(_ text: String) async throws -> CorrectionResult {
        let body: [String: Any] = [
            "model": model,
            "temperature": 0,
            "stream": false,
            "response_format": ["type": "json_object"],
            "messages": [
                ["role": "system", "content": Self.systemPrompt],
                ["role": "user", "content": text],
            ],
        ]
        var request = makeRequest(path: "v1/chat/completions", timeout: 180)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data = try await send(request)
        guard
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choices = json["choices"] as? [[String: Any]],
            let message = choices.first?["message"] as? [String: Any],
            let content = message["content"] as? String
        else {
            throw CorrectionError.badResponse(String(data: data, encoding: .utf8)?.prefix(200).description ?? "empty")
        }
        return try Self.parse(content, original: text)
    }

    func testConnection() async throws -> String {
        let data = try await send(makeRequest(path: "v1/models", timeout: 10))
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let names = (json?["data"] as? [[String: Any]])?.compactMap { $0["id"] as? String } ?? []
        if names.isEmpty { return "Connected." }
        let hasModel = names.contains { $0 == model || $0.hasPrefix(model + ":") }
        if hasModel {
            return "Connected. Model \"\(model)\" is ready."
        }
        return "Connected, but \"\(model)\" isn't installed. On the Mac run: ollama pull \(model). Available: \(names.joined(separator: ", "))"
    }

    /// Pulls the JSON out of the model's answer, even if it added extra words around it.
    static func parse(_ content: String, original: String) throws -> CorrectionResult {
        guard let start = content.firstIndex(of: "{"), let end = content.lastIndex(of: "}"), start < end else {
            throw CorrectionError.badResponse(String(content.prefix(200)))
        }
        let jsonText = String(content[start...end])
        guard
            let data = jsonText.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let corrected = object["corrected"] as? String
        else {
            throw CorrectionError.badResponse(String(content.prefix(200)))
        }
        let language = (object["language"] as? String)
            ?? HandwritingRecognizer.detectLanguage(original)
            ?? "unknown"
        return CorrectionResult(language: language, correctedText: corrected)
    }

    private func makeRequest(path: String, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: baseURL.appendingPathComponent(path), timeoutInterval: timeout)
        if let apiKey {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                let detail = String(data: data, encoding: .utf8)?.prefix(200) ?? ""
                throw CorrectionError.badResponse("HTTP \(http.statusCode) \(detail)")
            }
            return data
        } catch let error as URLError {
            switch error.code {
            case .cannotConnectToHost, .cannotFindHost, .timedOut, .notConnectedToInternet,
                 .networkConnectionLost, .dnsLookupFailed, .secureConnectionFailed:
                throw CorrectionError.unreachable(error.localizedDescription)
            default:
                throw error
            }
        }
    }
}
