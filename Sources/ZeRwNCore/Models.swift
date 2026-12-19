import Foundation

// MARK: - Pet Appearance & State

public enum PetState: String, Codable, CaseIterable, Sendable {
    case idle
    case sleeping
    case walking
    case thinking
    case celebrating
    case alerting
    case doNotDisturb

    public var displayName: String {
        switch self {
        case .idle: return "Idle"
        case .sleeping: return "Sleeping"
        case .walking: return "Wandering"
        case .thinking: return "Observing"
        case .celebrating: return "Celebrating"
        case .alerting: return "Reminding"
        case .doNotDisturb: return "Do Not Disturb"
        }
    }
}

public enum PetStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case cyberCat = "cyber_cat"
    case neonBot = "neon_bot"
    case spiritFox = "spirit_fox"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .cyberCat: return "Cyber Cat"
        case .neonBot: return "Holo Bot"
        case .spiritFox: return "Spirit Fox"
        }
    }

    public var subtitle: String {
        switch self {
        case .cyberCat: return "Sleek midnight cat with glowing cyan eyes"
        case .neonBot: return "Compact hovering companion with expressive visor"
        case .spiritFox: return "Playful digital fox with animated ears & tail"
        }
    }
}

public enum PetMovementFrequency: String, Codable, CaseIterable, Identifiable, Sendable {
    case calm
    case balanced
    case lively

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .calm: return "Calm"
        case .balanced: return "Balanced"
        case .lively: return "Lively"
        }
    }

    public var wanderIntervalSeconds: TimeInterval {
        switch self {
        case .calm: return 110
        case .balanced: return 55
        case .lively: return 28
        }
    }
}

// MARK: - Activity Monitoring

public enum ActivityCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case deepWork
    case communication
    case browsing
    case entertainment
    case neutral

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .deepWork: return "Deep Work"
        case .communication: return "Communication"
        case .browsing: return "Browsing"
        case .entertainment: return "Entertainment"
        case .neutral: return "Neutral"
        }
    }

    public var hexColor: String {
        switch self {
        case .deepWork: return "#22D3EE"
        case .communication: return "#A78BFA"
        case .browsing: return "#60A5FA"
        case .entertainment: return "#FB7185"
        case .neutral: return "#94A3B8"
        }
    }
}

public struct ActivitySession: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let bundleID: String
    public let appName: String
    public let category: ActivityCategory
    public let startTime: Date
    public var endTime: Date
    /// Optional window title hint used only locally for categorization if Accessibility is enabled.
    public let windowTitleTag: String?

    public init(
        id: UUID = UUID(),
        bundleID: String,
        appName: String,
        category: ActivityCategory,
        startTime: Date,
        endTime: Date,
        windowTitleTag: String? = nil
    ) {
        self.id = id
        self.bundleID = bundleID
        self.appName = appName
        self.category = category
        self.startTime = startTime
        self.endTime = max(startTime, endTime)
        self.windowTitleTag = windowTitleTag
    }

    public var duration: TimeInterval {
        max(0, endTime.timeIntervalSince(startTime))
    }
}

public struct ClassificationRule: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    /// Substring or exact match for bundle ID, app name, or domain keyword (case-insensitive).
    public var pattern: String
    public var category: ActivityCategory

    public init(id: UUID = UUID(), pattern: String, category: ActivityCategory) {
        self.id = id
        self.pattern = pattern
        self.category = category
    }
}

// MARK: - EventKit Items & Alerts

public struct MeetingInfo: Codable, Equatable, Sendable {
    public let providerName: String
    public let url: URL

    public init(providerName: String, url: URL) {
        self.providerName = providerName
        self.url = url
    }
}

public enum CalendarSource: String, Codable, Equatable, Sendable {
    case apple
    case google

    public var displayName: String {
        switch self {
        case .apple: return "Apple"
        case .google: return "Google"
        }
    }
}

public struct CalendarEventItem: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let startDate: Date
    public let endDate: Date
    public let isAllDay: Bool
    public let calendarID: String
    public let calendarTitle: String
    public let calendarColorHex: String?
    public let location: String?
    public let notes: String?
    public let eventURL: URL?
    public let meetingInfo: MeetingInfo?
    public let source: CalendarSource

    public init(
        id: String,
        title: String,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool,
        calendarID: String,
        calendarTitle: String,
        calendarColorHex: String? = nil,
        location: String? = nil,
        notes: String? = nil,
        eventURL: URL? = nil,
        meetingInfo: MeetingInfo? = nil,
        source: CalendarSource = .apple
    ) {
        self.id = id
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        self.calendarID = calendarID
        self.calendarTitle = calendarTitle
        self.calendarColorHex = calendarColorHex
        self.location = location
        self.notes = notes
        self.eventURL = eventURL
        self.meetingInfo = meetingInfo
        self.source = source
    }
}

