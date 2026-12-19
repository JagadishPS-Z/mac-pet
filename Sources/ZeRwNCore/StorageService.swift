import Foundation

public final class StorageService: @unchecked Sendable {
    public let baseDirectory: URL
    private let sessionsURL: URL
    private let suggestionsURL: URL
    private let feedbackURL: URL
    private let queue = DispatchQueue(label: "com.zerwn.storage", qos: .utility)

    private var cachedSessions: [ActivitySession] = []
    private var cachedSuggestions: [ProductivitySuggestion] = []
    private var cachedFeedback: DailyFeedbackStats = DailyFeedbackStats()

    public init(baseDirectory: URL? = nil) {
        if let baseDirectory {
            self.baseDirectory = baseDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.baseDirectory = appSupport.appendingPathComponent("ZeRwN", isDirectory: true)
        }
        self.sessionsURL = self.baseDirectory.appendingPathComponent("sessions.json")
        self.suggestionsURL = self.baseDirectory.appendingPathComponent("suggestions.json")
        self.feedbackURL = self.baseDirectory.appendingPathComponent("feedback.json")

        try? FileManager.default.createDirectory(at: self.baseDirectory, withIntermediateDirectories: true)
        loadAll()
    }

    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private func loadAll() {
        let decoder = makeDecoder()
        if let data = try? Data(contentsOf: sessionsURL),
           let decoded = try? decoder.decode([ActivitySession].self, from: data) {
            cachedSessions = decoded
        }
        if let data = try? Data(contentsOf: suggestionsURL),
           let decoded = try? decoder.decode([ProductivitySuggestion].self, from: data) {
            cachedSuggestions = decoded
        }
        if let data = try? Data(contentsOf: feedbackURL),
           let decoded = try? decoder.decode(DailyFeedbackStats.self, from: data) {
            cachedFeedback = decoded
        }
    }

    private func writeAtomic<T: Encodable>(_ value: T, to url: URL) {
        let encoder = makeEncoder()
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: [.atomic])
    }

    public func appendSession(_ session: ActivitySession) {
        guard session.duration >= 1 else { return }
        queue.sync {
            cachedSessions.append(session)
            writeAtomic(cachedSessions, to: sessionsURL)
        }
    }

    public func sessions(since startDate: Date) -> [ActivitySession] {
        queue.sync {
            cachedSessions.filter { $0.endTime >= startDate }
        }
    }

    public func allSessions() -> [ActivitySession] {
        queue.sync { cachedSessions }
    }

    public func appendSuggestion(_ suggestion: ProductivitySuggestion) {
        queue.sync {
            cachedSuggestions.append(suggestion)
            if cachedSuggestions.count > 250 {
                cachedSuggestions = Array(cachedSuggestions.suffix(250))
            }
            writeAtomic(cachedSuggestions, to: suggestionsURL)
        }
    }

    public func recentSuggestions(limit: Int = 20) -> [ProductivitySuggestion] {
        queue.sync {
            Array(cachedSuggestions.suffix(limit).reversed())
        }
    }

    public func latestSuggestion() -> ProductivitySuggestion? {
        queue.sync { cachedSuggestions.last }
    }

    public func recordFeedback(_ feedback: SuggestionFeedback, forSuggestionID id: UUID) {
        queue.sync {
            if let index = cachedSuggestions.firstIndex(where: { $0.id == id }) {
                cachedSuggestions[index].feedback = feedback
                writeAtomic(cachedSuggestions, to: suggestionsURL)
            }
            cachedFeedback.record(feedback)
            writeAtomic(cachedFeedback, to: feedbackURL)
        }
    }

    public func feedbackStats() -> DailyFeedbackStats {
        queue.sync { cachedFeedback }
    }

    public func pruneOldData(retentionDays: Int, now: Date = Date()) {
        guard retentionDays > 0 else { return }
        let cutoff = now.addingTimeInterval(-Double(retentionDays) * 86_400)
        queue.sync {
            let beforeSessions = cachedSessions.count
            cachedSessions.removeAll { $0.endTime < cutoff }
            if cachedSessions.count != beforeSessions {
                writeAtomic(cachedSessions, to: sessionsURL)
            }

            let beforeSuggestions = cachedSuggestions.count
            cachedSuggestions.removeAll { $0.createdAt < cutoff }
            if cachedSuggestions.count != beforeSuggestions {
                writeAtomic(cachedSuggestions, to: suggestionsURL)
            }
        }
    }

    public func exportJSON() throws -> Data {
        struct ExportPayload: Codable {
            let exportedAt: Date
            let sessions: [ActivitySession]
            let suggestions: [ProductivitySuggestion]
            let feedback: DailyFeedbackStats
        }
        return try queue.sync {
            let payload = ExportPayload(
                exportedAt: Date(),
                sessions: cachedSessions,
                suggestions: cachedSuggestions,
                feedback: cachedFeedback
            )
            return try makeEncoder().encode(payload)
        }
    }

    public func clearAllData() {
        queue.sync {
            cachedSessions.removeAll()
            cachedSuggestions.removeAll()
            cachedFeedback = DailyFeedbackStats()
            try? FileManager.default.removeItem(at: sessionsURL)
            try? FileManager.default.removeItem(at: suggestionsURL)
            try? FileManager.default.removeItem(at: feedbackURL)
        }
    }
}
