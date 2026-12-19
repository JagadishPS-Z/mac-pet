import CoreGraphics
import Foundation
import Testing
@testable import ZeRwNCore

@Suite("ZeRwNCore Tests")
struct ZeRwNCoreTests {
    // MARK: - MeetingLinkParser

    @Test("Extracts Google Meet link from notes")
    func extractsGoogleMeetFromNotes() {
        let info = MeetingLinkParser.extract(
            eventURL: nil,
            location: "Conf Room B",
            notes: "Join us here: https://meet.google.com/abc-defg-hij."
        )
        #expect(info?.providerName == "Google Meet")
        #expect(info?.url.absoluteString == "https://meet.google.com/abc-defg-hij")
    }

    @Test("Extracts Zoom link from event URL")
    func extractsZoomFromURL() {
        let url = URL(string: "https://us02web.zoom.us/j/1234567890?pwd=abc")!
        let info = MeetingLinkParser.extract(eventURL: url, location: nil, notes: nil)
        #expect(info?.providerName == "Zoom")
        #expect(info?.url == url)
    }

    @Test("Extracts Teams link from location")
    func extractsTeamsFromLocation() {
        let info = MeetingLinkParser.extract(
            eventURL: nil,
            location: "https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc/0",
            notes: nil
        )
        #expect(info?.providerName == "Teams")
    }

    @Test("Returns nil when no meeting URL exists")
    func returnsNilWhenNoMeetingURL() {
        let info = MeetingLinkParser.extract(eventURL: nil, location: "Coffee Shop", notes: "Bring notebook")
        #expect(info == nil)
    }

    // MARK: - OverlayLayoutMath