public struct ReminderItem: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let dueDate: Date?
    public let isCompleted: Bool
    /// 0 = none, 1-4 = high, 5 = medium, 6-9 = low (Apple EventKit convention)
    public let priority: Int
    public let listID: String
    public let listTitle: String
    public let listColorHex: String?
    public let notes: String?

    public init(
        id: String,
        title: String,
        dueDate: Date?,
        isCompleted: Bool,
        priority: Int,
        listID: String,
        listTitle: String,
        listColorHex: String? = nil,
        notes: String? = nil
    ) {
        self.id = id
        self.title = title
        self.dueDate = dueDate
        self.isCompleted = isCompleted
        self.priority = priority
        self.listID = listID
        self.listTitle = listTitle
        self.listColorHex = listColorHex
        self.notes = notes
    }

    public var isHighPriority: Bool {
        priority >= 1 && priority <= 4
    }

    public var priorityLabel: String? {
        switch priority {
        case 1...4: return "High"
        case 5: return "Medium"
        case 6...9: return "Low"
        default: return nil
        }
    }
}

public enum AlertUrgency: Int, Codable, Comparable, Sendable {
    case suggestion = 1
    case upcoming = 2
    case reminderDue = 3
    case imminent = 4
    case overdue = 5

    public static func < (lhs: AlertUrgency, rhs: AlertUrgency) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public enum OverlayAlertKind: Codable, Equatable, Sendable {
    case calendarEvent(CalendarEventItem, leadMinutes: Int)
    case reminder(ReminderItem)
    case suggestion(ProductivitySuggestion)
    case statusMessage(String)
}

public struct OverlayAlert: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let kind: OverlayAlertKind
    public let urgency: AlertUrgency
    public let createdAt: Date
    public var autoDismissSeconds: TimeInterval?

    public init(
        id: String,
        kind: OverlayAlertKind,
        urgency: AlertUrgency,
        createdAt: Date = Date(),
        autoDismissSeconds: TimeInterval? = nil
    ) {
        self.id = id
        self.kind = kind
        self.urgency = urgency
        self.createdAt = createdAt
        self.autoDismissSeconds = autoDismissSeconds
    }

    public var title: String {
        switch kind {
        case .calendarEvent(let event, _): return event.title
        case .reminder(let reminder): return reminder.title
        case .suggestion(let suggestion): return suggestion.title
        case .statusMessage: return "ZeRwN"
        }
    }
}

// MARK: - Productivity Suggestions & AI Advisor

public enum SuggestionRuleKind: String, Codable, Sendable {
    case contextSwitching
    case distractionDrift
    case breakReminder
    case focusCelebration
    case lateNightFatigue
    case aiInsight
}

public enum SuggestionFeedback: String, Codable, Sendable {
    case helpful
    case notHelpful
}

public struct ProductivitySuggestion: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let ruleKind: SuggestionRuleKind
    public let title: String
    public let message: String
    public let createdAt: Date
    public let source: String
    public var feedback: SuggestionFeedback?

    public init(
        id: UUID = UUID(),
        ruleKind: SuggestionRuleKind,
        title: String,
        message: String,
        createdAt: Date = Date(),
        source: String = "Local",
        feedback: SuggestionFeedback? = nil
    ) {
        self.id = id
        self.ruleKind = ruleKind
        self.title = title
        self.message = message
        self.createdAt = createdAt
        self.source = source
        self.feedback = feedback
    }
}

public struct AnonymizedActivitySummary: Codable, Equatable, Sendable {
    public let windowMinutes: Int
    public let categoryMinutes: [String: Int]
    public let topApps: [(name: String, minutes: Int)]
    public let appSwitchCount: Int
    public let continuousWorkMinutes: Int
    public let currentHour: Int

    public init(
        windowMinutes: Int,
        categoryMinutes: [String: Int],
        topApps: [(name: String, minutes: Int)],
        appSwitchCount: Int,
        continuousWorkMinutes: Int,
        currentHour: Int
    ) {
        self.windowMinutes = windowMinutes
        self.categoryMinutes = categoryMinutes
        self.topApps = topApps
        self.appSwitchCount = appSwitchCount
        self.continuousWorkMinutes = continuousWorkMinutes
        self.currentHour = currentHour
    }

