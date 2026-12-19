import AppKit
import Foundation
import Observation
import SwiftUI
import ZeRwNCore

@Observable
@MainActor
public final class AppCoordinator {
    public let settingsStore = SettingsStore()
    public let storage = StorageService()
    public let eventKit = EventKitService()
    public let googleCalendar = GoogleCalendarService()
    public let activityMonitor: ActivityMonitorService
    public let windowController = PetWindowController()

    public private(set) var allUpcomingEvents: [CalendarEventItem] = []

    public private(set) var petState: PetState = .idle
    public private(set) var facingRight: Bool = true
    public private(set) var isPetVisible: Bool = true
    public private(set) var latestSuggestion: ProductivitySuggestion?
    public private(set) var pinnedReminderCount: Int = 0
    public private(set) var queuedAlertCount: Int = 0
    public private(set) var currentAlert: OverlayAlert?

    // Focus timer state
    public private(set) var focusTimerActive: Bool = false
    public private(set) var focusTimerRemainingSeconds: Int = 0
    public private(set) var focusTimerTotalSeconds: Int = 0

    // Windows managed via callbacks from ZeRwNApp
    public var openSettingsWindow: (() -> Void)?
    public var openDigestWindow: (() -> Void)?
    public var openOnboardingWindow: (() -> Void)?

    private var alertQueue = AlertQueueManager()
    private var eventSyncTimer: Timer?
    private var alertCheckTimer: Timer?
    private var wanderTimer: Timer?
    private var autoDismissWorkItem: DispatchWorkItem?
    private var focusTimer: Timer?
    private var transientStateResetItem: DispatchWorkItem?
    private var lastSuggestionCheck: Date = .distantPast
    private var hasStarted = false

    public init() {
        self.activityMonitor = ActivityMonitorService(storage: storage, settingsStore: settingsStore)
        self.latestSuggestion = storage.latestSuggestion()
    }

