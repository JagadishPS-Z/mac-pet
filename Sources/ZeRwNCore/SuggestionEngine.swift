import Foundation

public struct SuggestionContext: Sendable {
    public let sessions: [ActivitySession]
    public let now: Date
    public let continuousWorkSeconds: TimeInterval
    public let lastSuggestionDate: Date?
    public let isQuietHours: Bool
    public let isWorkHours: Bool
    public let isSuppressedByMeetingOrFullScreen: Bool
    public let feedbackStats: DailyFeedbackStats
    public let settings: AppSettings

    public init(
        sessions: [ActivitySession],
        now: Date = Date(),
        continuousWorkSeconds: TimeInterval,
        lastSuggestionDate: Date? = nil,
        isQuietHours: Bool = false,
        isWorkHours: Bool = true,
        isSuppressedByMeetingOrFullScreen: Bool = false,
        feedbackStats: DailyFeedbackStats = DailyFeedbackStats(),
        settings: AppSettings = AppSettings()
    ) {
        self.sessions = sessions
        self.now = now
        self.continuousWorkSeconds = continuousWorkSeconds
        self.lastSuggestionDate = lastSuggestionDate
        self.isQuietHours = isQuietHours
        self.isWorkHours = isWorkHours
        self.isSuppressedByMeetingOrFullScreen = isSuppressedByMeetingOrFullScreen
        self.feedbackStats = feedbackStats
        self.settings = settings
    }
}

public enum SuggestionEngine {
    /// Builds an anonymized summary covering the last `windowMinutes` (no raw window titles).
    public static func buildAnonymizedSummary(
        sessions: [ActivitySession],
        now: Date,
        windowMinutes: Int = 120,
        continuousWorkSeconds: TimeInterval,
        calendar: Calendar = .current
    ) -> AnonymizedActivitySummary {
        let windowStart = now.addingTimeInterval(-Double(windowMinutes) * 60)
        var categorySeconds: [String: TimeInterval] = [:]
        var appSeconds: [String: TimeInterval] = [:]
        var switches = 0
        var lastApp: String?

        let relevant = sessions
            .filter { $0.endTime > windowStart && $0.startTime < now }
            .sorted { $0.startTime < $1.startTime }

        for session in relevant {
            let clampedStart = max(session.startTime, windowStart)
            let clampedEnd = min(session.endTime, now)
            let duration = max(0, clampedEnd.timeIntervalSince(clampedStart))
            guard duration > 0 else { continue }

            categorySeconds[session.category.displayName, default: 0] += duration
            appSeconds[session.appName, default: 0] += duration

            if let previous = lastApp, previous != session.appName {
                switches += 1
            }
            lastApp = session.appName
        }

        let categoryMinutes = categorySeconds.mapValues { Int(($0 / 60).rounded()) }.filter { $0.value > 0 }
        let topApps = appSeconds
            .sorted { $0.value > $1.value }
            .prefix(6)
            .map { (name: $0.key, minutes: max(1, Int(($0.value / 60).rounded()))) }

        return AnonymizedActivitySummary(
            windowMinutes: windowMinutes,
            categoryMinutes: categoryMinutes,
            topApps: topApps,
            appSwitchCount: switches,
            continuousWorkMinutes: Int((continuousWorkSeconds / 60).rounded()),
            currentHour: calendar.component(.hour, from: now)
        )
    }

    public static func effectiveCooldownSeconds(settings: AppSettings, feedbackStats: DailyFeedbackStats) -> TimeInterval {
        let base = Double(max(10, settings.suggestionCooldownMinutes)) * 60
        return base * max(0.75, min(2.5, feedbackStats.cooldownMultiplier))
    }

    public static func evaluateRule(
        context: SuggestionContext,
        calendar: Calendar = .current
    ) -> (rule: SuggestionRuleKind, summary: AnonymizedActivitySummary)? {
        guard context.settings.suggestionsEnabled else { return nil }
        guard !context.isSuppressedByMeetingOrFullScreen else { return nil }

        // Check anti-nagging cooldown
        if let lastDate = context.lastSuggestionDate {
            let cooldown = effectiveCooldownSeconds(settings: context.settings, feedbackStats: context.feedbackStats)
            if context.now.timeIntervalSince(lastDate) < cooldown {
                return nil
            }
        }

        let hour = calendar.component(.hour, from: context.now)
        let summary60 = buildAnonymizedSummary(
            sessions: context.sessions,
            now: context.now,
            windowMinutes: 60,
            continuousWorkSeconds: context.continuousWorkSeconds,
            calendar: calendar
        )
        let summary120 = buildAnonymizedSummary(
            sessions: context.sessions,
            now: context.now,
            windowMinutes: 120,
            continuousWorkSeconds: context.continuousWorkSeconds,
            calendar: calendar
        )

        // Late-night fatigue check (even during quiet hours if actively working past 23:00 or before 04:00)
        if (hour >= 23 || hour < 4) && context.continuousWorkSeconds >= 35 * 60 {
            return (.lateNightFatigue, summary120)
        }

        guard !context.isQuietHours else { return nil }

        // 1. Long continuous work without a break
        let breakThreshold = TimeInterval(max(30, context.settings.breakReminderMinutes) * 60)
        if context.continuousWorkSeconds >= breakThreshold {
            return (.breakReminder, summary120)
        }

        // 2. Sustained distraction during work hours
        let distractionMinutes = summary60.categoryMinutes[ActivityCategory.entertainment.displayName] ?? 0
        if context.isWorkHours && distractionMinutes >= context.settings.distractionThresholdMinutes {
            return (.distractionDrift, summary60)
        }

        // 3. High context-switching rate in the past hour
        if summary60.appSwitchCount >= context.settings.contextSwitchThresholdPerHour {
            return (.contextSwitching, summary60)
        }

        // 4. Celebrate a strong deep-work streak
        let deepWorkMinutes = summary60.categoryMinutes[ActivityCategory.deepWork.displayName] ?? 0
        if deepWorkMinutes >= 48 && summary60.appSwitchCount <= 8 {
            return (.focusCelebration, summary60)
        }

        return nil
    }
}
