import Foundation

public protocol ProductivityAdvisor: Sendable {
    var name: String { get }
    func generateSuggestion(
        rule: SuggestionRuleKind,
        summary: AnonymizedActivitySummary,
        petName: String,
        tone: AdvisorTone
    ) async -> ProductivitySuggestion
}

public struct LocalHeuristicAdvisor: ProductivityAdvisor {
    public let name = "Local"

    public init() {}

    public func generateSuggestion(
        rule: SuggestionRuleKind,
        summary: AnonymizedActivitySummary,
        petName: String,
        tone: AdvisorTone
    ) async -> ProductivitySuggestion {
        let (title, message) = copy(for: rule, summary: summary, tone: tone)
        return ProductivitySuggestion(
            ruleKind: rule,
            title: title,
            message: message,
            source: name
        )
    }

    private func copy(
        for rule: SuggestionRuleKind,
        summary: AnonymizedActivitySummary,
        tone: AdvisorTone
    ) -> (String, String) {
        switch rule {
        case .breakReminder:
            let mins = max(summary.continuousWorkMinutes, 60)
            switch tone {
            case .concise:
                return ("Break Check", "\(mins)m straight. Stand up, hydrate, rest your eyes for 3 minutes.")
            case .playful:
                return ("Stretch Time!", "You've zoomed for \(mins)m! Even digital paws need a quick 3-minute stretch and water.")
            case .encouraging:
                return ("Great Momentum", "\(mins)m of steady work! Take a 3-minute breather and grab water to stay sharp.")
            }

        case .distractionDrift:
            let mins = summary.categoryMinutes[ActivityCategory.entertainment.displayName] ?? 30
            switch tone {
            case .concise:
                return ("Focus Drift", "\(mins)m on entertainment this hour. Return to one key task for 20m.")
            case .playful:
                return ("Shiny Tab Alert", "\(mins)m wandered off! Let's try a 20m focus sprint—I'll guard the door.")
            case .encouraging:
                return ("Gentle Nudge", "You've spent \(mins)m unwinding. Want to knock out one quick task for 20m?")
            }

        case .contextSwitching:
            let count = summary.appSwitchCount
            switch tone {
            case .concise:
                return ("High Switching", "\(count) app switches this hour. Mute chat and single-task for 25m.")
            case .playful:
                return ("Juggling Mode", "\(count) app hops this hour! Pick one app and stay cozy there for 25m.")
            case .encouraging:
                return ("Regain Flow", "Noticed \(count) app switches lately. Try batching messages and focusing on one tab.")
            }

        case .focusCelebration:
            let deep = summary.categoryMinutes[ActivityCategory.deepWork.displayName] ?? 45
            switch tone {
            case .concise:
                return ("Focus Streak", "\(deep)m deep work with low switching. Keep going or take 5m.")
            case .playful:
                return ("Laser Mode!", "\(deep)m of pure deep work—zero chaos! Proud pet moment. Want a mini reward break?")
            case .encouraging:
                return ("Awesome Flow", "\(deep)m of focused work! That's a great streak—celebrate with a short stretch.")
            }

        case .lateNightFatigue:
            switch tone {
            case .concise:
                return ("Late Night", "It's late. Save your progress, jot tomorrow's top task, and rest.")
            case .playful:
                return ("Sleepy Paws", "It's getting late, friend! Bookmark where you are and let's recharge tonight.")
            case .encouraging:
                return ("Wind Down", "You've pushed late tonight. Jotting tomorrow's next step helps your brain rest easy.")
            }

        case .aiInsight:
            return ("Quick Tip", "Pick one high-impact task and protect the next 25 minutes without switching apps.")
        }
    }
}

public struct GeminiAdvisor: ProductivityAdvisor {
    public let name = "Gemini"
    public let model: String
    public let apiKey: String?
    public let baseURL: String
    private let fallback = LocalHeuristicAdvisor()

    public init(
        model: String = "gemini-3.1-flash-lite",
        apiKey: String?,
        baseURL: String = "https://generativelanguage.googleapis.com/v1beta"
    ) {
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        self.model = trimmedModel.isEmpty ? "gemini-3.1-flash-lite" : trimmedModel
        self.apiKey = apiKey
        self.baseURL = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
    }

    public func generateSuggestion(
        rule: SuggestionRuleKind,
        summary: AnonymizedActivitySummary,
        petName: String,
        tone: AdvisorTone
    ) async -> ProductivitySuggestion {
        guard let apiKey, !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return await fallback.generateSuggestion(rule: rule, summary: summary, petName: petName, tone: tone)
        }

        let systemPrompt = """
        You are \(petName), a friendly macOS desktop pet companion.
        Tone: \(tone.displayName).
        Given ONLY anonymized activity counts, reply with ONE actionable, encouraging productivity tip.
        Strict limit: maximum 18 words, plain text, no quotes, no hashtags.
        """
        let userPrompt = "Signal: \(rule.rawValue). \(summary.promptDescription())"

