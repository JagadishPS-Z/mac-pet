import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import Observation
import ZeRwNCore

@Observable
@MainActor
public final class ActivityMonitorService {
    public private(set) var currentAppName: String = ""
    public private(set) var currentBundleID: String = ""
    public private(set) var currentCategory: ActivityCategory = .neutral
    public private(set) var isUserIdle: Bool = false
    public private(set) var isFrontmostFullScreen: Bool = false
    public private(set) var continuousWorkSeconds: TimeInterval = 0
    public private(set) var accessibilityTrusted: Bool = AXIsProcessTrusted()

    private let storage: StorageService
    private let settingsStore: SettingsStore

    private var activationObserver: NSObjectProtocol?
    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var heartbeatTimer: Timer?

    private var activeSessionStart: Date?
    private var activeSessionBundleID: String?
    private var activeSessionAppName: String?
    private var activeSessionCategory: ActivityCategory = .neutral
    private var activeSessionWindowTag: String?
    private var lastIdleResetDate: Date = Date()
    private let idleThresholdSeconds: TimeInterval = 180 // 3 minutes

    public var onSessionUpdated: (() -> Void)?

    public init(storage: StorageService, settingsStore: SettingsStore) {
        self.storage = storage
        self.settingsStore = settingsStore
    }

    public func start() {
        stop()
        refreshAccessibilityTrust()

        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.captureFrontmostState(flushPrevious: true)
            }
        }

        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.flushCurrentSession()
                self?.continuousWorkSeconds = 0
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.lastIdleResetDate = Date()
                self?.captureFrontmostState(flushPrevious: false)
            }
        }

        captureFrontmostState(flushPrevious: false)

        // Efficient low-frequency heartbeat (every 15 seconds)
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
    }

    public func stop() {
        flushCurrentSession()
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
            self.activationObserver = nil
        }
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
            self.sleepObserver = nil
        }
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
    }

    public func refreshAccessibilityTrust() {
        accessibilityTrusted = AXIsProcessTrusted()
    }

    public func promptForAccessibilityPermission() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.refreshAccessibilityTrust()
        }
    }

    public func flushCurrentSession(now: Date = Date()) {
        guard let start = activeSessionStart,
              let bundleID = activeSessionBundleID,
              let appName = activeSessionAppName else {
            return
        }
        let duration = now.timeIntervalSince(start)
        if duration >= 2 {
            let session = ActivitySession(
                bundleID: bundleID,
                appName: appName,
                category: activeSessionCategory,
                startTime: start,
                endTime: now,
                windowTitleTag: activeSessionWindowTag
            )
            storage.appendSession(session)
        }
        activeSessionStart = nil
        activeSessionBundleID = nil
        activeSessionAppName = nil
        activeSessionWindowTag = nil
    }

    private func tick() {
        refreshAccessibilityTrust()
        guard settingsStore.settings.trackingEnabled else {
            flushCurrentSession()
            isUserIdle = false
            return
        }

        let idleSeconds = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .null)
        let now = Date()

        if idleSeconds >= idleThresholdSeconds {
            if !isUserIdle {
                flushCurrentSession(now: now.addingTimeInterval(-idleThresholdSeconds))
                isUserIdle = true
            }
            continuousWorkSeconds = 0
            lastIdleResetDate = now
            onSessionUpdated?()
            return
        }

        if isUserIdle {
            isUserIdle = false
            lastIdleResetDate = now
            captureFrontmostState(flushPrevious: false)
        } else {
            // Re-evaluate window title / full-screen state softly
            captureFrontmostState(flushPrevious: false)
        }

        // Accumulate continuous work when in work/communication/browsing
        if currentCategory == .deepWork || currentCategory == .communication || currentCategory == .browsing {
            continuousWorkSeconds += 15
        } else if currentCategory == .entertainment {
            continuousWorkSeconds = max(0, continuousWorkSeconds - 10)
        }

        // Periodically checkpoint long sessions (>5 min) so live digest stays fresh
        if let start = activeSessionStart, now.timeIntervalSince(start) >= 300 {
            let bundle = activeSessionBundleID ?? ""
            let name = activeSessionAppName ?? ""
            let cat = activeSessionCategory
            let tag = activeSessionWindowTag
            flushCurrentSession(now: now)
            activeSessionStart = now
            activeSessionBundleID = bundle
            activeSessionAppName = name
            activeSessionCategory = cat
            activeSessionWindowTag = tag
        }

        onSessionUpdated?()
    }

    private func captureFrontmostState(flushPrevious: Bool) {
        guard settingsStore.settings.trackingEnabled else { return }
        guard let frontApp = NSWorkspace.shared.frontmostApplication else { return }

        let bundleID = frontApp.bundleIdentifier ?? ""
        let appName = frontApp.localizedName ?? "Unknown"
        let pid = frontApp.processIdentifier

        var rawWindowTitle: String?
        if settingsStore.settings.windowTitleTrackingEnabled && accessibilityTrusted {
            rawWindowTitle = Self.focusedWindowTitle(pid: pid)
        }

        isFrontmostFullScreen = Self.isAppLikelyFullScreen(pid: pid)

        let settings = settingsStore.settings
        if ActivityClassifier.isExcluded(
            bundleID: bundleID,
            appName: appName,
            windowTitle: rawWindowTitle,
            excludedPatterns: settings.excludedPatterns
        ) {
            if flushPrevious {
                flushCurrentSession()
            }
            return
        }

        let category = ActivityClassifier.classify(
            bundleID: bundleID,
            appName: appName,
            windowTitle: rawWindowTitle,
            customRules: settings.customRules
        )
        let tag = ActivityClassifier.sanitizedDomainTag(from: rawWindowTitle)

        currentAppName = appName
        currentBundleID = bundleID
        currentCategory = category

        let sameContext = (activeSessionBundleID == bundleID && activeSessionCategory == category)
        if !sameContext {
            flushCurrentSession()
            activeSessionStart = Date()
            activeSessionBundleID = bundleID
            activeSessionAppName = appName
            activeSessionCategory = category
            activeSessionWindowTag = tag
        }
    }

    private static func focusedWindowTitle(pid: pid_t) -> String? {
        let appElement = AXUIElementCreateApplication(pid)
        var windowValue: CFTypeRef?
        let winStatus = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &windowValue)
        guard winStatus == .success, let windowValue else { return nil }
        var titleValue: CFTypeRef?
        let titleStatus = AXUIElementCopyAttributeValue(windowValue as! AXUIElement, kAXTitleAttribute as CFString, &titleValue)
        guard titleStatus == .success, let title = titleValue as? String else { return nil }
        return title
    }

    private static func isAppLikelyFullScreen(pid: pid_t) -> Bool {
        guard let screen = NSScreen.main else { return false }
        let screenFrame = screen.frame
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let infoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for info in infoList {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID == pid,
                  let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let width = boundsDict["Width"],
                  let height = boundsDict["Height"] else {
                continue
            }
            if width >= screenFrame.width - 2 && height >= screenFrame.height - 2 {
                return true
            }
        }
        return false
    }
}
