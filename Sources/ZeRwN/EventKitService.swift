import AppKit
import EventKit
import Foundation
import Observation
import ZeRwNCore

public struct SourceOption: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let colorHex: String?
}

private final class ObserverBox: @unchecked Sendable {
    var token: NSObjectProtocol?
    deinit {
        if let token {
            NotificationCenter.default.removeObserver(token)
        }
    }
}

@Observable
@MainActor
public final class EventKitService {
    private let store = EKEventStore()
    private let changeObserverBox = ObserverBox()

    public private(set) var calendarAuthStatus: EKAuthorizationStatus = .notDetermined
    public private(set) var remindersAuthStatus: EKAuthorizationStatus = .notDetermined
    public private(set) var availableCalendars: [SourceOption] = []
    public private(set) var availableReminderLists: [SourceOption] = []
    public private(set) var upcomingEvents: [CalendarEventItem] = []
    public private(set) var openReminders: [ReminderItem] = []
    public private(set) var lastSyncDate: Date?

    public var onDataChanged: (() -> Void)?

    public init() {
        refreshAuthorizationStatuses()
        changeObserverBox.token = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: store,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshSources()
                self?.onDataChanged?()
            }
        }
    }

    public func refreshAuthorizationStatuses() {
        calendarAuthStatus = EKEventStore.authorizationStatus(for: .event)
        remindersAuthStatus = EKEventStore.authorizationStatus(for: .reminder)
    }

    public var hasCalendarAccess: Bool {
        calendarAuthStatus == .fullAccess
    }

    public var hasRemindersAccess: Bool {
        remindersAuthStatus == .fullAccess
    }

    public func requestCalendarAccess() async -> Bool {
        do {
            let granted = try await store.requestFullAccessToEvents()
            refreshAuthorizationStatuses()
            refreshSources()
            return granted
        } catch {
            refreshAuthorizationStatuses()
            return false
        }
    }

    public func requestRemindersAccess() async -> Bool {
        do {
            let granted = try await store.requestFullAccessToReminders()
            refreshAuthorizationStatuses()
            refreshSources()
            return granted
        } catch {
            refreshAuthorizationStatuses()
            return false
        }
    }

    public func refreshSources() {
        refreshAuthorizationStatuses()
        if hasCalendarAccess {
            availableCalendars = store.calendars(for: .event)
                .map { SourceOption(id: $0.calendarIdentifier, title: $0.title, colorHex: Self.hexString(from: $0.color)) }
                .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
        if hasRemindersAccess {
            availableReminderLists = store.calendars(for: .reminder)
                .map { SourceOption(id: $0.calendarIdentifier, title: $0.title, colorHex: Self.hexString(from: $0.color)) }
                .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
    }

    public func syncAll(
        selectedCalendarIDs: [String],
        selectedReminderListIDs: [String]
    ) async {
        refreshSources()
        let now = Date()

        if hasCalendarAccess {
            let endDate = Calendar.current.date(byAdding: .hour, value: 36, to: now) ?? now.addingTimeInterval(36 * 3600)
            let startDate = now.addingTimeInterval(-3600)

            let allCalendars = store.calendars(for: .event)
            let targetCalendars: [EKCalendar]?
            if selectedCalendarIDs.isEmpty {
                targetCalendars = allCalendars
            } else {
                let filtered = allCalendars.filter { selectedCalendarIDs.contains($0.calendarIdentifier) }
                targetCalendars = filtered.isEmpty ? nil : filtered
            }

            if let calendars = targetCalendars {
                let predicate = store.predicateForEvents(withStart: startDate, end: endDate, calendars: calendars)
                let events = store.events(matching: predicate)
                upcomingEvents = events
                    .sorted { $0.startDate < $1.startDate }
                    .map { event in
                        let meeting = MeetingLinkParser.extract(
                            eventURL: event.url,
                            location: event.location,
                            notes: event.notes
                        )
                        return CalendarEventItem(
                            id: event.eventIdentifier ?? UUID().uuidString,
                            title: event.title ?? "Untitled Event",
                            startDate: event.startDate,
                            endDate: event.endDate,
                            isAllDay: event.isAllDay,
                            calendarID: event.calendar.calendarIdentifier,
                            calendarTitle: event.calendar.title,
                            calendarColorHex: Self.hexString(from: event.calendar.color),
                            location: event.location,
                            notes: event.notes,
                            eventURL: event.url,
                            meetingInfo: meeting
                        )
                    }
            } else {
                upcomingEvents = []
            }
        } else {
            upcomingEvents = []
        }

        if hasRemindersAccess {
            let allLists = store.calendars(for: .reminder)
            let targetLists: [EKCalendar]
            if selectedReminderListIDs.isEmpty {
                targetLists = allLists
            } else {
                targetLists = allLists.filter { selectedReminderListIDs.contains($0.calendarIdentifier) }
            }

            if !targetLists.isEmpty {
                let predicate = store.predicateForIncompleteReminders(
                    withDueDateStarting: nil,
                    ending: nil,
                    calendars: targetLists
                )
                let fetched: [ReminderItem] = await withCheckedContinuation { continuation in
                    store.fetchReminders(matching: predicate) { reminders in
                        let mapped = (reminders ?? []).map { item in
                            ReminderItem(
                                id: item.calendarItemIdentifier,
                                title: item.title ?? "Untitled Reminder",
                                dueDate: item.dueDateComponents?.date,
                                isCompleted: item.isCompleted,
                                priority: item.priority,
                                listID: item.calendar.calendarIdentifier,
                                listTitle: item.calendar.title,
                                listColorHex: Self.hexString(from: item.calendar.color),
                                notes: item.notes
                            )
                        }
                        continuation.resume(returning: mapped)
                    }
                }
                openReminders = fetched.sorted { lhs, rhs in
                    switch (lhs.dueDate, rhs.dueDate) {
                    case (let a?, let b?): return a < b
                    case (_?, nil): return true
                    case (nil, _?): return false
                    case (nil, nil): return lhs.priority < rhs.priority
                    }
                }
            } else {
                openReminders = []
            }
        } else {
            openReminders = []
        }

        lastSyncDate = now
    }

    public func completeReminder(id: String) -> Bool {
        guard hasRemindersAccess else { return false }
        guard let item = store.calendarItem(withIdentifier: id) as? EKReminder else { return false }
        item.isCompleted = true
        item.completionDate = Date()
        do {
            try store.save(item, commit: true)
            openReminders.removeAll { $0.id == id }
            return true
        } catch {
            return false
        }
    }

    private static func hexString(from color: NSColor?) -> String? {
        guard let color, let rgb = color.usingColorSpace(.sRGB) else { return nil }
        let r = Int(rgb.redComponent * 255)
        let g = Int(rgb.greenComponent * 255)
        let b = Int(rgb.blueComponent * 255)
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