    enum CodingKeys: String, CodingKey {
        case windowMinutes, categoryMinutes, topApps, appSwitchCount, continuousWorkMinutes, currentHour
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        windowMinutes = try c.decode(Int.self, forKey: .windowMinutes)
        categoryMinutes = try c.decode([String: Int].self, forKey: .categoryMinutes)
        let pairs = try c.decode([[String]].self, forKey: .topApps)
        topApps = pairs.compactMap { pair in
            guard pair.count == 2, let m = Int(pair[1]) else { return nil }
            return (pair[0], m)
        }
        appSwitchCount = try c.decode(Int.self, forKey: .appSwitchCount)
        continuousWorkMinutes = try c.decode(Int.self, forKey: .continuousWorkMinutes)
        currentHour = try c.decode(Int.self, forKey: .currentHour)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(windowMinutes, forKey: .windowMinutes)
        try c.encode(categoryMinutes, forKey: .categoryMinutes)
        try c.encode(topApps.map { [$0.name, String($0.minutes)] }, forKey: .topApps)
        try c.encode(appSwitchCount, forKey: .appSwitchCount)
        try c.encode(continuousWorkMinutes, forKey: .continuousWorkMinutes)
        try c.encode(currentHour, forKey: .currentHour)
    }

    public static func == (lhs: AnonymizedActivitySummary, rhs: AnonymizedActivitySummary) -> Bool {
        lhs.windowMinutes == rhs.windowMinutes &&
        lhs.categoryMinutes == rhs.categoryMinutes &&
        lhs.appSwitchCount == rhs.appSwitchCount &&
        lhs.continuousWorkMinutes == rhs.continuousWorkMinutes &&
        lhs.currentHour == rhs.currentHour &&
        lhs.topApps.count == rhs.topApps.count &&
        zip(lhs.topApps, rhs.topApps).allSatisfy { $0.0.name == $0.1.name && $0.0.minutes == $0.1.minutes }
    }

    public func promptDescription() -> String {
        let appList = topApps.prefix(5).map { "\($0.minutes)m \($0.name)" }.joined(separator: ", ")
        let catList = categoryMinutes
            .sorted { $0.value > $1.value }
            .map { "\($0.key): \($0.value)m" }
            .joined(separator: ", ")
        return "Past \(windowMinutes)m: \(appList.isEmpty ? "no active apps" : appList). Categories: \(catList). App switches: \(appSwitchCount). Continuous work: \(continuousWorkMinutes)m. Hour: \(currentHour):00."
    }
}

public enum AdvisorProviderType: String, Codable, CaseIterable, Identifiable, Sendable {
    case localOnly
    case gemini
    case openAICompatible
    case ollama

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .localOnly: return "Local Rules Only (Offline)"
        case .gemini: return "Google Gemini API (gemini-3.1-flash-lite)"
        case .openAICompatible: return "OpenAI-Compatible API"
        case .ollama: return "Local Ollama Model"
        }
    }
}

public enum GoogleCalendarSyncMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case disabled
    case icalURL
    case oauthAPI

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .disabled: return "Disabled"
        case .icalURL: return "Private iCal (.ics) URL"
        case .oauthAPI: return "Google Calendar API (OAuth)"
        }
    }
}

public enum AdvisorTone: String, Codable, CaseIterable, Identifiable, Sendable {
    case encouraging
    case concise
    case playful

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .encouraging: return "Encouraging"
        case .concise: return "Direct & Concise"
        case .playful: return "Playful Companion"
        }
    }
}

// MARK: - Digest

public struct DigestAppEntry: Codable, Identifiable, Equatable, Sendable {
    public var id: String { appName }
    public let appName: String
    public let category: ActivityCategory
    public let duration: TimeInterval

    public init(appName: String, category: ActivityCategory, duration: TimeInterval) {
        self.appName = appName
        self.category = category
        self.duration = duration
    }
}

public struct DigestSummary: Codable, Equatable, Sendable {
    public let periodLabel: String
    public let totalActiveSeconds: TimeInterval
    public let categorySeconds: [ActivityCategory: TimeInterval]
    public let topApps: [DigestAppEntry]
    public let contextSwitchCount: Int
    public let longestFocusBlockSeconds: TimeInterval
    public let focusScore: Int
    public let takeaways: [String]

