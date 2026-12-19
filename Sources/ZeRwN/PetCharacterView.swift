import SwiftUI
import ZeRwNCore

public struct PetCharacterView: View {
    public let style: PetStyle
    public let state: PetState
    public let petName: String
    public let facingRight: Bool
    public let scale: Double
    public let animationsEnabled: Bool
    public let pinnedBadgeCount: Int
    public let queuedAlertCount: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @State private var blinkClosed = false

    public init(
        style: PetStyle,
        state: PetState,
        petName: String,
        facingRight: Bool = true,
        scale: Double = 1.0,
        animationsEnabled: Bool = true,
        pinnedBadgeCount: Int = 0,
        queuedAlertCount: Int = 0
    ) {
        self.style = style
        self.state = state
        self.petName = petName
        self.facingRight = facingRight
        self.scale = scale
        self.animationsEnabled = animationsEnabled
        self.pinnedBadgeCount = pinnedBadgeCount
        self.queuedAlertCount = queuedAlertCount
    }

    private var shouldAnimate: Bool {
        animationsEnabled && !reduceMotion
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: shouldAnimate ? (1.0 / 30.0) : 1.0, paused: !shouldAnimate)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let bob = computeBob(t: t)
            let tilt = computeTilt(t: t)
            let tailWag = shouldAnimate ? sin(t * (state == .celebrating ? 10 : 3.2)) * (state == .celebrating ? 18 : 9) : 0
            let isBlinking = shouldAnimate && state != .sleeping && (fmod(t, 4.2) > 4.02)

