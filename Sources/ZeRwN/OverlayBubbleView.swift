import SwiftUI
import ZeRwNCore

public struct OverlayBubbleView: View {
    public let alert: OverlayAlert
    public let petName: String
    public let queueCount: Int
    public let isAbovePet: Bool
    public let tailOffsetX: CGFloat
    public let onJoinMeeting: (URL) -> Void
    public let onCompleteReminder: (ReminderItem) -> Void
    public let onSnooze: (OverlayAlert, TimeInterval) -> Void
    public let onDismiss: (OverlayAlert) -> Void
    public let onFeedback: (ProductivitySuggestion, SuggestionFeedback) -> Void

    public init(
        alert: OverlayAlert,
        petName: String,
        queueCount: Int,
        isAbovePet: Bool,
        tailOffsetX: CGFloat,
        onJoinMeeting: @escaping (URL) -> Void,
        onCompleteReminder: @escaping (ReminderItem) -> Void,
        onSnooze: @escaping (OverlayAlert, TimeInterval) -> Void,
        onDismiss: @escaping (OverlayAlert) -> Void,
        onFeedback: @escaping (ProductivitySuggestion, SuggestionFeedback) -> Void
    ) {
        self.alert = alert
        self.petName = petName
        self.queueCount = queueCount
        self.isAbovePet = isAbovePet
        self.tailOffsetX = tailOffsetX
        self.onJoinMeeting = onJoinMeeting
        self.onCompleteReminder = onCompleteReminder
        self.onSnooze = onSnooze
        self.onDismiss = onDismiss
        self.onFeedback = onFeedback
    }

