import AppKit
import SwiftUI
import ZeRwNCore

@MainActor
private final class WindowRegistry {
    var settingsWindow: NSWindow?
    var digestWindow: NSWindow?
    var onboardingWindow: NSWindow?

    func show<Content: View>(
        _ slot: ReferenceWritableKeyPath<WindowRegistry, NSWindow?>,
        title: String,
        size: CGSize,
        content: () -> Content
    ) {
        if let existing = self[keyPath: slot] {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: content())
        self[keyPath: slot] = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

@MainActor
final class ZeRwNAppDelegate: NSObject, NSApplicationDelegate {
    let coordinator = AppCoordinator()
    private let windows = WindowRegistry()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        coordinator.openSettingsWindow = { [weak self] in
            guard let self else { return }
            self.windows.show(\.settingsWindow, title: "ZeRwN Settings", size: CGSize(width: 620, height: 500)) {
                SettingsView(coordinator: self.coordinator)
            }
        }

        coordinator.openDigestWindow = { [weak self] in
            guard let self else { return }
            self.windows.show(\.digestWindow, title: "ZeRwN Productivity Digest", size: CGSize(width: 660, height: 520)) {
                DigestView(coordinator: self.coordinator)
            }
        }

        coordinator.openOnboardingWindow = { [weak self] in
            guard let self else { return }
            self.windows.show(\.onboardingWindow, title: "Welcome to ZeRwN", size: CGSize(width: 560, height: 490)) {
                OnboardingView(coordinator: self.coordinator) { [weak self] in
                    self?.windows.onboardingWindow?.close()
                }
            }
        }

        coordinator.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator.shutdown()
    }
}

@main
struct ZeRwNApp: App {
    @NSApplicationDelegateAdaptor(ZeRwNAppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra(delegate.coordinator.settingsStore.settings.petName, systemImage: "pawprint.fill") {
            let coordinator = delegate.coordinator

            Button(coordinator.isPetVisible ? "Bring \(coordinator.settingsStore.settings.petName) to Front" : "Show \(coordinator.settingsStore.settings.petName)") {
                if coordinator.isPetVisible {
                    coordinator.windowController.bringToFront()
                } else {
                    coordinator.showPet()
                }
            }

            if coordinator.isPetVisible {
                Button("Hide Pet") { coordinator.hidePet() }
            }

            Button("Open Status Panel") { coordinator.toggleStatusPopover() }
            Button("Daily & Weekly Digest…") { coordinator.openDigestWindow?() }

            Divider()

            Toggle("Activity Monitoring", isOn: Binding(
                get: { coordinator.settingsStore.settings.trackingEnabled },
                set: { _ in coordinator.toggleTracking() }
            ))

            Toggle("Click-Through Mode", isOn: Binding(
                get: { coordinator.settingsStore.settings.clickThroughEnabled },
                set: { _ in coordinator.toggleClickThrough() }
            ))

            Menu("Snooze Reminders") {
                Button("15 minutes") { coordinator.snoozeAllReminders(minutes: 15) }
                Button("1 hour") { coordinator.snoozeAllReminders(minutes: 60) }
                Button("Mute for Today") { coordinator.muteForToday() }
                Divider()
                Button("Resume Alerts") { coordinator.unmuteReminders() }
            }

            Divider()

            Button("Preview Reminder Overlay") { coordinator.triggerTestReminderOverlay() }
            Button("Preview Productivity Tip") { coordinator.triggerTestSuggestionOverlay() }

            Divider()

            Button("Settings…") { coordinator.openSettingsWindow?() }
                .keyboardShortcut(",", modifiers: .command)

            Button("Quit \(coordinator.settingsStore.settings.petName)") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        }
    }
}
