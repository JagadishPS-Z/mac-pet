import SwiftUI
import ZeRwNCore

public struct OnboardingView: View {
    @Bindable var coordinator: AppCoordinator
    let onFinish: () -> Void

    @State private var step: Int = 0
    @State private var geminiKeyInput: String = KeychainHelper.readAPIKey(account: AppCoordinator.geminiAPIKeyAccount) ?? ""
    @State private var apiKeyInput: String = KeychainHelper.readAPIKey() ?? ""
    @State private var googleICSInput: String = ""

    public init(coordinator: AppCoordinator, onFinish: @escaping () -> Void) {
        self.coordinator = coordinator
        self.onFinish = onFinish
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Top step indicator
            HStack(spacing: 8) {
                ForEach(0..<4, id: \.self) { idx in
                    Capsule()
                        .fill(idx <= step ? Color.cyan : Color.primary.opacity(0.14))
                        .frame(height: 5)
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 20)

            Group {
                switch step {
                case 0: welcomeStep
                case 1: permissionsStep
                case 2: accessibilityStep
                default: scheduleAndAIStep
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            HStack {
                if step > 0 {
                    Button("Back") {
                        withAnimation { step -= 1 }
                    }
                } else {
                    Button("Skip for now") {
                        complete()
                    }
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if step < 3 {
                    Button("Continue") {
                        withAnimation { step += 1 }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.cyan)
                } else {
                    Button("Launch \(coordinator.settingsStore.settings.petName)") {
                        complete()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.cyan)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
        }
        .frame(width: 560, height: 470)
    }

    private var welcomeStep: some View {
        VStack(spacing: 16) {
            PetCharacterView(
                style: coordinator.settingsStore.settings.petStyle,
                state: .celebrating,
                petName: coordinator.settingsStore.settings.petName,
                scale: 1.05
            )
            .frame(height: 120)

            Text("Meet \(coordinator.settingsStore.settings.petName)")
                .font(.system(size: 24, weight: .bold, design: .rounded))
            Text("Your floating macOS companion for calm focus nudges, calendar overlays, and timely reminders.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)

            HStack(spacing: 10) {
                ForEach(PetStyle.allCases) { style in
                    Button {
                        coordinator.settingsStore.settings.petStyle = style
                        coordinator.refreshPetAppearance()
                    } label: {
                        VStack(spacing: 4) {
                            Text(style.displayName)
                                .font(.system(size: 12, weight: .semibold))
                            Text(style == .cyberCat ? "Midnight" : style == .neonBot ? "Sci-Fi" : "Warm")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: 118, height: 48)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(coordinator.settingsStore.settings.petStyle == style ? Color.cyan.opacity(0.20) : Color.primary.opacity(0.05))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(coordinator.settingsStore.settings.petStyle == style ? Color.cyan : Color.clear, lineWidth: 1.5)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                Text("Name:")
                    .font(.system(size: 12.5, weight: .medium))
                TextField("ZeRwN", text: Binding(
                    get: { coordinator.settingsStore.settings.petName },
                    set: {
                        coordinator.settingsStore.settings.petName = $0
                        coordinator.refreshPetAppearance()
                    }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(width: 180)
            }
        }
    }

    private var permissionsStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Calendar & Reminders Access")
                .font(.system(size: 20, weight: .bold, design: .rounded))
            Text("Grant native EventKit access so \(coordinator.settingsStore.settings.petName) can float upcoming meetings (with one-click Join links) and due reminders above itself.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)

            permissionRow(
                icon: "calendar.badge.clock",
                title: "macOS Calendar",
                detail: "Shows alerts before meetings and extracts Meet/Zoom/Teams links.",
                granted: coordinator.eventKit.hasCalendarAccess
            ) {
                Task {
                    _ = await coordinator.eventKit.requestCalendarAccess()
                    await coordinator.syncCalendarAndReminders()
                }
            }

            permissionRow(
                icon: "checklist",
                title: "macOS Reminders",
                detail: "Surfaces due & high-priority tasks and lets you mark them Done.",
                granted: coordinator.eventKit.hasRemindersAccess
            ) {
                Task {
                    _ = await coordinator.eventKit.requestRemindersAccess()
                    await coordinator.syncCalendarAndReminders()
                }
            }

            Text("You can also connect Google Calendar directly in Settings → Calendar & Reminders (via private iCal URL or Google OAuth).")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
    }

    private var accessibilityStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Optional: Window Title Awareness")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                Text("OPTIONAL")
                    .font(.system(size: 9.5, weight: .heavy))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.secondary.opacity(0.2)))
            }

            Text("By default, \(coordinator.settingsStore.settings.petName) only checks which app is frontmost (e.g., Xcode vs. Chrome). Enabling Accessibility lets it locally spot whether a browser tab looks like documentation vs. entertainment.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                Label("No keystrokes, screenshots, passwords, or full page contents are ever recorded.", systemImage: "lock.shield.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.mint)
                Label("Raw window titles are never sent to any AI provider or saved to disk.", systemImage: "checkmark.shield.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.mint)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.mint.opacity(0.10)))

            Toggle("Enable local window-title classification", isOn: Binding(
                get: { coordinator.settingsStore.settings.windowTitleTrackingEnabled },
                set: { coordinator.settingsStore.settings.windowTitleTrackingEnabled = $0 }
            ))

            if coordinator.settingsStore.settings.windowTitleTrackingEnabled {
                HStack {
                    Text(coordinator.activityMonitor.accessibilityTrusted ? "Accessibility permission granted" : "Accessibility permission needed")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(coordinator.activityMonitor.accessibilityTrusted ? .mint : .orange)
                    Spacer()
                    if !coordinator.activityMonitor.accessibilityTrusted {
                        Button("Grant Accessibility") {
                            coordinator.activityMonitor.promptForAccessibilityPermission()
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private var scheduleAndAIStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Hours & Productivity Advisor")
                .font(.system(size: 20, weight: .bold, design: .rounded))

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                GridRow {
                    Text("Work hours")
                        .font(.system(size: 12.5, weight: .medium))
                    HStack {
                        Stepper("\(coordinator.settingsStore.settings.workStartHour):00", value: Binding(
                            get: { coordinator.settingsStore.settings.workStartHour },
                            set: { coordinator.settingsStore.settings.workStartHour = $0 }
                        ), in: 0...23)
                        Text("to")
                        Stepper("\(coordinator.settingsStore.settings.workEndHour):00", value: Binding(
                            get: { coordinator.settingsStore.settings.workEndHour },
                            set: { coordinator.settingsStore.settings.workEndHour = $0 }
                        ), in: 0...23)
                    }
                }
                GridRow {
                    Text("Quiet hours")
                        .font(.system(size: 12.5, weight: .medium))
                    HStack {
                        Stepper("\(coordinator.settingsStore.settings.quietStartHour):00", value: Binding(
                            get: { coordinator.settingsStore.settings.quietStartHour },
                            set: { coordinator.settingsStore.settings.quietStartHour = $0 }
                        ), in: 0...23)
                        Text("to")
                        Stepper("\(coordinator.settingsStore.settings.quietEndHour):00", value: Binding(
                            get: { coordinator.settingsStore.settings.quietEndHour },
                            set: { coordinator.settingsStore.settings.quietEndHour = $0 }
                        ), in: 0...23)
                    }
                }
            }

            Divider()

            Picker("Suggestion Engine", selection: Binding(
                get: { coordinator.settingsStore.settings.advisorProvider },
                set: { coordinator.settingsStore.settings.advisorProvider = $0 }
            )) {
                ForEach(AdvisorProviderType.allCases) { p in
                    Text(p.displayName).tag(p)
                }
            }

            if coordinator.settingsStore.settings.advisorProvider == .gemini {
                SecureField("Gemini API Key (stored in macOS Keychain)", text: $geminiKeyInput)
                    .textFieldStyle(.roundedBorder)
                Text("Uses model: \(coordinator.settingsStore.settings.geminiModel) (only anonymized counts are sent).")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            } else if coordinator.settingsStore.settings.advisorProvider == .openAICompatible {
                SecureField("API Key (stored in macOS Keychain)", text: $apiKeyInput)
                    .textFieldStyle(.roundedBorder)
            } else if coordinator.settingsStore.settings.advisorProvider == .ollama {
                Text("Ollama URL: \(coordinator.settingsStore.settings.ollamaBaseURL) (editable in Settings)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            } else {
                Text("Works 100% offline with zero network calls.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func permissionRow(
        icon: String,
        title: String,
        detail: String,
        granted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundStyle(.cyan)
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13.5, weight: .semibold))
                Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            Spacer()
            if granted {
                Label("Granted", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.mint)
            } else {
                Button("Allow", action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(.cyan)
                    .controlSize(.small)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.05)))
    }

    private func complete() {
        switch coordinator.settingsStore.settings.advisorProvider {
        case .gemini:
            _ = KeychainHelper.saveAPIKey(geminiKeyInput, account: AppCoordinator.geminiAPIKeyAccount)
        case .openAICompatible:
            _ = KeychainHelper.saveAPIKey(apiKeyInput)
        case .localOnly, .ollama:
            break
        }
        coordinator.settingsStore.settings.hasCompletedOnboarding = true
        coordinator.refreshPetAppearance()
        onFinish()
    }
}
