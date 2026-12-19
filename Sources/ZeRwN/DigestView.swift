import SwiftUI
import ZeRwNCore

public struct DigestView: View {
    let coordinator: AppCoordinator
    @State private var selectedRange: DigestRange = .today

    enum DigestRange: String, CaseIterable, Identifiable {
        case today = "Today"
        case week = "Last 7 Days"
        var id: String { rawValue }
    }

    private var digest: DigestSummary {
        let now = Date()
        let start: Date
        switch selectedRange {
        case .today:
            start = Calendar.current.startOfDay(for: now)
        case .week:
            start = Calendar.current.date(byAdding: .day, value: -6, to: Calendar.current.startOfDay(for: now)) ?? now.addingTimeInterval(-7 * 86_400)
        }
        let sessions = coordinator.storage.sessions(since: start)
        return DailyDigestBuilder.build(sessions: sessions, periodLabel: selectedRange.rawValue, since: start, until: now)
    }

    public init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(coordinator.settingsStore.settings.petName) Productivity Digest")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                        Text("100% locally computed on your Mac • zero raw window titles stored")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("Range", selection: $selectedRange) {
                        ForEach(DigestRange.allCases) { range in
                            Text(range.rawValue).tag(range)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 200)
                }

                // KPI Row
                HStack(spacing: 12) {
                    metricCard(title: "Focus Score", value: "\(digest.focusScore)", subtitle: "out of 100", color: .cyan)
                    metricCard(title: "Active Time", value: DailyDigestBuilder.formatDuration(digest.totalActiveSeconds), subtitle: selectedRange.rawValue, color: .blue)
                    metricCard(title: "Longest Focus", value: DailyDigestBuilder.formatDuration(digest.longestFocusBlockSeconds), subtitle: "deep work block", color: .mint)
                    metricCard(title: "App Switches", value: "\(digest.contextSwitchCount)", subtitle: "context shifts", color: .purple)
                }

                // Category breakdown
                VStack(alignment: .leading, spacing: 10) {
                    Text("Time by Category")
                        .font(.system(size: 14, weight: .semibold))

                    if digest.totalActiveSeconds < 1 {
                        Text("No activity logged yet for this period. Keep ZeRwN running in the background!")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(ActivityCategory.allCases) { cat in
                            let seconds = digest.categorySeconds[cat] ?? 0
                            let fraction = digest.totalActiveSeconds > 0 ? seconds / digest.totalActiveSeconds : 0
                            if seconds > 0 {
                                HStack(spacing: 10) {
                                    Text(cat.displayName)
                                        .font(.system(size: 12, weight: .medium))
                                        .frame(width: 110, alignment: .leading)
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color.primary.opacity(0.08))
                                            Capsule()
                                                .fill(categoryColor(cat))
                                                .frame(width: max(6, geo.size.width * fraction))
                                        }
                                    }
                                    .frame(height: 10)
                                    Text(DailyDigestBuilder.formatDuration(seconds))
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 58, alignment: .trailing)
                                }
                            }
                        }
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))

                // Top apps + Takeaways
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Top Apps")
                            .font(.system(size: 14, weight: .semibold))
                        if digest.topApps.isEmpty {
                            Text("Waiting for sessions…")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(digest.topApps) { entry in
                                HStack {
                                    Circle()
                                        .fill(categoryColor(entry.category))
                                        .frame(width: 7, height: 7)
                                    Text(entry.appName)
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)
                                    Spacer()
                                    Text(DailyDigestBuilder.formatDuration(entry.duration))
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("3 Takeaways")
                            .font(.system(size: 14, weight: .semibold))
                        ForEach(Array(digest.takeaways.enumerated()), id: \.offset) { idx, item in
                            HStack(alignment: .top, spacing: 8) {
                                Text("\(idx + 1)")
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .frame(width: 18, height: 18)
                                    .background(Circle().fill(Color.purple))
                                Text(item)
                                    .font(.system(size: 12))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.purple.opacity(0.08)))
                }
            }
            .padding(20)
        }
        .frame(minWidth: 620, minHeight: 460)
    }

    private func metricCard(title: String, value: String, subtitle: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundStyle(color)
            Text(subtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.045)))
    }

    private func categoryColor(_ category: ActivityCategory) -> Color {
        switch category {
        case .deepWork: return .cyan
        case .communication: return .purple
        case .browsing: return .blue
        case .entertainment: return Color(red: 0.98, green: 0.44, blue: 0.52)
        case .neutral: return .gray
        }
    }
}
