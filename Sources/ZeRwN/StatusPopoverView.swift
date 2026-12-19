import SwiftUI
import ZeRwNCore

public struct StatusPopoverView: View {
    @Bindable var coordinator: AppCoordinator

    public init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(coordinator.settingsStore.settings.petName)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                    HStack(spacing: 5) {
                        Circle()
                            .fill(coordinator.settingsStore.settings.trackingEnabled ? Color.mint : Color.orange)
                            .frame(width: 7, height: 7)
                        Text(statusSubtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Toggle("Track", isOn: Binding(
                    get: { coordinator.settingsStore.settings.trackingEnabled },
                    set: { _ in coordinator.toggleTracking() }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
                .help("Pause or resume local activity monitoring")
            }

            Divider()

            // Focus timer strip
            focusTimerSection

            // Upcoming calendar events
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Upcoming Events", systemImage: "calendar")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !coordinator.eventKit.hasCalendarAccess {
                        Button("Grant") {
                            Task {
                                _ = await coordinator.eventKit.requestCalendarAccess()
                                await coordinator.syncCalendarAndReminders()
                            }
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .controlSize(.mini)
                    }
                }

                let nextEvents = coordinator.allUpcomingEvents
                    .filter { $0.endDate >= Date() }
                    .prefix(4)

                if nextEvents.isEmpty {
                    let hasAnySource = coordinator.eventKit.hasCalendarAccess || coordinator.settingsStore.settings.googleCalendarSyncMode != .disabled
                    Text(hasAnySource ? "Clear schedule ahead." : "Connect Apple or Google Calendar in Settings.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 2)
                } else {
                    ForEach(Array(nextEvents)) { event in
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(event.source == .google ? Color.blue : Color.cyan)
                                .frame(width: 3, height: 26)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(event.title)
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(1)
                                HStack(spacing: 4) {
                                    Text(event.source.displayName)
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(event.source == .google ? .blue : .cyan)
                                    Text("•")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.tertiary)
                                    Text(event.isAllDay ? "All day" : event.startDate.formatted(date: .omitted, time: .shortened))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if let meeting = event.meetingInfo {
                                Button("Join") {
                                    NSWorkspace.shared.open(meeting.url)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(event.source == .google ? .blue : .cyan)
                                .controlSize(.mini)
                            }
                        }
                    }
                }
            }

            // High priority reminders preview
            if !coordinator.eventKit.openReminders.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Label("Reminders (\(coordinator.eventKit.openReminders.count))", systemImage: "checklist")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    ForEach(Array(coordinator.eventKit.openReminders.prefix(2))) { reminder in
                        HStack(spacing: 6) {
                            Button {
                                coordinator.completeReminder(reminder, alert: nil)
                            } label: {
                                Image(systemName: "circle")
                                    .font(.system(size: 12))
                                    .foregroundStyle(reminder.isHighPriority ? .red : .secondary)
                            }
                            .buttonStyle(.plain)
                            Text(reminder.title)
                                .font(.system(size: 11.5))
                                .lineLimit(1)
                            Spacer()
                        }
                    }
                }
            }

            // Latest productivity suggestion
            if let suggestion = coordinator.latestSuggestion {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Label(suggestion.title, systemImage: "sparkles")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.purple)
                        Spacer()
                        Text(suggestion.source)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.tertiary)
                    }
                    Text(suggestion.message)
                        .font(.system(size: 11.5))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Button {
                            coordinator.recordSuggestionFeedback(suggestion, feedback: .helpful)
                        } label: {
                            Label("Helpful", systemImage: "hand.thumbsup")
                                .font(.system(size: 10))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(suggestion.feedback == .helpful ? .mint : .secondary)

                        Button {
                            coordinator.recordSuggestionFeedback(suggestion, feedback: .notHelpful)
                        } label: {
                            Label("Less often", systemImage: "hand.thumbsdown")
                                .font(.system(size: 10))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(suggestion.feedback == .notHelpful ? .orange : .secondary)
                    }
                }
                .padding(9)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.purple.opacity(0.10)))
            }

            Divider()

            // Quick actions footer
            HStack(spacing: 8) {
                Button {
                    coordinator.windowController.closePopover()
                    coordinator.openDigestWindow?()
                } label: {
                    Label("Digest", systemImage: "chart.bar.fill")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    coordinator.windowController.closePopover()
                    coordinator.openSettingsWindow?()
                } label: {
                    Label("Settings", systemImage: "gearshape")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Menu {
                    Button("Preview Reminder Overlay") {
                        coordinator.windowController.closePopover()
                        coordinator.triggerTestReminderOverlay()
                    }
                    Button("Preview Productivity Tip") {
                        coordinator.windowController.closePopover()
                        coordinator.triggerTestSuggestionOverlay()
                    }
                    Divider()
                    Button("Refresh Calendar & Reminders") {
                        Task { await coordinator.syncCalendarAndReminders() }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 14))
                }
                .menuStyle(.borderlessButton)
                .frame(width: 22)
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private var statusSubtitle: String {
        if !coordinator.settingsStore.settings.trackingEnabled {
            return "Monitoring paused"
        }
        if coordinator.activityMonitor.isUserIdle {
            return "Resting (idle)"
        }
        let app = coordinator.activityMonitor.currentAppName
        return app.isEmpty ? coordinator.petState.displayName : "\(coordinator.petState.displayName) • \(app)"
    }

    @ViewBuilder
    private var focusTimerSection: some View {
        HStack {
            if coordinator.focusTimerActive {
                let mins = coordinator.focusTimerRemainingSeconds / 60
                let secs = coordinator.focusTimerRemainingSeconds % 60
                Image(systemName: "timer")
                    .foregroundStyle(.cyan)
                Text(String(format: "Focus: %02d:%02d", mins, secs))
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                Spacer()
                Button("Stop") {
                    coordinator.stopFocusTimer()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            } else {
                Image(systemName: "bolt.fill")
                    .foregroundStyle(.cyan)
                    .font(.system(size: 11))
                Text("Focus Sprint")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Button("25m") { coordinator.startFocusTimer(minutes: 25) }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                Button("45m") { coordinator.startFocusTimer(minutes: 45) }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
    }
}
