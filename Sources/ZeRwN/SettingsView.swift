import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ZeRwNCore

public struct SettingsView: View {
    @Bindable var coordinator: AppCoordinator

    public init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        TabView {
            GeneralSettingsTab(coordinator: coordinator)
                .tabItem { Label("General", systemImage: "gearshape") }

            PetSettingsTab(coordinator: coordinator)
                .tabItem { Label("Pet", systemImage: "pawprint.fill") }

            PrivacySettingsTab(coordinator: coordinator)
                .tabItem { Label("Tracking & Privacy", systemImage: "lock.shield") }

            CalendarSettingsTab(coordinator: coordinator)
                .tabItem { Label("Calendar & Reminders", systemImage: "calendar") }

            AdvisorSettingsTab(coordinator: coordinator)
                .tabItem { Label("AI Advisor", systemImage: "sparkles") }

            AboutSettingsTab(coordinator: coordinator)
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 610, height: 470)
    }
}

private struct GeneralSettingsTab: View {
    @Bindable var coordinator: AppCoordinator
    @State private var launchError: String?

    var body: some View {
        Form {
            Section("Startup & Visibility") {
                Toggle("Launch at Login", isOn: Binding(
                    get: { coordinator.settingsStore.settings.launchAtLogin },
                    set: { newValue in
                        let result = LaunchAtLoginHelper.setEnabled(newValue)
                        switch result {
                        case .success:
                            coordinator.settingsStore.settings.launchAtLogin = newValue
                            launchError = nil
                        case .failure(let error):
                            launchError = error.localizedDescription
                        }
                    }
                ))
                if let launchError {
                    Text("Note: \(launchError) (Works when launched from /Applications/ZeRwN.app)")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                }

                Toggle("Click-Through Mode (ignore mouse clicks on pet)", isOn: Binding(
                    get: { coordinator.settingsStore.settings.clickThroughEnabled },
                    set: {
                        coordinator.settingsStore.settings.clickThroughEnabled = $0
                        coordinator.refreshPetAppearance()
                    }
                ))
                Text("Tip: Turn off Click-Through anytime from the menu bar icon.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Section("Schedule") {
                Stepper("Work starts: \(coordinator.settingsStore.settings.workStartHour):00", value: Binding(
                    get: { coordinator.settingsStore.settings.workStartHour },
                    set: { coordinator.settingsStore.settings.workStartHour = $0 }
                ), in: 0...23)
                Stepper("Work ends: \(coordinator.settingsStore.settings.workEndHour):00", value: Binding(
                    get: { coordinator.settingsStore.settings.workEndHour },
                    set: { coordinator.settingsStore.settings.workEndHour = $0 }
                ), in: 0...23)

                Toggle("Enable Quiet Hours (pet sleeps & softens nudges)", isOn: Binding(
                    get: { coordinator.settingsStore.settings.quietHoursEnabled },
                    set: {
                        coordinator.settingsStore.settings.quietHoursEnabled = $0
                        coordinator.refreshPetAppearance()
                    }
                ))
                if coordinator.settingsStore.settings.quietHoursEnabled {
                    Stepper("Quiet starts: \(coordinator.settingsStore.settings.quietStartHour):00", value: Binding(
                        get: { coordinator.settingsStore.settings.quietStartHour },
                        set: { coordinator.settingsStore.settings.quietStartHour = $0 }
                    ), in: 0...23)
                    Stepper("Quiet ends: \(coordinator.settingsStore.settings.quietEndHour):00", value: Binding(
                        get: { coordinator.settingsStore.settings.quietEndHour },
                        set: { coordinator.settingsStore.settings.quietEndHour = $0 }
                    ), in: 0...23)
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }
}

private struct PetSettingsTab: View {
    @Bindable var coordinator: AppCoordinator

    var body: some View {
        Form {
            Section("Identity") {
                TextField("Pet Name", text: Binding(
                    get: { coordinator.settingsStore.settings.petName },
                    set: {
                        coordinator.settingsStore.settings.petName = $0
                        coordinator.refreshPetAppearance()
                    }
                ))

                Picker("Character Style", selection: Binding(
                    get: { coordinator.settingsStore.settings.petStyle },
                    set: {
                        coordinator.settingsStore.settings.petStyle = $0
                        coordinator.refreshPetAppearance()
                    }
                )) {
                    ForEach(PetStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }

                HStack {
                    Spacer()
                    PetCharacterView(
                        style: coordinator.settingsStore.settings.petStyle,
                        state: .idle,
                        petName: coordinator.settingsStore.settings.petName,
                        scale: 0.95,
                        animationsEnabled: coordinator.settingsStore.settings.animationsEnabled
                    )
                    Spacer()
                }
                .padding(.vertical, 4)
            }

            Section("Behavior") {
                Slider(value: Binding(
                    get: { coordinator.settingsStore.settings.petScale },
                    set: {
                        coordinator.settingsStore.settings.petScale = $0
                        coordinator.refreshPetAppearance()
                    }
                ), in: 0.75...1.45, step: 0.05) {
                    Text("Size (\(Int(coordinator.settingsStore.settings.petScale * 100))%)")
                }

                Toggle("Enable Animations", isOn: Binding(
                    get: { coordinator.settingsStore.settings.animationsEnabled },
                    set: {
                        coordinator.settingsStore.settings.animationsEnabled = $0
                        coordinator.refreshPetAppearance()
                    }
                ))

                Toggle("Wander Gently Along Screen Edge", isOn: Binding(
                    get: { coordinator.settingsStore.settings.wandersAlongEdges },
                    set: {
                        coordinator.settingsStore.settings.wandersAlongEdges = $0
                        coordinator.refreshPetAppearance()
                    }
                ))

                Picker("Movement Frequency", selection: Binding(
                    get: { coordinator.settingsStore.settings.movementFrequency },
                    set: {
                        coordinator.settingsStore.settings.movementFrequency = $0
                        coordinator.refreshPetAppearance()
                    }
                )) {
                    ForEach(PetMovementFrequency.allCases) { freq in
                        Text(freq.displayName).tag(freq)
                    }
                }

                Button("Reset Pet Position to Corner") {
                    coordinator.windowController.resetPositionToCorner()
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }
}

private struct PrivacySettingsTab: View {
    @Bindable var coordinator: AppCoordinator
    @State private var newExclusion = ""
    @State private var newRulePattern = ""
    @State private var newRuleCategory: ActivityCategory = .deepWork
    @State private var statusBanner: String?

    var body: some View {
        Form {
            Section("Monitoring") {
                Toggle("Enable Local Activity Monitoring", isOn: Binding(
                    get: { coordinator.settingsStore.settings.trackingEnabled },
                    set: { _ in coordinator.toggleTracking() }
                ))
                Toggle("Optional: Use Active Window Titles (Accessibility)", isOn: Binding(
                    get: { coordinator.settingsStore.settings.windowTitleTrackingEnabled },
                    set: { coordinator.settingsStore.settings.windowTitleTrackingEnabled = $0 }
                ))
                HStack {
                    Text("Accessibility Status:")
                    Spacer()
                    Text(coordinator.activityMonitor.accessibilityTrusted ? "Granted" : "Not Granted")
                        .foregroundStyle(coordinator.activityMonitor.accessibilityTrusted ? .mint : .secondary)
                    if !coordinator.activityMonitor.accessibilityTrusted {
                        Button("Request") {
                            coordinator.activityMonitor.promptForAccessibilityPermission()
                        }
                        .controlSize(.small)
                    }
                }
                Stepper("Keep history for \(coordinator.settingsStore.settings.retentionDays) days", value: Binding(
                    get: { coordinator.settingsStore.settings.retentionDays },
                    set: { coordinator.settingsStore.settings.retentionDays = $0 }
                ), in: 7...180, step: 7)
            }

            Section("Excluded Apps & Keywords (Never Logged)") {
                HStack {
                    TextField("e.g. signal, bank, stealth", text: $newExclusion)
                    Button("Add") {
                        let trimmed = newExclusion.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        coordinator.settingsStore.settings.excludedPatterns.append(trimmed)
                        newExclusion = ""
                    }
                }
                ForEach(coordinator.settingsStore.settings.excludedPatterns, id: \.self) { item in
                    HStack {
                        Text(item)
                        Spacer()
                        Button(role: .destructive) {
                            coordinator.settingsStore.settings.excludedPatterns.removeAll { $0 == item }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Section("Custom Category Rules") {
                HStack {
                    TextField("App or domain keyword", text: $newRulePattern)
                    Picker("", selection: $newRuleCategory) {
                        ForEach(ActivityCategory.allCases) { cat in
                            Text(cat.displayName).tag(cat)
                        }
                    }
                    .frame(width: 120)
                    Button("Add") {
                        let trimmed = newRulePattern.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        coordinator.settingsStore.settings.customRules.append(
                            ClassificationRule(pattern: trimmed, category: newRuleCategory)
                        )
                        newRulePattern = ""
                    }
                }
                ForEach(coordinator.settingsStore.settings.customRules) { rule in
                    HStack {
                        Text(rule.pattern)
                        Spacer()
                        Text(rule.category.displayName).foregroundStyle(.secondary)
                        Button(role: .destructive) {
                            coordinator.settingsStore.settings.customRules.removeAll { $0.id == rule.id }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Section("Your Data") {
                HStack {
                    Button("Export JSON…") { exportData() }
                    Button("Clear All Activity Data", role: .destructive) {
                        coordinator.storage.clearAllData()
                        statusBanner = "Cleared all stored sessions and suggestions."
                    }
                }
                if let statusBanner {
                    Text(statusBanner).font(.system(size: 11)).foregroundStyle(.mint)
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }

    private func exportData() {
        guard let data = try? coordinator.storage.exportJSON() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "zerwn-activity-export.json"
        if panel.runModal() == .OK, let url = panel.url {
            try? data.write(to: url)
            statusBanner = "Exported to \(url.lastPathComponent)."
        }
    }
}

private struct CalendarSettingsTab: View {
    @Bindable var coordinator: AppCoordinator
    @State private var googleICSDraft: String = ""
    @State private var googleClientSecretDraft: String = KeychainHelper.readAPIKey(account: GoogleCalendarService.oauthClientSecretKeychainAccount) ?? ""
    @State private var syncFeedback: String?

    var body: some View {
        Form {
            Section("Apple Calendar & Reminders (EventKit)") {
                Toggle("Sync Apple Calendar Events", isOn: Binding(
                    get: { coordinator.settingsStore.settings.appleCalendarEnabled },
                    set: {
                        coordinator.settingsStore.settings.appleCalendarEnabled = $0
                        Task { await coordinator.syncCalendarAndReminders() }
                    }
                ))
                HStack {
                    Text("Apple Calendar Access")
                    Spacer()
                    if coordinator.eventKit.hasCalendarAccess {
                        Text("Granted").foregroundStyle(.mint)
                    } else {
                        Button("Grant") {
                            Task {
                                _ = await coordinator.eventKit.requestCalendarAccess()
                                await coordinator.syncCalendarAndReminders()
                            }
                        }
                    }
                }
                HStack {
                    Text("Apple Reminders Access")
                    Spacer()
                    if coordinator.eventKit.hasRemindersAccess {
                        Text("Granted").foregroundStyle(.mint)
                    } else {
                        Button("Grant") {
                            Task {
                                _ = await coordinator.eventKit.requestRemindersAccess()
                                await coordinator.syncCalendarAndReminders()
                            }
                        }
                    }
                }
            }

            Section("Google Calendar (Merged with Apple Calendar)") {
                Picker("Sync Mode", selection: Binding(
                    get: { coordinator.settingsStore.settings.googleCalendarSyncMode },
                    set: {
                        coordinator.settingsStore.settings.googleCalendarSyncMode = $0
                        Task { await coordinator.syncCalendarAndReminders() }
                    }
                )) {
                    ForEach(GoogleCalendarSyncMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                if coordinator.settingsStore.settings.googleCalendarSyncMode == .icalURL {
                    Text("Paste one or more Google Calendar Secret iCal (.ics) addresses (one per line). Stored securely in macOS Keychain.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    TextEditor(text: $googleICSDraft)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(height: 68)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.14)))
                    HStack {
                        Button("Save & Sync Google Calendar") {
                            let lines = googleICSDraft.split(whereSeparator: { $0.isNewline }).map(String.init)
                            _ = coordinator.googleCalendar.saveICSURLs(lines)
                            Task {
                                await coordinator.syncCalendarAndReminders()
                                syncFeedback = coordinator.googleCalendar.lastError ?? "Synced \(coordinator.googleCalendar.events.count) Google event(s)."
                            }
                        }
                        .controlSize(.small)
                        Spacer()
                        Text("Google Calendar → Settings → Secret address in iCal format")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.tertiary)
                    }
                } else if coordinator.settingsStore.settings.googleCalendarSyncMode == .oauthAPI {
                    TextField("Google OAuth Desktop Client ID", text: Binding(
                        get: { coordinator.settingsStore.settings.googleOAuthClientID },
                        set: { coordinator.settingsStore.settings.googleOAuthClientID = $0 }
                    ))
                    SecureField("Client Secret (optional for Desktop apps)", text: $googleClientSecretDraft)

                    HStack {
                        if coordinator.googleCalendar.isSignedInOAuth {
                            Label(coordinator.googleCalendar.signedInEmail ?? "Connected", systemImage: "checkmark.circle.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.mint)
                            Spacer()
                            Button("Sign Out", role: .destructive) {
                                coordinator.googleCalendar.signOutOAuth()
                                Task { await coordinator.syncCalendarAndReminders() }
                            }
                        } else {
                            Button(coordinator.googleCalendar.isAuthorizing ? "Waiting for Browser…" : "Sign in with Google") {
                                Task {
                                    await coordinator.googleCalendar.signInWithGoogleOAuth(
                                        clientID: coordinator.settingsStore.settings.googleOAuthClientID,
                                        clientSecret: googleClientSecretDraft
                                    )
                                    await coordinator.syncCalendarAndReminders()
                                }
                            }
                            .disabled(coordinator.googleCalendar.isAuthorizing)
                        }
                    }

                    if !coordinator.googleCalendar.availableCalendars.isEmpty {
                        ForEach(coordinator.googleCalendar.availableCalendars) { gcal in
                            Toggle(gcal.isPrimary ? "\(gcal.title) (Primary)" : gcal.title, isOn: Binding(
                                get: { coordinator.settingsStore.settings.googleSelectedCalendarIDs.contains(gcal.id) },
                                set: { selected in
                                    if selected {
                                        coordinator.settingsStore.settings.googleSelectedCalendarIDs.append(gcal.id)
                                    } else {
                                        coordinator.settingsStore.settings.googleSelectedCalendarIDs.removeAll { $0 == gcal.id }
                                    }
                                    Task { await coordinator.syncCalendarAndReminders() }
                                }
                            ))
                        }
                    }
                }

                if let err = coordinator.googleCalendar.lastError {
                    Text(err).font(.system(size: 11)).foregroundStyle(.orange)
                } else if let syncFeedback {
                    Text(syncFeedback).font(.system(size: 11)).foregroundStyle(.mint)
                }

                HStack {
                    Button("Sync All Calendars Now") {
                        Task {
                            await coordinator.syncCalendarAndReminders()
                            syncFeedback = "Merged total: \(coordinator.allUpcomingEvents.count) event(s)."
                        }
                    }
                    Spacer()
                    Text("\(coordinator.allUpcomingEvents.count) merged upcoming")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            Section("Overlay Timing & Spotlight") {
                Toggle("Move pet to center of screen for updates & reminders", isOn: Binding(
                    get: { coordinator.settingsStore.settings.centerOnAlert },
                    set: { coordinator.settingsStore.settings.centerOnAlert = $0 }
                ))
                Toggle("Stay visible until I acknowledge (no auto-dismiss)", isOn: Binding(
                    get: { coordinator.settingsStore.settings.requireAcknowledgement },
                    set: { coordinator.settingsStore.settings.requireAcknowledgement = $0 }
                ))
                Stepper("First event alert: \(coordinator.settingsStore.settings.eventLeadMinutesPrimary) min before", value: Binding(
                    get: { coordinator.settingsStore.settings.eventLeadMinutesPrimary },
                    set: { coordinator.settingsStore.settings.eventLeadMinutesPrimary = $0 }
                ), in: 5...60, step: 5)
                Stepper("Final event alert: \(coordinator.settingsStore.settings.eventLeadMinutesSecondary) min before", value: Binding(
                    get: { coordinator.settingsStore.settings.eventLeadMinutesSecondary },
                    set: { coordinator.settingsStore.settings.eventLeadMinutesSecondary = $0 }
                ), in: 1...15)
                if !coordinator.settingsStore.settings.requireAcknowledgement {
                    Stepper("Overlay auto-dismiss: \(Int(coordinator.settingsStore.settings.overlayDurationSeconds)) sec", value: Binding(
                        get: { Int(coordinator.settingsStore.settings.overlayDurationSeconds) },
                        set: { coordinator.settingsStore.settings.overlayDurationSeconds = Double($0) }
                    ), in: 10...90, step: 5)
                }
                Toggle("Show high-priority reminder badge on pet", isOn: Binding(
                    get: { coordinator.settingsStore.settings.pinHighPriorityRemindersBadge },
                    set: {
                        coordinator.settingsStore.settings.pinHighPriorityRemindersBadge = $0
                        coordinator.refreshPetAppearance()
                    }
                ))
            }

            if !coordinator.eventKit.availableCalendars.isEmpty {
                Section("Calendars (leave all unchecked to watch all)") {
                    ForEach(coordinator.eventKit.availableCalendars) { cal in
                        Toggle(cal.title, isOn: Binding(
                            get: { coordinator.settingsStore.settings.selectedCalendarIDs.contains(cal.id) },
                            set: { selected in
                                if selected {
                                    coordinator.settingsStore.settings.selectedCalendarIDs.append(cal.id)
                                } else {
                                    coordinator.settingsStore.settings.selectedCalendarIDs.removeAll { $0 == cal.id }
                                }
                                Task { await coordinator.syncCalendarAndReminders() }
                            }
                        ))
                    }
                }
            }

            if !coordinator.eventKit.availableReminderLists.isEmpty {
                Section("Reminder Lists (leave all unchecked to watch all)") {
                    ForEach(coordinator.eventKit.availableReminderLists) { list in
                        Toggle(list.title, isOn: Binding(
                            get: { coordinator.settingsStore.settings.selectedReminderListIDs.contains(list.id) },
                            set: { selected in
                                if selected {
                                    coordinator.settingsStore.settings.selectedReminderListIDs.append(list.id)
                                } else {
                                    coordinator.settingsStore.settings.selectedReminderListIDs.removeAll { $0 == list.id }
                                }
                                Task { await coordinator.syncCalendarAndReminders() }
                            }
                        ))
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
        .onAppear {
            if googleICSDraft.isEmpty {
                googleICSDraft = coordinator.googleCalendar.savedICSURLs().joined(separator: "\n")
            }
        }
    }
}

private struct AdvisorSettingsTab: View {
    @Bindable var coordinator: AppCoordinator
    @State private var geminiKey = KeychainHelper.readAPIKey(account: AppCoordinator.geminiAPIKeyAccount) ?? ""
    @State private var apiKey = KeychainHelper.readAPIKey() ?? ""
    @State private var keySavedMessage: String?

    var body: some View {
        Form {
            Section("Suggestion Frequency & Tone") {
                Toggle("Enable Productivity Suggestions", isOn: Binding(
                    get: { coordinator.settingsStore.settings.suggestionsEnabled },
                    set: { coordinator.settingsStore.settings.suggestionsEnabled = $0 }
                ))
                Picker("Tone", selection: Binding(
                    get: { coordinator.settingsStore.settings.advisorTone },
                    set: { coordinator.settingsStore.settings.advisorTone = $0 }
                )) {
                    ForEach(AdvisorTone.allCases) { tone in
                        Text(tone.displayName).tag(tone)
                    }
                }
                Stepper("Global cooldown: \(coordinator.settingsStore.settings.suggestionCooldownMinutes) min", value: Binding(
                    get: { coordinator.settingsStore.settings.suggestionCooldownMinutes },
                    set: { coordinator.settingsStore.settings.suggestionCooldownMinutes = $0 }
                ), in: 15...180, step: 15)
                Stepper("Distraction nudge after: \(coordinator.settingsStore.settings.distractionThresholdMinutes) min", value: Binding(
                    get: { coordinator.settingsStore.settings.distractionThresholdMinutes },
                    set: { coordinator.settingsStore.settings.distractionThresholdMinutes = $0 }
                ), in: 15...120, step: 5)
                Stepper("Break reminder after: \(coordinator.settingsStore.settings.breakReminderMinutes) min", value: Binding(
                    get: { coordinator.settingsStore.settings.breakReminderMinutes },
                    set: { coordinator.settingsStore.settings.breakReminderMinutes = $0 }
                ), in: 30...180, step: 15)
            }

            Section("AI Provider (Privacy-Safe Aggregated Summaries Only)") {
                Picker("Provider", selection: Binding(
                    get: { coordinator.settingsStore.settings.advisorProvider },
                    set: { coordinator.settingsStore.settings.advisorProvider = $0 }
                )) {
                    ForEach(AdvisorProviderType.allCases) { p in
                        Text(p.displayName).tag(p)
                    }
                }

                if coordinator.settingsStore.settings.advisorProvider == .gemini {
                    TextField("Gemini Model", text: Binding(
                        get: { coordinator.settingsStore.settings.geminiModel },
                        set: { coordinator.settingsStore.settings.geminiModel = $0 }
                    ))
                    SecureField("Gemini API Key (stored in macOS Keychain)", text: $geminiKey)
                    HStack {
                        Button("Save Gemini Key to Keychain") {
                            let ok = KeychainHelper.saveAPIKey(geminiKey, account: AppCoordinator.geminiAPIKeyAccount)
                            keySavedMessage = ok ? "Gemini key saved securely in Keychain." : "Failed to save key."
                        }
                        Button("Test Live Tip") {
                            coordinator.previewLiveAISuggestion()
                        }
                        if let keySavedMessage {
                            Text(keySavedMessage).font(.system(size: 11)).foregroundStyle(.mint)
                        }
                    }
                    Text("Sends only anonymized app-category counts to Google Gemini API (never raw window titles).")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                } else if coordinator.settingsStore.settings.advisorProvider == .openAICompatible {
                    TextField("Base URL", text: Binding(
                        get: { coordinator.settingsStore.settings.llmBaseURL },
                        set: { coordinator.settingsStore.settings.llmBaseURL = $0 }
                    ))
                    TextField("Model", text: Binding(
                        get: { coordinator.settingsStore.settings.llmModel },
                        set: { coordinator.settingsStore.settings.llmModel = $0 }
                    ))
                    SecureField("API Key (stored in macOS Keychain)", text: $apiKey)
                    HStack {
                        Button("Save Key to Keychain") {
                            let ok = KeychainHelper.saveAPIKey(apiKey)
                            keySavedMessage = ok ? "Saved securely in Keychain." : "Failed to save key."
                        }
                        if let keySavedMessage {
                            Text(keySavedMessage).font(.system(size: 11)).foregroundStyle(.mint)
                        }
                    }
                } else if coordinator.settingsStore.settings.advisorProvider == .ollama {
                    TextField("Ollama Base URL", text: Binding(
                        get: { coordinator.settingsStore.settings.ollamaBaseURL },
                        set: { coordinator.settingsStore.settings.ollamaBaseURL = $0 }
                    ))
                    TextField("Ollama Model", text: Binding(
                        get: { coordinator.settingsStore.settings.ollamaModel },
                        set: { coordinator.settingsStore.settings.ollamaModel = $0 }
                    ))
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }
}

private struct AboutSettingsTab: View {
    @Bindable var coordinator: AppCoordinator

    var body: some View {
        let stats = coordinator.storage.feedbackStats()
        Form {
            Section("ZeRwN Desktop Pet") {
                LabeledContent("Version", value: "1.0.0")
                LabeledContent("Pet Name", value: coordinator.settingsStore.settings.petName)
                LabeledContent("Data Directory", value: coordinator.storage.baseDirectory.path)
            }
            Section("Diagnostics") {
                LabeledContent("Logged Sessions", value: "\(coordinator.storage.allSessions().count)")
                LabeledContent("Helpful / Less Often", value: "\(stats.helpfulCount) / \(stats.notHelpfulCount)")
                LabeledContent("Cooldown Multiplier", value: String(format: "%.2fx", stats.cooldownMultiplier))
                LabeledContent("Apple Events Synced", value: "\(coordinator.eventKit.upcomingEvents.count)")
                LabeledContent("Google Events Synced", value: "\(coordinator.googleCalendar.events.count)")
                LabeledContent("Merged Events Total", value: "\(coordinator.allUpcomingEvents.count)")
                LabeledContent("Open Reminders", value: "\(coordinator.eventKit.openReminders.count)")
                LabeledContent("AI Provider", value: coordinator.settingsStore.settings.advisorProvider == .gemini ? "Gemini (\(coordinator.settingsStore.settings.geminiModel))" : coordinator.settingsStore.settings.advisorProvider.displayName)
                HStack {
                    Button("Preview Reminder Overlay") { coordinator.triggerTestReminderOverlay() }
                    Button("Preview Productivity Tip") { coordinator.triggerTestSuggestionOverlay() }
                    Button("Re-run Onboarding") { coordinator.openOnboardingWindow?() }
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }
}
