import Foundation

public enum DailyDigestBuilder {
    public static func build(
        sessions: [ActivitySession],
        periodLabel: String,
        since startDate: Date,
        until endDate: Date = Date()
    ) -> DigestSummary {
        let filtered = sessions
            .filter { $0.endTime > startDate && $0.startTime < endDate }
            .sorted { $0.startTime < $1.startTime }

        var categorySeconds: [ActivityCategory: TimeInterval] = [:]
        var appTotals: [String: (category: ActivityCategory, seconds: TimeInterval)] = [:]
        var totalActive: TimeInterval = 0
        var switches = 0
        var previousApp: String?

        var currentFocusBlock: TimeInterval = 0
        var longestFocusBlock: TimeInterval = 0
        var lastFocusEnd: Date?

        for session in filtered {
            let clampedStart = max(session.startTime, startDate)
            let clampedEnd = min(session.endTime, endDate)
            let duration = max(0, clampedEnd.timeIntervalSince(clampedStart))
            guard duration > 0 else { continue }

            totalActive += duration
            categorySeconds[session.category, default: 0] += duration

            let existing = appTotals[session.appName]
            appTotals[session.appName] = (session.category, (existing?.seconds ?? 0) + duration)

            if let previous = previousApp, previous != session.appName {
                switches += 1
            }
            previousApp = session.appName

            if session.category == .deepWork {
                if let lastEnd = lastFocusEnd, clampedStart.timeIntervalSince(lastEnd) <= 120 {
                    currentFocusBlock += duration
                } else {
                    currentFocusBlock = duration
                }
                lastFocusEnd = clampedEnd
                longestFocusBlock = max(longestFocusBlock, currentFocusBlock)
            } else if duration > 90 {
                currentFocusBlock = 0
                lastFocusEnd = nil
            }
        }

        let topApps = appTotals
            .map { DigestAppEntry(appName: $0.key, category: $0.value.category, duration: $0.value.seconds) }
            .sorted { $0.duration > $1.duration }
            .prefix(8)

        let deepSeconds = categorySeconds[.deepWork] ?? 0
        let entSeconds = categorySeconds[.entertainment] ?? 0
        let focusRatio = totalActive > 0 ? deepSeconds / totalActive : 0
        let distractionRatio = totalActive > 0 ? entSeconds / totalActive : 0
        let switchPenalty = totalActive > 0 ? min(0.25, (Double(switches) / max(1, totalActive / 3600)) / 160.0) : 0
        let rawScore = (focusRatio * 100.0) - (distractionRatio * 35.0) - (switchPenalty * 100.0) + (longestFocusBlock >= 2700 ? 15 : 0)
        let focusScore = totalActive < 60 ? 0 : Int(min(100, max(10, rawScore.rounded())))

        let takeaways = generateTakeaways(
            totalActive: totalActive,
            categorySeconds: categorySeconds,
            switches: switches,
            longestFocus: longestFocusBlock
        )

        return DigestSummary(
            periodLabel: periodLabel,
            totalActiveSeconds: totalActive,
            categorySeconds: categorySeconds,
            topApps: Array(topApps),
            contextSwitchCount: switches,
            longestFocusBlockSeconds: longestFocusBlock,
            focusScore: focusScore,
            takeaways: takeaways
        )
    }

    private static func generateTakeaways(
        totalActive: TimeInterval,
        categorySeconds: [ActivityCategory: TimeInterval],
        switches: Int,
        longestFocus: TimeInterval
    ) -> [String] {
        guard totalActive >= 60 else {
            return [
                "ZeRwN is warming up—check back after a few minutes of activity.",
                "Connect Calendar & Reminders so important events appear above your pet.",
                "Customize app categories in Tracking & Privacy to sharpen your focus score."
            ]
        }

        var items: [String] = []
        let deepMins = Int(((categorySeconds[.deepWork] ?? 0) / 60).rounded())
        let entMins = Int(((categorySeconds[.entertainment] ?? 0) / 60).rounded())
        let longestMins = Int((longestFocus / 60).rounded())
        let switchesPerHour = Int((Double(switches) / max(0.5, totalActive / 3600)).rounded())

        if longestMins >= 45 {
            items.append("Strong stamina: your longest uninterrupted deep-work block hit \(longestMins) min.")
        } else {
            items.append("Aim for one protected 45-min deep-work sprint before checking chat or feeds.")
        }

        if switchesPerHour >= 25 {
            items.append("Context switching averaged \(switchesPerHour)/hr—try batching messages twice a day.")
        } else {
            items.append("Low fragmentation at \(switchesPerHour) app switches/hr helped protect your attention.")
        }

        if entMins >= 45 && entMins > deepMins / 2 {
            items.append("Entertainment reached \(entMins) min—consider blocking top distractions during focus hours.")
        } else {
            items.append("You logged \(deepMins) min of deep work; schedule tomorrow's top task before wrapping up.")
        }

        return Array(items.prefix(3))
    }

    public static func formatDuration(_ seconds: TimeInterval) -> String {
        let totalMinutes = Int((seconds / 60).rounded())
        if totalMinutes < 1 {
            return "<1m"
        }
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        if hours == 0 {
            return "\(mins)m"
        } else if mins == 0 {
            return "\(hours)h"
        } else {
            return "\(hours)h \(mins)m"
        }
    }
}