    public var body: some View {
        VStack(spacing: 0) {
            if !isAbovePet {
                bubbleTail(pointingUp: true)
                    .offset(x: tailOffsetX)
            }

            cardContent
                .padding(14)
                .frame(width: 296, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color(red: 0.07, green: 0.09, blue: 0.14).opacity(0.68))
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(borderColor.opacity(0.75), lineWidth: 1.2)
                )
                .shadow(color: .black.opacity(0.32), radius: 14, x: 0, y: 6)

            if isAbovePet {
                bubbleTail(pointingUp: false)
                    .offset(x: tailOffsetX)
            }
        }
        .padding(8)
    }

    @ViewBuilder
    private var cardContent: some View {
        switch alert.kind {
        case .calendarEvent(let event, let leadMinutes):
            calendarCard(event: event, leadMinutes: leadMinutes)
        case .reminder(let reminder):
            reminderCard(reminder: reminder)
        case .suggestion(let suggestion):
            suggestionCard(suggestion: suggestion)
        case .statusMessage(let text):
            statusCard(text: text)
        }
    }

    private func calendarCard(event: CalendarEventItem, leadMinutes: Int) -> some View {
        let minsLeft = Int(ceil(event.startDate.timeIntervalSinceNow / 60))
        let countdownText = minsLeft <= 0 ? "Starting now" : "In \(minsLeft) min"
        let isUrgent = leadMinutes <= 2 || minsLeft <= 2

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(isUrgent ? Color.orange : Color.cyan)
                Text(countdownText.uppercased())
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(isUrgent ? Color.orange : Color.cyan)
                Spacer()
                if queueCount > 1 {
                    Text("1/\(queueCount)")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                closeButton
            }

            Text(event.title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(2)

            HStack(spacing: 6) {
                Text(event.source.displayName)
                    .font(.system(size: 9.5, weight: .bold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(event.source == .google ? Color.blue.opacity(0.32) : Color.cyan.opacity(0.24)))
                    .foregroundStyle(.white.opacity(0.92))
                Text(event.calendarTitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
                Text("•")
                    .foregroundStyle(.white.opacity(0.35))
                Text(event.startDate.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
            }

            HStack(spacing: 8) {
                if let meeting = event.meetingInfo {
                    Button {
                        onJoinMeeting(meeting.url)
                    } label: {
                        Label("Join \(meeting.providerName)", systemImage: "video.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(isUrgent ? .orange : .cyan)
                    .controlSize(.small)
                }

                Menu("Snooze") {
                    Button("5 min") { onSnooze(alert, 5 * 60) }
                    Button("10 min") { onSnooze(alert, 10 * 60) }
                }
                .menuStyle(.borderlessButton)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))

                Spacer()

                Button("Acknowledge") { onDismiss(alert) }
                    .buttonStyle(.borderedProminent)
                    .tint(isUrgent ? .orange : .cyan)
                    .controlSize(.small)
                    .font(.system(size: 11, weight: .semibold))
            }
        }
    }

    private func reminderCard(reminder: ReminderItem) -> some View {
        let isOverdue = (reminder.dueDate?.timeIntervalSinceNow ?? 0) < -60

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(reminder.isHighPriority ? Color.red : (isOverdue ? Color.orange : Color.mint))
                    .frame(width: 8, height: 8)
                Text(isOverdue ? "OVERDUE REMINDER" : "REMINDER DUE")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(isOverdue ? Color.orange : Color.mint)
                if let label = reminder.priorityLabel {
                    Text(label)
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.red.opacity(0.25)))
                        .foregroundStyle(.red.opacity(0.95))
                }
                Spacer()
                if queueCount > 1 {
                    Text("1/\(queueCount)")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                closeButton
            }

            Text(reminder.title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(2)

            HStack(spacing: 6) {
                Text(reminder.listTitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.65))
                if let due = reminder.dueDate {
                    Text("•")
                        .foregroundStyle(.white.opacity(0.35))
                    Text(due.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(isOverdue ? Color.orange : .white.opacity(0.8))
                }
            }

            HStack(spacing: 8) {
                Button {
                    onCompleteReminder(reminder)
                } label: {
                    Label("Done", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.mint)
                .controlSize(.small)

                Menu("Snooze") {
                    Button("10 min") { onSnooze(alert, 10 * 60) }
                    Button("30 min") { onSnooze(alert, 30 * 60) }
                    Button("1 hour") { onSnooze(alert, 60 * 60) }
                }
                .menuStyle(.borderlessButton)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))

                Spacer()

                Button("Acknowledge") { onDismiss(alert) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
    }

    private func suggestionCard(suggestion: ProductivitySuggestion) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: suggestion.ruleKind == .focusCelebration ? "sparkles" : "lightbulb.fill")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(suggestion.ruleKind == .focusCelebration ? Color.mint : Color.purple)
                Text("\(petName.uppercased()) • \(suggestion.title.uppercased())")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                Text(suggestion.source)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                closeButton
            }

            Text(suggestion.message)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.95))
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button {
                    onFeedback(suggestion, .helpful)
                } label: {
                    Image(systemName: "hand.thumbsup.fill")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(suggestion.feedback == .helpful ? .mint : .white.opacity(0.6))
                .help("Helpful — keep this pace")

                Button {
                    onFeedback(suggestion, .notHelpful)
                } label: {
                    Image(systemName: "hand.thumbsdown.fill")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(suggestion.feedback == .notHelpful ? .orange : .white.opacity(0.6))
                .help("Less often")

                Spacer()

                Button("Got it") { onDismiss(alert) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.cyan)
            }
        }
    }

    private func statusCard(text: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundStyle(.cyan)
                Text("\(petName.uppercased()) • UPDATE")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(.cyan)
                Spacer()
                closeButton
            }
            Text(text)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Acknowledge") { onDismiss(alert) }
                    .buttonStyle(.borderedProminent)
                    .tint(.cyan)
                    .controlSize(.small)
                    .font(.system(size: 11, weight: .semibold))
            }
        }
    }

    private var closeButton: some View {
        Button {
            onDismiss(alert)
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.white.opacity(0.55))
                .padding(4)
                .background(Circle().fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
    }

    private var borderColor: Color {
        switch alert.urgency {
        case .overdue: return .red
        case .imminent: return .orange
        case .reminderDue: return .mint
        case .upcoming: return .cyan
        case .suggestion: return .purple
        }
    }

    @ViewBuilder
    private func bubbleTail(pointingUp: Bool) -> some View {
        TriangleTail()
            .fill(Color(red: 0.08, green: 0.10, blue: 0.16).opacity(0.82))
            .frame(width: 18, height: 9)
            .rotationEffect(.degrees(pointingUp ? 0 : 180))
    }
}

private struct TriangleTail: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