            ZStack {
                // Soft ambient shadow / halo
                Ellipse()
                    .fill(haloColor.opacity(isHovered ? 0.34 : 0.22))
                    .frame(width: 56 * scale, height: 14 * scale)
                    .blur(radius: 6 * scale)
                    .offset(y: 34 * scale)

                // Alert pulse ring
                if state == .alerting && shouldAnimate {
                    let pulse = fmod(t, 1.4) / 1.4
                    Circle()
                        .stroke(Color.cyan.opacity(1.0 - pulse), lineWidth: 2.5 * scale)
                        .frame(width: (68 + pulse * 36) * scale, height: (68 + pulse * 36) * scale)
                        .offset(y: 2 * scale)
                }

                // Pet body character
                Group {
                    switch style {
                    case .cyberCat:
                        cyberCatBody(tailWag: tailWag, isBlinking: isBlinking)
                    case .neonBot:
                        neonBotBody(t: t, isBlinking: isBlinking)
                    case .spiritFox:
                        spiritFoxBody(tailWag: tailWag, isBlinking: isBlinking)
                    }
                }
                .scaleEffect(x: (facingRight ? 1 : -1) * scale, y: scale)
                .rotationEffect(.degrees(tilt))
                .offset(y: bob * scale)
                .opacity(state == .doNotDisturb ? 0.78 : 1.0)
                .shadow(color: .black.opacity(0.35), radius: 6, x: 0, y: 4)

                // State particles
                if state == .sleeping {
                    sleepingParticles(t: t)
                } else if state == .celebrating {
                    celebrationParticles(t: t)
                } else if state == .thinking {
                    thinkingParticles(t: t)
                } else if state == .doNotDisturb {
                    Image(systemName: "moon.fill")
                        .font(.system(size: 13 * scale, weight: .bold))
                        .foregroundStyle(Color.indigo.opacity(0.95))
                        .padding(5 * scale)
                        .background(Circle().fill(Color(red: 0.08, green: 0.09, blue: 0.16).opacity(0.9)))
                        .offset(x: 26 * scale, y: -24 * scale)
                }

                // Pinned high-priority reminder badge or alert count badge
                if pinnedBadgeCount > 0 || queuedAlertCount > 0 {
                    let count = queuedAlertCount > 0 ? queuedAlertCount : pinnedBadgeCount
                    let isAlert = queuedAlertCount > 0
                    Text("\(min(count, 99))")
                        .font(.system(size: 10.5 * scale, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(minWidth: 19 * scale, minHeight: 19 * scale)
                        .padding(.horizontal, count > 9 ? 3 * scale : 0)
                        .background(
                            Capsule()
                                .fill(isAlert ? Color(red: 0.98, green: 0.32, blue: 0.42) : Color(red: 0.96, green: 0.58, blue: 0.12))
                                .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                        )
                        .overlay(Capsule().stroke(Color.white.opacity(0.85), lineWidth: 1.2))
                        .offset(x: 26 * scale, y: -24 * scale)
                }

                // Subtle hover name pill
                if isHovered && state != .sleeping {
                    Text(petName)
                        .font(.system(size: 10 * scale, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7 * scale)
                        .padding(.vertical, 2 * scale)
                        .background(Capsule().fill(Color.black.opacity(0.72)))
                        .offset(y: 44 * scale)
                        .transition(.opacity)
                }
            }
            .frame(width: 112 * scale, height: 112 * scale)
            .contentShape(Rectangle())
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.15)) {
                    isHovered = hovering
                }
            }
        }
        .accessibilityLabel("\(petName), \(state.displayName)")
    }

    private var haloColor: Color {
        switch state {
        case .alerting: return .cyan
        case .celebrating: return .mint
        case .thinking: return .purple
        case .sleeping: return .indigo
        case .doNotDisturb: return .indigo
        case .idle, .walking: return Color(red: 0.18, green: 0.85, blue: 0.96)
        }
    }

    private var accentColor: Color {
        switch state {
        case .alerting: return Color(red: 1.0, green: 0.72, blue: 0.25)
        case .celebrating: return Color(red: 0.30, green: 0.98, blue: 0.72)
        case .thinking: return Color(red: 0.76, green: 0.56, blue: 1.0)
        case .sleeping, .doNotDisturb: return Color(red: 0.58, green: 0.66, blue: 0.98)
        case .idle, .walking: return Color(red: 0.22, green: 0.92, blue: 1.0)
        }
    }

    private func computeBob(t: TimeInterval) -> CGFloat {
        guard shouldAnimate else { return 0 }
        switch state {
        case .walking: return -abs(sin(t * 9.0)) * 7.5
        case .celebrating: return -abs(sin(t * 8.0)) * 12.0
        case .alerting: return -abs(sin(t * 6.5)) * 8.0
        case .sleeping: return sin(t * 1.3) * 1.8 + 7
        case .thinking: return sin(t * 2.2) * 3.0
        case .doNotDisturb: return sin(t * 1.5) * 1.5
        case .idle: return sin(t * 2.6) * 2.8
        }
    }

    private func computeTilt(t: TimeInterval) -> Double {
        guard shouldAnimate else { return 0 }
        switch state {
        case .walking: return sin(t * 9.0) * 5.0
        case .thinking: return 6.0 + sin(t * 2.0) * 3.0
        case .celebrating: return sin(t * 7.5) * 8.0
        case .alerting: return sin(t * 10.0) * 4.0
        default: return 0
        }
    }

    // MARK: - Style 1: Cyber Cat

    @ViewBuilder
    private func cyberCatBody(tailWag: Double, isBlinking: Bool) -> some View {
        ZStack {
            // Tail
            Capsule()
                .fill(LinearGradient(colors: [Color(red: 0.14, green: 0.16, blue: 0.27), accentColor.opacity(0.85)], startPoint: .bottom, endPoint: .top))
                .frame(width: 9, height: 28)
                .offset(x: -22, y: 10)
                .rotationEffect(.degrees(-28 + tailWag), anchor: .bottom)

            // Body
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color(red: 0.17, green: 0.19, blue: 0.30), Color(red: 0.08, green: 0.10, blue: 0.18)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
                .frame(width: 52, height: 38)
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(accentColor.opacity(0.45), lineWidth: 1.4)
                )
                .offset(y: 15)

            // Belly glow patch
            Capsule()
                .fill(accentColor.opacity(0.18))
                .frame(width: 24, height: 15)
                .offset(x: 4, y: 19)

            // Collar
            Capsule()
                .fill(accentColor.opacity(0.9))
                .frame(width: 34, height: 4.5)
                .offset(y: 4)

            // Paws
            HStack(spacing: 16) {
                Circle().fill(Color(red: 0.16, green: 0.18, blue: 0.28)).frame(width: 12, height: 9)
                Circle().fill(Color(red: 0.16, green: 0.18, blue: 0.28)).frame(width: 12, height: 9)
            }
            .offset(x: 3, y: 31)

            // Ears
            CatEarShape()
                .fill(Color(red: 0.14, green: 0.16, blue: 0.27))
                .frame(width: 16, height: 18)
                .overlay(CatEarShape().fill(accentColor.opacity(0.75)).scaleEffect(0.5).offset(y: 2))
                .rotationEffect(.degrees(-14))
                .offset(x: -16, y: -26)

            CatEarShape()
                .fill(Color(red: 0.14, green: 0.16, blue: 0.27))
                .frame(width: 16, height: 18)
                .overlay(CatEarShape().fill(accentColor.opacity(0.75)).scaleEffect(0.5).offset(y: 2))
                .rotationEffect(.degrees(14))
                .offset(x: 16, y: -26)

            // Head
            RoundedRectangle(cornerRadius: 21, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color(red: 0.21, green: 0.24, blue: 0.36), Color(red: 0.10, green: 0.12, blue: 0.21)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
                .frame(width: 50, height: 40)
                .overlay(
                    RoundedRectangle(cornerRadius: 21, style: .continuous)
                        .stroke(accentColor.opacity(0.55), lineWidth: 1.5)
                )
                .offset(y: -11)

            // Face visor
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(red: 0.04, green: 0.06, blue: 0.12))
                .frame(width: 36, height: 19)
                .offset(x: 3, y: -11)

            // Eyes
            HStack(spacing: 10) {
                petEye(isBlinking: isBlinking)
                petEye(isBlinking: isBlinking)
            }
            .offset(x: 4, y: -12)

            // Tiny smiling mouth
            if state == .celebrating {
                ArcMouth()
                    .stroke(accentColor, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                    .frame(width: 10, height: 5)
                    .offset(x: 4, y: -5)
            }
        }
    }

    // MARK: - Style 2: Holo Bot

    @ViewBuilder
    private func neonBotBody(t: TimeInterval, isBlinking: Bool) -> some View {
        ZStack {
            // Antenna
            Capsule()
                .fill(Color(red: 0.65, green: 0.72, blue: 0.85))
                .frame(width: 3, height: 14)
                .offset(y: -34)
            Circle()
                .fill(accentColor)
                .frame(width: 9, height: 9)
                .shadow(color: accentColor, radius: 5)
                .offset(y: -41)

            // Hover thruster ring
            Ellipse()
                .fill(accentColor.opacity(0.6 + 0.3 * sin(t * 8)))
                .frame(width: 24, height: 7)
                .blur(radius: 2)
                .offset(y: 28)

            // Floating side fins
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(red: 0.20, green: 0.24, blue: 0.38))
                .frame(width: 9, height: 22)
                .offset(x: -29, y: 2)
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(red: 0.20, green: 0.24, blue: 0.38))
                .frame(width: 9, height: 22)
                .offset(x: 29, y: 2)

            // Main chassis
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color(red: 0.26, green: 0.30, blue: 0.44), Color(red: 0.11, green: 0.13, blue: 0.22)],
                    startPoint: .top,
                    endPoint: .bottom
                ))
                .frame(width: 52, height: 50)
                .overlay(
                    RoundedRectangle(cornerRadius: 19, style: .continuous)
                        .stroke(accentColor.opacity(0.65), lineWidth: 1.6)
                )
                .offset(y: -2)

            // Screen visor
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(red: 0.03, green: 0.05, blue: 0.11))
                .frame(width: 40, height: 24)
                .offset(y: -7)

            // Eyes
            HStack(spacing: 11) {
                petEye(isBlinking: isBlinking)
                petEye(isBlinking: isBlinking)
            }
            .offset(x: 1, y: -7)

            // Chest indicator bar
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { idx in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(accentColor.opacity(idx == Int(t * 2) % 3 ? 0.95 : 0.3))
                        .frame(width: 7, height: 3.5)
                }
            }
            .offset(y: 13)
        }
    }

    // MARK: - Style 3: Spirit Fox

    @ViewBuilder
    private func spiritFoxBody(tailWag: Double, isBlinking: Bool) -> some View {
        ZStack {
            // Fluffy glowing tail
            Ellipse()
                .fill(LinearGradient(
                    colors: [Color(red: 1.0, green: 0.56, blue: 0.28), Color(red: 1.0, green: 0.93, blue: 0.85)],
                    startPoint: .bottom,
                    endPoint: .top
                ))
                .frame(width: 18, height: 36)
                .offset(x: -23, y: 8)
                .rotationEffect(.degrees(-32 + tailWag), anchor: .bottom)

            // Body
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color(red: 0.98, green: 0.50, blue: 0.24), Color(red: 0.78, green: 0.28, blue: 0.18)],
                    startPoint: .top,
                    endPoint: .bottom
                ))
                .frame(width: 48, height: 38)
                .offset(y: 14)

            // Cream chest fluff
            Ellipse()
                .fill(Color(red: 1.0, green: 0.94, blue: 0.86))
                .frame(width: 24, height: 22)
                .offset(x: 4, y: 15)

            // Big pointed ears
            CatEarShape()
                .fill(Color(red: 0.96, green: 0.45, blue: 0.20))
                .frame(width: 18, height: 24)
                .overlay(CatEarShape().fill(Color(red: 1.0, green: 0.90, blue: 0.82)).scaleEffect(0.5).offset(y: 3))
                .rotationEffect(.degrees(-16))
                .offset(x: -16, y: -27)
            CatEarShape()
                .fill(Color(red: 0.96, green: 0.45, blue: 0.20))
                .frame(width: 18, height: 24)
                .overlay(CatEarShape().fill(Color(red: 1.0, green: 0.90, blue: 0.82)).scaleEffect(0.5).offset(y: 3))
                .rotationEffect(.degrees(16))
                .offset(x: 16, y: -27)

            // Head
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color(red: 1.0, green: 0.58, blue: 0.30), Color(red: 0.88, green: 0.34, blue: 0.20)],
                    startPoint: .top,
                    endPoint: .bottom
                ))
                .frame(width: 50, height: 38)
                .offset(y: -11)

            // Cream cheeks
            Ellipse()
                .fill(Color(red: 1.0, green: 0.95, blue: 0.88))
                .frame(width: 44, height: 18)
                .offset(x: 1, y: -3)

            // Eyes
            HStack(spacing: 12) {
                foxEye(isBlinking: isBlinking)
                foxEye(isBlinking: isBlinking)
            }
            .offset(x: 4, y: -12)

            // Cute dark nose
            Circle()
                .fill(Color(red: 0.14, green: 0.10, blue: 0.12))
                .frame(width: 6, height: 5)
                .offset(x: 6, y: -5)
        }
    }

    @ViewBuilder
    private func petEye(isBlinking: Bool) -> some View {
        if state == .sleeping || isBlinking {
            Capsule()
                .fill(accentColor)
                .frame(width: 8.5, height: 2.2)
        } else if state == .celebrating {
            ArcMouth()
                .stroke(accentColor, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                .frame(width: 9, height: 5)
                .rotationEffect(.degrees(180))
        } else {
            RoundedRectangle(cornerRadius: 4)
                .fill(accentColor)
                .frame(width: 7.5, height: state == .alerting ? 10 : 8.5)
                .shadow(color: accentColor.opacity(0.85), radius: 3)
        }
    }

    @ViewBuilder
    private func foxEye(isBlinking: Bool) -> some View {
        if state == .sleeping || isBlinking {
            Capsule()
                .fill(Color(red: 0.16, green: 0.11, blue: 0.13))
                .frame(width: 8, height: 2.2)
        } else {
            Circle()
                .fill(Color(red: 0.14, green: 0.10, blue: 0.14))
                .frame(width: 7.5, height: 7.5)
                .overlay(Circle().fill(.white).frame(width: 2.5, height: 2.5).offset(x: 1.5, y: -1.5))
        }
    }

    // MARK: - Particles

    @ViewBuilder
    private func sleepingParticles(t: TimeInterval) -> some View {
        let phase = shouldAnimate ? fmod(t * 0.65, 1.0) : 0.4
        ForEach(0..<3, id: \.self) { i in
            let p = fmod(phase + Double(i) * 0.33, 1.0)
            Text("Z")
                .font(.system(size: (10 + p * 6) * scale, weight: .bold, design: .rounded))
                .foregroundStyle(Color.indigo.opacity(1.0 - p))
                .offset(x: (16 + p * 18) * scale, y: (-18 - p * 26) * scale)
        }
    }

    @ViewBuilder
    private func celebrationParticles(t: TimeInterval) -> some View {
        let colors: [Color] = [.mint, .yellow, .cyan, .pink]
        ForEach(0..<4, id: \.self) { i in
            let p = shouldAnimate ? fmod(t * 1.1 + Double(i) * 0.25, 1.0) : 0.5
            let angle = Double(i) * (.pi / 2.2) + 0.3
            Image(systemName: "sparkle")
                .font(.system(size: 11 * scale, weight: .bold))
                .foregroundStyle(colors[i % colors.count].opacity(1.0 - p))
                .offset(
                    x: cos(angle) * (18 + p * 24) * scale,
                    y: (-20 - p * 26) * scale
                )
        }
    }

    @ViewBuilder
    private func thinkingParticles(t: TimeInterval) -> some View {
        ForEach(0..<3, id: \.self) { i in
            let active = shouldAnimate ? Int(t * 3) % 3 == i : i == 1
            Circle()
                .fill(Color.purple.opacity(active ? 0.95 : 0.4))
                .frame(width: (active ? 7 : 5) * scale, height: (active ? 7 : 5) * scale)
                .offset(x: (18 + Double(i) * 9) * scale, y: (-34 - Double(i) * 2) * scale)
        }
    }
}

private struct CatEarShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct ArcMouth: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.midX, y: rect.maxY)
        )
        return path
    }
}
