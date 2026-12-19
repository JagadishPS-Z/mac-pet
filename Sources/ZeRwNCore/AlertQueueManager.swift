import Foundation

public struct AlertQueueManager: Sendable {
    public private(set) var queue: [OverlayAlert] = []
    private var dismissedIDs: Set<String> = []
    private var snoozedUntil: [String: Date] = [:]
    public var globalMuteUntil: Date?

    public init() {}

    public var currentAlert: OverlayAlert? {
        queue.first
    }

    public var pendingCount: Int {
        queue.count
    }

    public mutating func enqueue(_ alert: OverlayAlert, now: Date = Date()) {
        if let muteUntil = globalMuteUntil, now < muteUntil {
            // Allow only user-initiated status messages while muted
            if case .statusMessage = alert.kind {
                // proceed
            } else {
                return
            }
        }

        if dismissedIDs.contains(alert.id) { return }
        if let until = snoozedUntil[alert.id], now < until { return }

        // Avoid duplicates
        if let existingIndex = queue.firstIndex(where: { $0.id == alert.id }) {
            queue[existingIndex] = alert
        } else {
            queue.append(alert)
        }
        sortQueue()
    }

    public mutating func dismissCurrent(remember: Bool = true) {
        guard !queue.isEmpty else { return }
        let removed = queue.removeFirst()
        if remember {
            dismissedIDs.insert(removed.id)
        }
    }

    public mutating func dismiss(id: String, remember: Bool = true) {
        queue.removeAll { $0.id == id }
        if remember {
            dismissedIDs.insert(id)
        }
    }

    public mutating func snooze(id: String, duration: TimeInterval, now: Date = Date()) {
        queue.removeAll { $0.id == id }
        snoozedUntil[id] = now.addingTimeInterval(duration)
    }

    public mutating func snoozeAllReminders(duration: TimeInterval, now: Date = Date()) {
        globalMuteUntil = now.addingTimeInterval(duration)
        queue.removeAll { alert in
            switch alert.kind {
            case .calendarEvent, .reminder: return true
            case .suggestion, .statusMessage: return false
            }
        }
    }

    public mutating func clearGlobalMute() {
        globalMuteUntil = nil
    }

    public func isSnoozed(id: String, now: Date = Date()) -> Bool {
        if let until = snoozedUntil[id], now < until {
            return true
        }
        return false
    }

    public func isMuted(now: Date = Date()) -> Bool {
        if let muteUntil = globalMuteUntil, now < muteUntil {
            return true
        }
        return false
    }

    /// Evaluates calendar events and reminders against `now` and returns due alerts ready to enqueue.
    public mutating func collectDueAlerts(
        events: [CalendarEventItem],
        reminders: [ReminderItem],
        leadPrimaryMinutes: Int,
        leadSecondaryMinutes: Int,
        defaultDuration: TimeInterval,
        requireAcknowledgement: Bool = true,
        now: Date = Date()
    ) -> [OverlayAlert] {
        var added: [OverlayAlert] = []

        for event in events where !event.isAllDay {
            let secondsUntilStart = event.startDate.timeIntervalSince(now)
            if secondsUntilStart < -120 { continue } // Already started >2m ago

            let primaryWindow = Double(max(1, leadPrimaryMinutes)) * 60
            let secondaryWindow = Double(max(1, leadSecondaryMinutes)) * 60

            if secondsUntilStart <= secondaryWindow && secondsUntilStart >= -120 {
                let alertID = "event-\(event.id)-lead-\(leadSecondaryMinutes)"
                let alert = OverlayAlert(
                    id: alertID,
                    kind: .calendarEvent(event, leadMinutes: leadSecondaryMinutes),
                    urgency: .imminent,
                    createdAt: now,
                    autoDismissSeconds: requireAcknowledgement ? nil : max(defaultDuration, 35)
                )
                let before = queue.count
                enqueue(alert, now: now)
                if queue.count > before { added.append(alert) }
            } else if secondsUntilStart <= primaryWindow {
                let alertID = "event-\(event.id)-lead-\(leadPrimaryMinutes)"
                let alert = OverlayAlert(
                    id: alertID,
                    kind: .calendarEvent(event, leadMinutes: leadPrimaryMinutes),
                    urgency: .upcoming,
                    createdAt: now,
                    autoDismissSeconds: requireAcknowledgement ? nil : defaultDuration
                )
                let before = queue.count
                enqueue(alert, now: now)
                if queue.count > before { added.append(alert) }
            }
        }

        for reminder in reminders where !reminder.isCompleted {
            guard let dueDate = reminder.dueDate else { continue }
            let delta = dueDate.timeIntervalSince(now)
            if delta <= 0 {
                let alertID = "reminder-\(reminder.id)-\(Int(dueDate.timeIntervalSince1970))"
                let urgency: AlertUrgency = delta < -300 ? .overdue : .reminderDue
                let alert = OverlayAlert(
                    id: alertID,
                    kind: .reminder(reminder),
                    urgency: urgency,
                    createdAt: now,
                    autoDismissSeconds: nil // Sticky until user clicks Done/Snooze/Dismiss
                )
                let before = queue.count
                enqueue(alert, now: now)
                if queue.count > before { added.append(alert) }
            }
        }

        return added
    }

    public static func pinnedHighPriorityCount(in reminders: [ReminderItem], now: Date = Date()) -> Int {
        reminders.filter { reminder in
            guard !reminder.isCompleted && reminder.isHighPriority else { return false }
            if let due = reminder.dueDate {
                return due <= now.addingTimeInterval(24 * 3600)
            }
            return true
        }.count
    }

    private mutating func sortQueue() {
        queue.sort { lhs, rhs in
            if lhs.urgency != rhs.urgency {
                return lhs.urgency > rhs.urgency
            }
            return lhs.createdAt > rhs.createdAt
        }
    }
}