    public init(
        periodLabel: String,
        totalActiveSeconds: TimeInterval,
        categorySeconds: [ActivityCategory: TimeInterval],
        topApps: [DigestAppEntry],
        contextSwitchCount: Int,
        longestFocusBlockSeconds: TimeInterval,
        focusScore: Int,
        takeaways: [String]
    ) {
        self.periodLabel = periodLabel
        self.totalActiveSeconds = totalActiveSeconds
        self.categorySeconds = categorySeconds
        self.topApps = topApps
        self.contextSwitchCount = contextSwitchCount
        self.longestFocusBlockSeconds = longestFocusBlockSeconds
        self.focusScore = focusScore
        self.takeaways = takeaways
    }
}

// MARK: - Settings

public struct AppSettings: Codable, Equatable, Sendable {
    public var hasCompletedOnboarding: Bool = false
    public var petName: String = "ZeRwN"
    public var petStyle: PetStyle = .cyberCat
    public var petScale: Double = 1.0
    public var movementFrequency: PetMovementFrequency = .balanced
    public var animationsEnabled: Bool = true
    public var wandersAlongEdges: Bool = true
    public var clickThroughEnabled: Bool = false
    public var launchAtLogin: Bool = false

    // Saved positions keyed by display ID string
    public var savedPetOrigins: [String: [Double]] = [:]

    // Tracking & Privacy
    public var trackingEnabled: Bool = true
    public var windowTitleTrackingEnabled: Bool = false
    public var retentionDays: Int = 30
    public var excludedPatterns: [String] = [
        "1password",
        "bitwarden",
        "keepass",
        "keychain",
        "incognito",
        "private browsing",
        "bank",
        "com.apple.keychainaccess",
        "com.agilebits.onepassword7",
        "com.1password.1password"
    ]
    public var customRules: [ClassificationRule] = []

    // Work & Quiet hours (minutes since midnight)
    public var workStartHour: Int = 9
    public var workEndHour: Int = 18
    public var quietHoursEnabled: Bool = true
    public var quietStartHour: Int = 22
    public var quietEndHour: Int = 8

    // Calendar & Reminders
    public var appleCalendarEnabled: Bool = true
    public var selectedCalendarIDs: [String] = [] // empty = all calendars
    public var selectedReminderListIDs: [String] = [] // empty = all lists
    public var eventLeadMinutesPrimary: Int = 10
    public var eventLeadMinutesSecondary: Int = 2
    public var overlayDurationSeconds: Double = 25
    public var centerOnAlert: Bool = true
    public var requireAcknowledgement: Bool = true
    public var pinHighPriorityRemindersBadge: Bool = true

    // Google Calendar
    public var googleCalendarSyncMode: GoogleCalendarSyncMode = .disabled
    public var googleOAuthClientID: String = ""
    public var googleSelectedCalendarIDs: [String] = [] // empty = primary / all selected

    // Suggestions & AI Advisor
    public var suggestionsEnabled: Bool = true
    public var suggestionCooldownMinutes: Int = 45
    public var distractionThresholdMinutes: Int = 45
    public var breakReminderMinutes: Int = 90
    public var contextSwitchThresholdPerHour: Int = 30
    public var advisorProvider: AdvisorProviderType = .gemini
    public var advisorTone: AdvisorTone = .encouraging
    public var geminiModel: String = "gemini-3.1-flash-lite"
    public var llmBaseURL: String = "https://api.openai.com/v1"
    public var llmModel: String = "gpt-4o-mini"
    public var ollamaBaseURL: String = "http://localhost:11434"
    public var ollamaModel: String = "llama3.2:3b"

    public init() {}
}

public struct DailyFeedbackStats: Codable, Equatable, Sendable {
    public var helpfulCount: Int = 0
    public var notHelpfulCount: Int = 0
    public var cooldownMultiplier: Double = 1.0

    public init(helpfulCount: Int = 0, notHelpfulCount: Int = 0, cooldownMultiplier: Double = 1.0) {
        self.helpfulCount = helpfulCount
        self.notHelpfulCount = notHelpfulCount
        self.cooldownMultiplier = cooldownMultiplier
    }

    public mutating func record(_ feedback: SuggestionFeedback) {
        switch feedback {
        case .helpful:
            helpfulCount += 1
            cooldownMultiplier = max(0.75, cooldownMultiplier - 0.1)
        case .notHelpful:
            notHelpfulCount += 1
            cooldownMultiplier = min(2.5, cooldownMultiplier + 0.25)
        }
    }
}