        do {
            let text = try await callGemini(apiKey: apiKey, system: systemPrompt, user: userPrompt)
            let cleaned = LLMAdvisor.clampWords(text, maxWords: 18)
            guard !cleaned.isEmpty else {
                return await fallback.generateSuggestion(rule: rule, summary: summary, petName: petName, tone: tone)
            }
            return ProductivitySuggestion(
                ruleKind: rule,
                title: Self.titleForRule(rule),
                message: cleaned,
                source: "Gemini"
            )
        } catch {
            return await fallback.generateSuggestion(rule: rule, summary: summary, petName: petName, tone: tone)
        }
    }

    public static func buildRequest(
        baseURL: String = "https://generativelanguage.googleapis.com/v1beta",
        model: String,
        apiKey: String,
        system: String,
        user: String
    ) throws -> URLRequest {
        let cleanBase = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: "\(cleanBase)/models/\(cleanModel):generateContent") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "x-goog-api-key")

        let body: [String: Any] = [
            "system_instruction": [
                "parts": [["text": system]]
            ],
            "contents": [
                [
                    "role": "user",
                    "parts": [["text": user]]
                ]
            ],
            "generationConfig": [
                "temperature": 0.6,
                "maxOutputTokens": 80
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    public static func parseResponseText(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            return nil
        }
        // Prefer non-thought text part if present
        if let textPart = parts.last(where: { ($0["thought"] as? Bool) != true && ($0["text"] as? String) != nil }),
           let text = textPart["text"] as? String {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return (parts.first?["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func callGemini(apiKey: String, system: String, user: String) async throws -> String {
        let request = try Self.buildRequest(
            baseURL: baseURL,
            model: model,
            apiKey: apiKey,
            system: system,
            user: user
        )
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return Self.parseResponseText(from: data) ?? ""
    }

    private static func titleForRule(_ rule: SuggestionRuleKind) -> String {
        switch rule {
        case .breakReminder: return "Break Check"
        case .distractionDrift: return "Gentle Nudge"
        case .contextSwitching: return "Focus Tip"
        case .focusCelebration: return "Focus Streak"
        case .lateNightFatigue: return "Wind Down"
        case .aiInsight: return "ZeRwN Insight"
        }
    }
}

public struct LLMAdvisor: ProductivityAdvisor {
    public let name: String
    public let baseURL: String
    public let model: String
    public let apiKey: String?
    public let isOllama: Bool
    private let fallback = LocalHeuristicAdvisor()

    public init(
        baseURL: String,
        model: String,
        apiKey: String?,
        isOllama: Bool
    ) {
        self.baseURL = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        self.model = model
        self.apiKey = apiKey
        self.isOllama = isOllama
        self.name = isOllama ? "Ollama" : "LLM"
    }

    public func generateSuggestion(
        rule: SuggestionRuleKind,
        summary: AnonymizedActivitySummary,
        petName: String,
        tone: AdvisorTone
    ) async -> ProductivitySuggestion {
        let systemPrompt = """
        You are \(petName), a friendly macOS desktop pet companion.
        Tone: \(tone.displayName).
        Given ONLY anonymized activity counts, reply with ONE actionable, encouraging productivity tip.
        Strict limit: maximum 18 words, plain text, no quotes, no hashtags.
        """
        let userPrompt = "Signal: \(rule.rawValue). \(summary.promptDescription())"

        do {
            let text = isOllama
                ? try await callOllama(system: systemPrompt, user: userPrompt)
                : try await callOpenAICompatible(system: systemPrompt, user: userPrompt)

            let cleaned = Self.clampWords(text, maxWords: 18)
            guard !cleaned.isEmpty else {
                return await fallback.generateSuggestion(rule: rule, summary: summary, petName: petName, tone: tone)
            }

            let title = titleForRule(rule)
            return ProductivitySuggestion(
                ruleKind: rule,
                title: title,
                message: cleaned,
                source: name
            )
        } catch {
            return await fallback.generateSuggestion(rule: rule, summary: summary, petName: petName, tone: tone)
        }
    }

    private func callOpenAICompatible(system: String, user: String) async throws -> String {
        guard let apiKey, !apiKey.isEmpty,
              let url = URL(string: "\(baseURL)/chat/completions") else {
            throw URLError(.userAuthenticationRequired)
        }

        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let body: [String: Any] = [
            "model": model,
            "temperature": 0.6,
            "max_tokens": 60,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let choices = json?["choices"] as? [[String: Any]]
        let message = choices?.first?["message"] as? [String: Any]
        return (message?["content"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func callOllama(system: String, user: String) async throws -> String {
        guard let url = URL(string: "\(baseURL)/api/chat") else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "model": model,
            "stream": false,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let message = json?["message"] as? [String: Any]
        return (message?["content"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func clampWords(_ input: String, maxWords: Int) -> String {
        let stripped = input
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " \"'`"))
        let words = stripped.split(whereSeparator: { $0.isWhitespace })
        guard !words.isEmpty else { return "" }
        if words.count <= maxWords {
            return words.joined(separator: " ")
        }
        return words.prefix(maxWords).joined(separator: " ") + "…"
    }

    private func titleForRule(_ rule: SuggestionRuleKind) -> String {
        switch rule {
        case .breakReminder: return "Break Check"
        case .distractionDrift: return "Gentle Nudge"
        case .contextSwitching: return "Focus Tip"
        case .focusCelebration: return "Focus Streak"
        case .lateNightFatigue: return "Wind Down"
        case .aiInsight: return "ZeRwN Insight"
        }
    }
}