    public func start() {
        guard !hasStarted else { return }
        hasStarted = true

        // Prune old data on startup
        storage.pruneOldData(retentionDays: settingsStore.settings.retentionDays)

        // Hook up window callbacks
        windowController.onPositionCommitted = { [weak self] origin, displayID in
            guard let self, !self.windowController.isCenteredForAlert else { return }
            self.settingsStore.savePetOrigin(origin, forDisplayID: displayID)
        }
        windowController.onLeftClick = { [weak self] in
            self?.toggleStatusPopover()
        }
        windowController.contextMenuProvider = { [weak self] in
            self?.buildContextMenu() ?? NSMenu()
        }
        windowController.setClickThrough(settingsStore.settings.clickThroughEnabled)

        // Hook up EventKit sync
        eventKit.onDataChanged = { [weak self] in
            Task { @MainActor in
                await self?.syncCalendarAndReminders()
            }
        }

        // Hook up Activity Monitor
        activityMonitor.onSessionUpdated = { [weak self] in
            self?.handleActivityTick()
        }

        // Show ZeRwN immediately
        showPet()

        // Start monitoring
        activityMonitor.start()

        // Initial EventKit sync
        Task {
            await syncCalendarAndReminders()
        }

        // Schedule timers
        eventSyncTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.syncCalendarAndReminders()
            }
        }

        alertCheckTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateAlertsAndState()
            }
        }

        rescheduleWanderTimer()

        // Listen for screen configuration changes
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.windowController.bringToFront()
            }
        }

        // Show onboarding on first launch
        if !settingsStore.settings.hasCompletedOnboarding {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.openOnboardingWindow?()
            }
        } else {
            showTransientStatus("\(settingsStore.settings.petName) is ready! Click me for status.")
        }
    }

    public func shutdown() {
        activityMonitor.stop()
        eventSyncTimer?.invalidate()
        alertCheckTimer?.invalidate()
        wanderTimer?.invalidate()
        focusTimer?.invalidate()
        autoDismissWorkItem?.cancel()
    }

    // MARK: - Pet Rendering & Movement

    public func showPet() {
        isPetVisible = true
        windowController.showPet(
            content: makePetView(),
            scale: settingsStore.settings.petScale,
            savedOrigin: { [weak self] displayID in
                self?.settingsStore.savedPetOrigin(forDisplayID: displayID)
            }
        )
    }

    public func hidePet() {
        isPetVisible = false
        windowController.hidePet()
    }

    public func refreshPetAppearance() {
        windowController.setClickThrough(settingsStore.settings.clickThroughEnabled)
        windowController.updatePetContent(makePetView(), scale: settingsStore.settings.petScale)
        rescheduleWanderTimer()
    }

    private func makePetView() -> PetCharacterView {
        PetCharacterView(
            style: settingsStore.settings.petStyle,
            state: petState,
            petName: settingsStore.settings.petName,
            facingRight: facingRight,
            scale: settingsStore.settings.petScale,
            animationsEnabled: settingsStore.settings.animationsEnabled,
            pinnedBadgeCount: settingsStore.settings.pinHighPriorityRemindersBadge ? pinnedReminderCount : 0,
            queuedAlertCount: queuedAlertCount
        )
    }

    private func setPetState(_ newState: PetState, revertAfter seconds: TimeInterval? = nil) {
        transientStateResetItem?.cancel()
        petState = newState
        windowController.updatePetContent(makePetView(), scale: settingsStore.settings.petScale)

        if let seconds {
            let item = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.recomputeBaselinePetState()
            }
            transientStateResetItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
        }
    }

    private func recomputeBaselinePetState() {
        let nextState: PetState
        if currentAlert != nil {
            nextState = .alerting
        } else if alertQueue.isMuted() {
            nextState = .doNotDisturb
        } else if settingsStore.isQuietHours() || activityMonitor.isUserIdle {
            nextState = .sleeping
        } else {
            nextState = .idle
        }
        petState = nextState
        windowController.updatePetContent(makePetView(), scale: settingsStore.settings.petScale)
    }

    public func rescheduleWanderTimer() {
        wanderTimer?.invalidate()
        guard settingsStore.settings.wandersAlongEdges else { return }
        let interval = settingsStore.settings.movementFrequency.wanderIntervalSeconds
        wanderTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.performGentleWander()
            }
        }
    }

    private func performGentleWander() {
        guard isPetVisible,
              settingsStore.settings.wandersAlongEdges,
              settingsStore.settings.animationsEnabled,
              currentAlert == nil,
              !windowController.isCenteredForAlert,
              petState == .idle,
              !settingsStore.settings.clickThroughEnabled else {
            return
        }

        let currentFrame = windowController.currentPetFrame
        let visible = windowController.currentVisibleFrame
        let nextOrigin = OverlayLayoutMath.nextWanderOrigin(
            current: currentFrame.origin,
            petSize: currentFrame.size,
            within: visible
        )
        guard abs(nextOrigin.x - currentFrame.origin.x) > 20 else { return }

        facingRight = nextOrigin.x >= currentFrame.origin.x
        let duration = min(4.0, max(1.4, Double(abs(nextOrigin.x - currentFrame.origin.x)) / 70.0))
        setPetState(.walking)
        windowController.animateMove(to: nextOrigin, duration: duration)

        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.1) { [weak self] in
            guard let self, self.petState == .walking else { return }
            self.recomputeBaselinePetState()
        }
    }

    // MARK: - EventKit & Alert Overlays

    public func syncCalendarAndReminders() async {
        let s = settingsStore.settings
        await eventKit.syncAll(
            selectedCalendarIDs: s.appleCalendarEnabled ? s.selectedCalendarIDs : ["__disabled__"],
            selectedReminderListIDs: s.selectedReminderListIDs
        )
        await googleCalendar.sync(
            mode: s.googleCalendarSyncMode,
            oauthClientID: s.googleOAuthClientID,
            selectedCalendarIDs: s.googleSelectedCalendarIDs
        )
        let appleEvents = s.appleCalendarEnabled ? eventKit.upcomingEvents : []
        allUpcomingEvents = CalendarEventMerger.merge(
            appleEvents: appleEvents,
            googleEvents: googleCalendar.events
        )
        pinnedReminderCount = AlertQueueManager.pinnedHighPriorityCount(in: eventKit.openReminders)
        evaluateAlertsAndState()
    }

    private func evaluateAlertsAndState() {
        let settings = settingsStore.settings
        _ = alertQueue.collectDueAlerts(
            events: allUpcomingEvents,
            reminders: eventKit.openReminders,
            leadPrimaryMinutes: settings.eventLeadMinutesPrimary,
            leadSecondaryMinutes: settings.eventLeadMinutesSecondary,
            defaultDuration: settings.overlayDurationSeconds,
            requireAcknowledgement: settings.requireAcknowledgement
        )
        refreshOverlayDisplay()
    }

    private func refreshOverlayDisplay() {
        let previousID = currentAlert?.id
        currentAlert = alertQueue.currentAlert
        queuedAlertCount = alertQueue.pendingCount
        pinnedReminderCount = AlertQueueManager.pinnedHighPriorityCount(in: eventKit.openReminders)

        if let alert = currentAlert {
            if previousID != alert.id {
                scheduleAutoDismiss(for: alert)
            }
            windowController.showOverlay(centerPet: settingsStore.settings.centerOnAlert) { [weak self] placement in
                guard let self else { return AnyView(EmptyView()) }
                return AnyView(
                    OverlayBubbleView(
                        alert: alert,
                        petName: self.settingsStore.settings.petName,
                        queueCount: self.queuedAlertCount,
                        isAbovePet: placement.isAbovePet,
                        tailOffsetX: placement.tailOffsetX,
                        onJoinMeeting: { url in
                            NSWorkspace.shared.open(url)
                            self.dismissAlert(alert)
                        },
                        onCompleteReminder: { reminder in
                            self.completeReminder(reminder, alert: alert)
                        },
                        onSnooze: { item, duration in
                            self.snoozeAlert(item, duration: duration)
                        },
                        onDismiss: { item in
                            self.dismissAlert(item)
                        },
                        onFeedback: { suggestion, feedback in
                            self.recordSuggestionFeedback(suggestion, feedback: feedback, alert: alert)
                        }
                    )
                )
            }
            if case .suggestion(let s) = alert.kind, s.ruleKind == .focusCelebration {
                setPetState(.celebrating)
            } else {
                setPetState(.alerting)
            }
        } else {
            autoDismissWorkItem?.cancel()
            windowController.hideOverlay()
            recomputeBaselinePetState()
        }
    }

    private func scheduleAutoDismiss(for alert: OverlayAlert) {
        autoDismissWorkItem?.cancel()
        guard let delay = alert.autoDismissSeconds, delay > 0 else { return }
        let id = alert.id
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.currentAlert?.id == id else { return }
            self.alertQueue.dismiss(id: id, remember: true)
            self.refreshOverlayDisplay()
        }
        autoDismissWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    public func completeReminder(_ reminder: ReminderItem, alert: OverlayAlert?) {
        _ = eventKit.completeReminder(id: reminder.id)
        if let alert {
            alertQueue.dismiss(id: alert.id, remember: true)
        }
        setPetState(.celebrating, revertAfter: 2.2)
        refreshOverlayDisplay()
    }

    public func snoozeAlert(_ alert: OverlayAlert, duration: TimeInterval) {
        alertQueue.snooze(id: alert.id, duration: duration)
        refreshOverlayDisplay()
    }

    public func dismissAlert(_ alert: OverlayAlert) {
        alertQueue.dismiss(id: alert.id, remember: true)
        refreshOverlayDisplay()
    }

    public func snoozeAllReminders(minutes: Int) {
        alertQueue.snoozeAllReminders(duration: TimeInterval(minutes * 60))
        refreshOverlayDisplay()
        showTransientStatus("Reminders snoozed for \(minutes >= 60 ? "\(minutes / 60)h" : "\(minutes)m").")
    }

    public func muteForToday() {
        let calendar = Calendar.current
        let tomorrow = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date().addingTimeInterval(86_400))
        alertQueue.snoozeAllReminders(duration: max(3600, tomorrow.timeIntervalSinceNow))
        refreshOverlayDisplay()
        showTransientStatus("Muted reminders for today.")
    }

    public func unmuteReminders() {
        alertQueue.clearGlobalMute()
        evaluateAlertsAndState()
    }

    public func showTransientStatus(_ text: String, duration: TimeInterval = 5.0) {
        let sticky = settingsStore.settings.requireAcknowledgement
        let alert = OverlayAlert(
            id: "status-\(UUID().uuidString)",
            kind: .statusMessage(text),
            urgency: .suggestion,
            autoDismissSeconds: sticky ? nil : duration
        )
        alertQueue.enqueue(alert)
        refreshOverlayDisplay()
    }

    // MARK: - Suggestions & AI Advisor

    private func handleActivityTick() {
        let now = Date()
        guard now.timeIntervalSince(lastSuggestionCheck) >= 60 else {
            recomputeBaselinePetStateIfNeeded()
            return
        }
        lastSuggestionCheck = now

        let recentSessions = storage.sessions(since: now.addingTimeInterval(-3 * 3600))
        let isInMeetingNow = allUpcomingEvents.contains { event in
            !event.isAllDay && event.startDate <= now && event.endDate >= now
        }
        let context = SuggestionContext(
            sessions: recentSessions,
            now: now,
            continuousWorkSeconds: activityMonitor.continuousWorkSeconds,
            lastSuggestionDate: latestSuggestion?.createdAt,
            isQuietHours: settingsStore.isQuietHours(at: now),
            isWorkHours: settingsStore.isWorkHours(at: now),
            isSuppressedByMeetingOrFullScreen: isInMeetingNow || activityMonitor.isFrontmostFullScreen,
            feedbackStats: storage.feedbackStats(),
            settings: settingsStore.settings
        )

        guard let match = SuggestionEngine.evaluateRule(context: context) else {
            recomputeBaselinePetStateIfNeeded()
            return
        }

        Task {
            setPetState(.thinking)
            let advisor = makeAdvisor()
            let suggestion = await advisor.generateSuggestion(
                rule: match.rule,
                summary: match.summary,
                petName: settingsStore.settings.petName,
                tone: settingsStore.settings.advisorTone
            )
            storage.appendSuggestion(suggestion)
            latestSuggestion = suggestion

            let alert = OverlayAlert(
                id: "suggestion-\(suggestion.id.uuidString)",
                kind: .suggestion(suggestion),
                urgency: .suggestion,
                autoDismissSeconds: settingsStore.settings.requireAcknowledgement ? nil : settingsStore.settings.overlayDurationSeconds
            )
            alertQueue.enqueue(alert)
            refreshOverlayDisplay()
        }
    }

    private func recomputeBaselinePetStateIfNeeded() {
        guard currentAlert == nil, petState != .walking, petState != .celebrating else { return }
        recomputeBaselinePetState()
    }

    public static let geminiAPIKeyAccount = "gemini_api_key"

    private func makeAdvisor() -> any ProductivityAdvisor {
        let s = settingsStore.settings
        switch s.advisorProvider {
        case .localOnly:
            return LocalHeuristicAdvisor()
        case .gemini:
            let key = KeychainHelper.readAPIKey(account: Self.geminiAPIKeyAccount)
            return GeminiAdvisor(model: s.geminiModel, apiKey: key)
        case .openAICompatible:
            let key = KeychainHelper.readAPIKey()
            return LLMAdvisor(baseURL: s.llmBaseURL, model: s.llmModel, apiKey: key, isOllama: false)
        case .ollama:
            return LLMAdvisor(baseURL: s.ollamaBaseURL, model: s.ollamaModel, apiKey: nil, isOllama: true)
        }
    }

    public func previewLiveAISuggestion() {
        let now = Date()
        let recent = storage.sessions(since: now.addingTimeInterval(-2 * 3600))
        let summary = SuggestionEngine.buildAnonymizedSummary(
            sessions: recent,
            now: now,
            windowMinutes: 120,
            continuousWorkSeconds: max(activityMonitor.continuousWorkSeconds, 25 * 60)
        )
        Task {
            setPetState(.thinking)
            let advisor = makeAdvisor()
            let tip = await advisor.generateSuggestion(
                rule: .aiInsight,
                summary: summary,
                petName: settingsStore.settings.petName,
                tone: settingsStore.settings.advisorTone
            )
            storage.appendSuggestion(tip)
            latestSuggestion = tip
            let alert = OverlayAlert(
                id: "live-ai-\(tip.id.uuidString)",
                kind: .suggestion(tip),
                urgency: .suggestion,
                autoDismissSeconds: settingsStore.settings.requireAcknowledgement ? nil : settingsStore.settings.overlayDurationSeconds
            )
            alertQueue.enqueue(alert)
            refreshOverlayDisplay()
        }
    }

    public func recordSuggestionFeedback(
        _ suggestion: ProductivitySuggestion,
        feedback: SuggestionFeedback,
        alert: OverlayAlert? = nil
    ) {
        storage.recordFeedback(feedback, forSuggestionID: suggestion.id)
        if latestSuggestion?.id == suggestion.id {
            latestSuggestion?.feedback = feedback
        }
        if let alert {
            alertQueue.dismiss(id: alert.id, remember: true)
            refreshOverlayDisplay()
        }
    }

    // MARK: - Demo / Preview Helpers

    public func triggerTestReminderOverlay() {
        let demo = ReminderItem(
            id: "demo-reminder-\(UUID().uuidString)",
            title: "Ship ZeRwN desktop pet demo",
            dueDate: Date().addingTimeInterval(60),
            isCompleted: false,
            priority: 1,
            listID: "demo",
            listTitle: "Reminders"
        )
        let alert = OverlayAlert(
            id: "demo-\(demo.id)",
            kind: .reminder(demo),
            urgency: .reminderDue,
            autoDismissSeconds: nil
        )
        alertQueue.enqueue(alert)
        refreshOverlayDisplay()
    }

    public func triggerTestSuggestionOverlay() {
        let demo = ProductivitySuggestion(
            ruleKind: .focusCelebration,
            title: "Focus Streak",
            message: "Awesome flow! Try a 3-minute stretch and grab water before your next sprint.",
            source: "Local"
        )
        latestSuggestion = demo
        let alert = OverlayAlert(
            id: "demo-suggestion-\(demo.id.uuidString)",
            kind: .suggestion(demo),
            urgency: .suggestion,
            autoDismissSeconds: settingsStore.settings.requireAcknowledgement ? nil : 20
        )
        alertQueue.enqueue(alert)
        refreshOverlayDisplay()
    }

    // MARK: - Focus Timer

    public func startFocusTimer(minutes: Int) {
        focusTimer?.invalidate()
        focusTimerTotalSeconds = minutes * 60
        focusTimerRemainingSeconds = minutes * 60
        focusTimerActive = true
        setPetState(.thinking, revertAfter: 1.5)
        focusTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.focusTimerRemainingSeconds > 1 {
                    self.focusTimerRemainingSeconds -= 1
                } else {
                    self.focusTimer?.invalidate()
                    self.focusTimer = nil
                    self.focusTimerActive = false
                    self.focusTimerRemainingSeconds = 0
                    self.setPetState(.celebrating, revertAfter: 4.0)
                    self.showTransientStatus("Focus sprint complete! Great work.", duration: 8)
                }
            }
        }
    }

    public func stopFocusTimer() {
        focusTimer?.invalidate()
        focusTimer = nil
        focusTimerActive = false
        focusTimerRemainingSeconds = 0
        recomputeBaselinePetState()
    }

    // MARK: - Popover & Context Menu

    public func toggleStatusPopover() {
        windowController.togglePopover(content: StatusPopoverView(coordinator: self))
    }

    public func toggleTracking() {
        settingsStore.settings.trackingEnabled.toggle()
        if settingsStore.settings.trackingEnabled {
            activityMonitor.start()
            showTransientStatus("Activity monitoring resumed.")
        } else {
            activityMonitor.flushCurrentSession()
            showTransientStatus("Activity monitoring paused.")
        }
    }

    public func toggleClickThrough() {
        settingsStore.settings.clickThroughEnabled.toggle()
        windowController.setClickThrough(settingsStore.settings.clickThroughEnabled)
    }

    private func buildContextMenu() -> NSMenu {
        let menu = NSMenu()
        let name = settingsStore.settings.petName

        let statusItem = NSMenuItem(title: "Open \(name) Panel", action: #selector(MenuActionTarget.openPanel), keyEquivalent: "")
        statusItem.target = MenuActionTarget.shared
        menu.addItem(statusItem)

        let digestItem = NSMenuItem(title: "Daily & Weekly Digest…", action: #selector(MenuActionTarget.openDigest), keyEquivalent: "")
        digestItem.target = MenuActionTarget.shared
        menu.addItem(digestItem)

        menu.addItem(.separator())

        let clickThrough = NSMenuItem(
            title: settingsStore.settings.clickThroughEnabled ? "Disable Click-Through" : "Enable Click-Through",
            action: #selector(MenuActionTarget.toggleClickThrough),
            keyEquivalent: ""
        )
        clickThrough.target = MenuActionTarget.shared
        menu.addItem(clickThrough)

        let tracking = NSMenuItem(
            title: settingsStore.settings.trackingEnabled ? "Pause Monitoring" : "Resume Monitoring",
            action: #selector(MenuActionTarget.toggleTracking),
            keyEquivalent: ""
        )
        tracking.target = MenuActionTarget.shared
        menu.addItem(tracking)

        let snoozeMenu = NSMenu()
        let s15 = NSMenuItem(title: "15 minutes", action: #selector(MenuActionTarget.snooze15), keyEquivalent: "")
        s15.target = MenuActionTarget.shared
        let s60 = NSMenuItem(title: "1 hour", action: #selector(MenuActionTarget.snooze60), keyEquivalent: "")
        s60.target = MenuActionTarget.shared
        let muteToday = NSMenuItem(title: "Mute for Today", action: #selector(MenuActionTarget.muteToday), keyEquivalent: "")
        muteToday.target = MenuActionTarget.shared
        snoozeMenu.addItem(s15)
        snoozeMenu.addItem(s60)
        snoozeMenu.addItem(.separator())
        snoozeMenu.addItem(muteToday)

        let snoozeParent = NSMenuItem(title: "Snooze Reminders", action: nil, keyEquivalent: "")
        snoozeParent.submenu = snoozeMenu
        menu.addItem(snoozeParent)

        menu.addItem(.separator())

        let resetPos = NSMenuItem(title: "Reset Position to Corner", action: #selector(MenuActionTarget.resetPos), keyEquivalent: "")
        resetPos.target = MenuActionTarget.shared
        menu.addItem(resetPos)

        let testReminder = NSMenuItem(title: "Preview Reminder Overlay", action: #selector(MenuActionTarget.previewReminder), keyEquivalent: "")
        testReminder.target = MenuActionTarget.shared
        menu.addItem(testReminder)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(MenuActionTarget.openSettings), keyEquivalent: ",")
        settingsItem.target = MenuActionTarget.shared
        menu.addItem(settingsItem)

        let quitItem = NSMenuItem(title: "Quit \(name)", action: #selector(MenuActionTarget.quit), keyEquivalent: "q")
        quitItem.target = MenuActionTarget.shared
        menu.addItem(quitItem)

        MenuActionTarget.shared.coordinator = self
        return menu
    }
}

@MainActor
private final class MenuActionTarget: NSObject {
    static let shared = MenuActionTarget()
    weak var coordinator: AppCoordinator?

    @objc func openPanel() { coordinator?.toggleStatusPopover() }
    @objc func openDigest() { coordinator?.openDigestWindow?() }
    @objc func toggleClickThrough() { coordinator?.toggleClickThrough() }
    @objc func toggleTracking() { coordinator?.toggleTracking() }
    @objc func snooze15() { coordinator?.snoozeAllReminders(minutes: 15) }
    @objc func snooze60() { coordinator?.snoozeAllReminders(minutes: 60) }
    @objc func muteToday() { coordinator?.muteForToday() }
    @objc func resetPos() { coordinator?.windowController.resetPositionToCorner() }
    @objc func previewReminder() { coordinator?.triggerTestReminderOverlay() }
    @objc func openSettings() { coordinator?.openSettingsWindow?() }
    @objc func quit() { NSApp.terminate(nil) }
}