    @Test("Flips overlay below pet near top screen edge")
    func overlayFlipsBelowPetNearTopEdge() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let petFrame = CGRect(x: 600, y: 780, width: 112, height: 112)
        let bubbleSize = CGSize(width: 300, height: 140)
        let placement = OverlayLayoutMath.computeBubblePlacement(
            petFrame: petFrame,
            bubbleSize: bubbleSize,
            within: visible
        )
        #expect(!placement.isAbovePet)
        #expect(placement.frame.maxY <= petFrame.minY)
        #expect(placement.frame.minY >= visible.minY)
    }

    @Test("Clamps overlay horizontally at right edge with tail offset")
    func overlayClampsHorizontallyAtRightEdge() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let petFrame = CGRect(x: 1320, y: 40, width: 112, height: 112)
        let bubbleSize = CGSize(width: 310, height: 120)
        let placement = OverlayLayoutMath.computeBubblePlacement(
            petFrame: petFrame,
            bubbleSize: bubbleSize,
            within: visible,
            margin: 12
        )
        #expect(placement.isAbovePet)
        #expect(placement.frame.maxX <= visible.maxX - 12)
        #expect(placement.tailOffsetX > 0)
    }

    @Test("Snaps pet to right and bottom edge")
    func snapToRightAndBottomEdge() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let snapped = OverlayLayoutMath.snapPetOriginToEdge(
            CGPoint(x: 1310, y: 20),
            petSize: CGSize(width: 112, height: 112),
            within: visible,
            snapThreshold: 28,
            margin: 12
        )
        #expect(snapped.x == CGFloat(1440 - 12 - 112))
        #expect(snapped.y == CGFloat(12))
    }

    @Test("Centers pet + overlay stack vertically and horizontally on screen")
    func centersPetForAlert() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let petSize = CGSize(width: 118, height: 118)
        let origin = OverlayLayoutMath.centeredPetOrigin(
            petSize: petSize,
            estimatedBubbleHeight: 150,
            within: visible
        )
        #expect(abs((origin.x + petSize.width / 2) - visible.midX) < 1)
        let totalCenterY = origin.y + (petSize.height + 150) / 2
        #expect(abs(totalCenterY - visible.midY) < 1)
    }

    @Test("Events stay sticky when requireAcknowledgement is enabled")
    func eventsStayStickyUntilAcknowledged() {
        var manager = AlertQueueManager()
        let now = Date()
        let event = CalendarEventItem(
            id: "sticky-1",
            title: "Important Sync",
            startDate: now.addingTimeInterval(300),
            endDate: now.addingTimeInterval(2100),
            isAllDay: false,
            calendarID: "c1",
            calendarTitle: "Work"
        )
        let added = manager.collectDueAlerts(
            events: [event],
            reminders: [],
            leadPrimaryMinutes: 10,
            leadSecondaryMinutes: 2,
            defaultDuration: 25,
            requireAcknowledgement: true,
            now: now
        )
        #expect(added.count == 1)
        #expect(manager.currentAlert?.autoDismissSeconds == nil)
    }

    // MARK: - ActivityClassifier

    @Test("Classifies browser tabs using window titles")
    func classifiesBrowserEntertainmentAndDeepWorkByWindowTitle() {
        #expect(
            ActivityClassifier.classify(bundleID: "com.google.Chrome", appName: "Google Chrome", windowTitle: "Funny Cats - YouTube", customRules: []) == .entertainment
        )
        #expect(
            ActivityClassifier.classify(bundleID: "com.google.Chrome", appName: "Google Chrome", windowTitle: "Pull Request #42 - GitHub", customRules: []) == .deepWork
        )
    }

    @Test("Respects exclusions and always ignores ZeRwN")
    func respectsExclusionsAndAlwaysIgnoresZeRwN() {
        #expect(
            ActivityClassifier.isExcluded(bundleID: "com.zerwn.desktoppet", appName: "ZeRwN", windowTitle: nil, excludedPatterns: [])
        )
        #expect(
            ActivityClassifier.isExcluded(bundleID: "com.google.Chrome", appName: "Chrome", windowTitle: "Bank Login - Incognito", excludedPatterns: ["incognito"])
        )
    }

    @Test("Custom rule overrides default category")
    func customRuleOverridesDefault() {
        let rule = ClassificationRule(pattern: "youtube", category: .deepWork)
        let cat = ActivityClassifier.classify(
            bundleID: "com.google.Chrome",
            appName: "Google Chrome",
            windowTitle: "Swift Concurrency Lecture - YouTube",
            customRules: [rule]
        )
        #expect(cat == .deepWork)
    }

    // MARK: - AlertQueueManager

    @Test("Collects upcoming event & overdue reminder, prioritizes and snoozes")
    func collectsUpcomingEventAndDueReminderAndSnoozes() {
        var manager = AlertQueueManager()
        let now = Date()
        let event = CalendarEventItem(
            id: "e1",
            title: "Standup",
            startDate: now.addingTimeInterval(90),
            endDate: now.addingTimeInterval(1800),
            isAllDay: false,
            calendarID: "c1",
            calendarTitle: "Work"
        )
        let reminder = ReminderItem(
            id: "r1",
            title: "Pay electricity bill",
            dueDate: now.addingTimeInterval(-600),
            isCompleted: false,
            priority: 1,
            listID: "l1",
            listTitle: "Personal"
        )

        let added = manager.collectDueAlerts(
            events: [event],
            reminders: [reminder],
            leadPrimaryMinutes: 10,
            leadSecondaryMinutes: 2,
            defaultDuration: 25,
            now: now
        )
        #expect(added.count == 2)
        #expect(manager.currentAlert?.title == "Pay electricity bill")

        let reminderAlertID = manager.currentAlert!.id
        manager.snooze(id: reminderAlertID, duration: 600, now: now)
        #expect(manager.currentAlert?.title == "Standup")
        #expect(manager.isSnoozed(id: reminderAlertID, now: now.addingTimeInterval(300)))
        #expect(!manager.isSnoozed(id: reminderAlertID, now: now.addingTimeInterval(700)))
    }

    @Test("Counts pinned high-priority reminders")
    func pinnedHighPriorityReminderCount() {
        let now = Date()
        let items = [
            ReminderItem(id: "1", title: "Urgent", dueDate: now.addingTimeInterval(3600), isCompleted: false, priority: 1, listID: "l", listTitle: "Work"),
            ReminderItem(id: "2", title: "Done urgent", dueDate: now, isCompleted: true, priority: 1, listID: "l", listTitle: "Work"),
            ReminderItem(id: "3", title: "Low", dueDate: now, isCompleted: false, priority: 9, listID: "l", listTitle: "Work")
        ]
        #expect(AlertQueueManager.pinnedHighPriorityCount(in: items, now: now) == 1)
    }

    // MARK: - SuggestionEngine & Cooldown

    @Test("Break reminder triggers and respects anti-nagging cooldown")
    func breakReminderTriggeredAndBlockedByCooldown() {
        var components = DateComponents()
        components.year = 2026
        components.month = 6
        components.day = 15
        components.hour = 14
        components.minute = 0
        let daytimeNow = Calendar.current.date(from: components)!
        let settings = AppSettings()
        let ctx = SuggestionContext(
            sessions: [],
            now: daytimeNow,
            continuousWorkSeconds: 95 * 60,
            lastSuggestionDate: nil,
            isQuietHours: false,
            isWorkHours: true,
            isSuppressedByMeetingOrFullScreen: false,
            settings: settings
        )
        let match = SuggestionEngine.evaluateRule(context: ctx)
        #expect(match?.rule == .breakReminder)

        let cooldownCtx = SuggestionContext(
            sessions: [],
            now: daytimeNow,
            continuousWorkSeconds: 95 * 60,
            lastSuggestionDate: daytimeNow.addingTimeInterval(-10 * 60),
            isQuietHours: false,
            isWorkHours: true,
            isSuppressedByMeetingOrFullScreen: false,
            settings: settings
        )
        #expect(SuggestionEngine.evaluateRule(context: cooldownCtx) == nil)
    }

    @Test("Late-night fatigue rule triggers after 23:00")
    func lateNightFatigueTriggers() {
        var components = DateComponents()
        components.year = 2026
        components.month = 6
        components.day = 15
        components.hour = 23
        components.minute = 30
        let lateNow = Calendar.current.date(from: components)!
        let ctx = SuggestionContext(
            sessions: [],
            now: lateNow,
            continuousWorkSeconds: 40 * 60,
            isQuietHours: true,
            isWorkHours: false,
            settings: AppSettings()
        )
        #expect(SuggestionEngine.evaluateRule(context: ctx)?.rule == .lateNightFatigue)
    }

    @Test("Detects distraction drift during work hours")
    func distractionDriftDuringWorkHours() {
        let now = Date()
        let settings = AppSettings()
        let sessions = [
            ActivitySession(
                bundleID: "com.google.Chrome",
                appName: "Chrome",
                category: .entertainment,
                startTime: now.addingTimeInterval(-50 * 60),
                endTime: now
            )
        ]
        let ctx = SuggestionContext(
            sessions: sessions,
            now: now,
            continuousWorkSeconds: 10 * 60,
            isQuietHours: false,
            isWorkHours: true,
            settings: settings
        )
        let match = SuggestionEngine.evaluateRule(context: ctx)
        #expect(match?.rule == .distractionDrift)
    }

    @Test("Feedback adjusts suggestion cooldown multiplier")
    func feedbackAdjustsCooldownMultiplier() {
        var stats = DailyFeedbackStats()
        stats.record(.notHelpful)
        #expect(stats.cooldownMultiplier > 1.0)
        stats.record(.helpful)
        #expect(stats.cooldownMultiplier < 1.25)
    }

    @Test("Clamps LLM tip output to 18 words")
    func llmWordClamp() {
        let longText = "One two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty"
        let clamped = LLMAdvisor.clampWords(longText, maxWords: 18)
        #expect(clamped.split(separator: " ").count == 18)
        #expect(clamped.hasSuffix("…"))
    }

    // MARK: - GeminiAdvisor

    @Test("Builds valid Gemini 3.1 Flash-Lite generateContent request")
    func buildsGeminiRequest() throws {
        let req = try GeminiAdvisor.buildRequest(
            model: "gemini-3.1-flash-lite",
            apiKey: "test-key-123",
            system: "Be concise",
            user: "Past 60m: 50m Xcode"
        )
        #expect(req.url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.1-flash-lite:generateContent")
        #expect(req.httpMethod == "POST")
        #expect(req.value(forHTTPHeaderField: "x-goog-api-key") == "test-key-123")
        let body = try JSONSerialization.jsonObject(with: req.httpBody!) as? [String: Any]
        #expect(body?["system_instruction"] != nil)
        #expect(body?["contents"] != nil)
    }

    @Test("Parses Gemini response and skips thought parts")
    func parsesGeminiResponseSkippingThoughts() throws {
        let json = """
        {
          "candidates": [
            {
              "content": {
                "parts": [
                  { "thought": true, "text": "Internal reasoning..." },
                  { "text": "Take a 3-minute stretch and hydrate now." }
                ]
              }
            }
          ]
        }
        """
        let text = GeminiAdvisor.parseResponseText(from: Data(json.utf8))
        #expect(text == "Take a 3-minute stretch and hydrate now.")
    }

    // MARK: - ICSParser & CalendarEventMerger

    @Test("Parses ICS feed with unfolded lines, cancelled filtering, and Meet link")
    func parsesICSFeed() {
        let ics = """
        BEGIN:VCALENDAR\r
        X-WR-CALNAME:Work Google\r
        BEGIN:VEVENT\r
        UID:evt-1\r
        DTSTART:20261220T090000Z\r
        DTEND:20261220T093000Z\r
        SUMMARY:Daily Sync\\, Team\r
        DESCRIPTION:Join here: https://meet.google.com/xyz-uvwx-\r
         rst\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        UID:evt-cancelled\r
        STATUS:CANCELLED\r
        DTSTART:20261220T100000Z\r
        DTEND:20261220T103000Z\r
        SUMMARY:Cancelled Meeting\r
        END:VEVENT\r
        END:VCALENDAR
        """
        let start = ISO8601DateFormatter().date(from: "2026-12-20T00:00:00Z")!
        let end = ISO8601DateFormatter().date(from: "2026-12-21T00:00:00Z")!
        let events = ICSParser.parseEvents(
            from: ics,
            calendarID: "g1",
            calendarTitle: "Google",
            windowStart: start,
            windowEnd: end
        )
        #expect(events.count == 1)
        #expect(events[0].title == "Daily Sync, Team")
        #expect(events[0].calendarTitle == "Work Google")
        #expect(events[0].source == .google)
        #expect(events[0].meetingInfo?.providerName == "Google Meet")
        #expect(events[0].meetingInfo?.url.absoluteString == "https://meet.google.com/xyz-uvwx-rst")
    }

    @Test("Expands daily recurring ICS events inside window")
    func expandsDailyRecurringICSEvent() {
        let ics = """
        BEGIN:VCALENDAR
        BEGIN:VEVENT
        UID:rec-1
        DTSTART:20261218T080000Z
        DTEND:20261218T083000Z
        RRULE:FREQ=DAILY;COUNT=10
        SUMMARY:Morning Standup
        END:VEVENT
        END:VCALENDAR
        """
        let start = ISO8601DateFormatter().date(from: "2026-12-20T00:00:00Z")!
        let end = ISO8601DateFormatter().date(from: "2026-12-22T00:00:00Z")!
        let events = ICSParser.parseEvents(
            from: ics,
            calendarID: "g1",
            calendarTitle: "Google",
            windowStart: start,
            windowEnd: end
        )
        #expect(events.count == 2)
    }

    @Test("Merges Apple and Google events, deduplicating and keeping richest metadata")
    func mergesAppleAndGoogleEvents() {
        let start = ISO8601DateFormatter().date(from: "2026-12-20T14:00:00Z")!
        let appleDup = CalendarEventItem(
            id: "a1",
            title: "Design Review",
            startDate: start,
            endDate: start.addingTimeInterval(1800),
            isAllDay: false,
            calendarID: "ac1",
            calendarTitle: "Work",
            source: .apple
        )
        let googleDupWithMeet = CalendarEventItem(
            id: "g1",
            title: "  design   review ",
            startDate: start.addingTimeInterval(15),
            endDate: start.addingTimeInterval(1815),
            isAllDay: false,
            calendarID: "gc1",
            calendarTitle: "Google Work",
            meetingInfo: MeetingInfo(providerName: "Google Meet", url: URL(string: "https://meet.google.com/aaa-bbbb-ccc")!),
            source: .google
        )
        let googleUnique = CalendarEventItem(
            id: "g2",
            title: "Dentist",
            startDate: start.addingTimeInterval(7200),
            endDate: start.addingTimeInterval(9000),
            isAllDay: false,
            calendarID: "gc2",
            calendarTitle: "Personal",
            source: .google
        )

        let merged = CalendarEventMerger.merge(appleEvents: [appleDup], googleEvents: [googleDupWithMeet, googleUnique])
        #expect(merged.count == 2)
        #expect(merged[0].source == .google)
        #expect(merged[0].meetingInfo?.providerName == "Google Meet")
        #expect(merged[1].title == "Dentist")
    }

    // MARK: - StorageService & DailyDigestBuilder

    @Test("Storage persists, prunes old records, exports JSON, and builds digest")
    func storageRoundTripAndRetentionPruning() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("zerwn-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = StorageService(baseDirectory: tempDir)
        let now = Date()
        store.appendSession(ActivitySession(bundleID: "a", appName: "Xcode", category: .deepWork, startTime: now.addingTimeInterval(-3000), endTime: now))
        store.appendSession(ActivitySession(bundleID: "b", appName: "OldApp", category: .neutral, startTime: now.addingTimeInterval(-45 * 86_400), endTime: now.addingTimeInterval(-44 * 86_400)))

        #expect(store.allSessions().count == 2)
        store.pruneOldData(retentionDays: 30, now: now)
        #expect(store.allSessions().count == 1)

        let exported = try store.exportJSON()
        #expect(exported.count > 50)

        let digest = DailyDigestBuilder.build(sessions: store.allSessions(), periodLabel: "Today", since: now.addingTimeInterval(-7200), until: now)
        #expect(abs(digest.longestFocusBlockSeconds - 3000) < 1)
        #expect(digest.focusScore > 50)
        #expect(digest.takeaways.count == 3)
    }
}
