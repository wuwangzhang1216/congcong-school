import SwiftUI

/// One set of illustrations serves the shop and every place the learner meets 聪聪.
enum MascotPose: String, CaseIterable {
    case wave = "Wave", think = "Think", cheer = "Cheer", oops = "Oops"

    init(mood: MascotMood) {
        switch mood {
        case .think: self = .think
        case .sad, .embarrassed: self = .oops
        case .cheer, .proud: self = .cheer
        case .wave, .happy, .surprise: self = .wave
        }
    }

    func artwork(skin: String) -> String {
        // Old saves and saves from newer app versions can contain unknown IDs.
        guard let item = Cosmetics.mascotSkins.first(where: { $0.id == skin }), !item.starter else {
            return "Panda" + rawValue
        }
        return "Panda" + item.id.dropFirst("skin_".count).capitalized + rawValue
    }
}

struct MascotView: View {
    var mood: MascotMood = .happy
    var size: CGFloat = 120
    var reactTo: MascotReaction? = nil
    var reactKey: Int = 0
    /// Explicit skin is for shop previews and never alters the learner's outfit.
    var skin: String? = nil
    var allowsTap: Bool = false
    var onGreeting: (() -> Void)? = nil
    var narrates = false
    var focus: Double? = nil
    /// Deterministic frame for the fitting room and motion review.
    var previewMotion: MascotMotionSample? = nil

    @ObservedObject private var progressStore = ProgressStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var playing: Playback?
    @State private var greeting = 0
    @State private var lastGreeting = 0
    @State private var breathing = false

    private var activeSkin: String { skin ?? progressStore.equippedMascotSkin }
    private var resting: MascotPose { MascotPose(mood: mood) }
    private var animates: Bool { !reduceMotion && scenePhase == .active }

    private struct Trigger: Equatable {
        let skin: String
        let mood: MascotMood
        let reaction: MascotReaction?
        let turn, greeting: Int
        let animates: Bool
    }

    private var trigger: Trigger {
        Trigger(skin: activeSkin, mood: mood, reaction: reactTo, turn: reactKey,
                greeting: greeting, animates: animates)
    }

    private struct Playback {
        let action: MascotAction
        let start: Date
        let trigger: Trigger
    }

    var body: some View {
        Group {
            if let previewMotion {
                character(sample: previewMotion)
            } else if let playing, playing.trigger == trigger {
                TimelineView(.animation(minimumInterval: 1.0 / 60)) { clock in
                    let elapsed = clock.date.timeIntervalSince(playing.start)
                    character(sample: .init(action: playing.action,
                                            progress: min(1, max(0, elapsed / playing.action.seconds))))
                }
            } else {
                character(sample: .init(action: .idle, progress: 0))
            }
        }
        .frame(width: size, height: size)
        .offset(y: animates && breathing ? -size * 0.017 : 0)
        .overlay {
            if allowsTap {
                Button {
                    HapticEngine.shared.tap()
                    SFXEngine.shared.play(.tap)
                    greeting &+= 1
                    onGreeting?()
                } label: {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(StudyPressStyle())
                .accessibilityLabel("和聪聪打招呼")
            }
        }
        .accessibilityHidden(!allowsTap)
        .task(id: animates) {
            guard animates, previewMotion == nil, skin == nil else { breathing = false; return }
            withAnimation(.easeInOut(duration: 2.25).repeatForever(autoreverses: true)) {
                breathing = true
            }
        }
        .task(id: trigger) { await perform() }
    }

    private var staticPose: MascotPose {
        switch reactTo {
        case .wrong: .oops
        case .correct, .levelup: .cheer
        case nil: resting
        }
    }

    private func character(sample: MascotMotionSample) -> some View {
        let still = reduceMotion || scenePhase != .active
        let frame = still ? MascotMotionSample(action: .idle, progress: 0) : sample
        let pose = still ? staticPose : frame.pose(for: resting)
        return ZStack {
            MascotArtwork(skin: activeSkin, pose: pose, sample: frame, side: size, focus: still ? nil : focus)
                .frame(width: size, height: size)
                .overlay {
                    if narrates && !still { MascotSpeech(skin: activeSkin, pose: pose) }
                }
                .shadow(color: Color(hex: 0x052652, opacity: 0.10), radius: size * 0.02, y: size * 0.035)
                .rotationEffect(.degrees(frame.tilt + (still ? 0 : (focus ?? 0) * 3)), anchor: .bottom)
                .animation(still ? nil : .snappy(duration: 0.22), value: focus)
                .offset(y: -size * frame.lift)
            if frame.action == .wrong || frame.action == .correct || frame.action == .levelup {
                MascotEffects(sample: frame)
                    .padding(-size * 0.2)
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }

    /// The view's task owns all timing. A new question, costume, tap, scene
    /// or accessibility setting cancels the current performance immediately.
    @MainActor
    private func perform() async {
        guard previewMotion == nil else { return }
        playing = nil
        let tapped = greeting != lastGreeting
        lastGreeting = greeting
        guard animates else { return }
        let key = trigger
        func play(_ action: MascotAction) async throws {
            try Task.checkCancellation()
            playing = Playback(action: action, start: .now, trigger: key)
            try await Task.sleep(for: .seconds(action.seconds))
            try Task.checkCancellation()
            playing = nil
        }
        do {
            if tapped {
                try await play(.wave)
                try await play(.wink)
            } else if let reactTo {
                try await play(MascotAction(reactTo))
            } else if mood == .think && narrates {
                try await Task.sleep(for: .milliseconds(470))
                try await play(.glance)
            } else if mood == .think && skin != nil {
                try await Task.sleep(for: .milliseconds(750))
                try await play(.blink)
            } else if mood == .wave && (allowsTap || skin != nil) {
                try await Task.sleep(for: .milliseconds(340))
                try await play(.wave)
            }

            guard resting == .wave || resting == .think else { return }
            // Shop tiles blink independently but do not all wave while scrolling.
            var count = 0
            while !Task.isCancelled {
                try await Task.sleep(for: .seconds(Double.random(in: 2.6...5.3)))
                try await play(.blink)
                count += 1
                if resting == .think && count.isMultiple(of: 2) && skin == nil {
                    try await play(.glance)
                }
                if resting == .wave && (allowsTap || mood == .wave) && count.isMultiple(of: 2) {
                    try await Task.sleep(for: .milliseconds(650))
                    try await play(.wave)
                }
            }
        } catch { /* SwiftUI cancelled this performance. */ }
    }
}

/// Emit particles on short, independent trajectories around the character.
/// The feedback text and answer controls stay stationary.
private struct MascotEffects: View {
    let sample: MascotMotionSample

    var body: some View {
        Canvas { context, size in
            let t = sample.progress
            // The outer 20% is overscan for stars and ribbon tips.
            context.translateBy(x: size.width / 7, y: size.height / 7)
            context.scaleBy(x: size.width / 140, y: size.height / 140)
            if sample.action == .wrong {
                context.opacity = min(1, min(t * 6, (1 - t) * 4))
                context.translateBy(x: 88 + 5 * sin(.pi * t), y: 20 + 36 * t * t)
                context.rotate(by: .degrees(12))
                context.scaleBy(x: 0.84, y: 0.84)
                let drop = Path { shape in
                    shape.move(to: CGPoint(x: 0, y: -8))
                    shape.addCurve(to: .init(x: 0, y: 7), control1: .init(x: -2, y: -4), control2: .init(x: -10, y: 7))
                    shape.addCurve(to: .init(x: 0, y: -8), control1: .init(x: 10, y: 7), control2: .init(x: 2, y: -4))
                }
                context.fill(drop, with: .linearGradient(Gradient(colors: [Color(hex: 0x97EAFF), Color(hex: 0x2196F3)]),
                                                         startPoint: .init(x: 0, y: -6), endPoint: .init(x: 0, y: 6)))
                context.fill(Path(ellipseIn: CGRect(x: -3.6, y: -1, width: 2.2, height: 4)), with: .color(.white))
                return
            }

            let confetti = sample.action == .levelup
            let palette: [Color] = [Color(hex: 0xFFBE13), Color(hex: 0x23CBE8), Color(hex: 0xF7699B), Color(hex: 0x6BD537)]
            let count = confetti ? 16 : 6
            for i in 0..<count {
                let phase = (t - 0.06 - Double(i % 3) * 0.052) / 0.8
                guard phase > 0 && phase < 1 else { continue }
                let direction: Double = i.isMultiple(of: 2) ? -1 : 1
                // Fire a fan of individual trajectories, in pairs to either side of the face.
                let lane = Double(i / 2) / Double(count / 2 - 1)
                let drift = 1 - pow(1 - phase, 3)
                let spread = 13 + 39 * sin(.pi * (0.12 + lane * 0.63))
                let x = 50 + direction * (26 + (spread - 26) * drift)
                let y = 30 + lane * 35 - (122 - 100 * lane) * phase + 106 * phase * phase
                var particle = context
                particle.translateBy(x: x, y: y)
                particle.rotate(by: .degrees((confetti ? 240 : 80) * phase * direction))
                particle.opacity = min(1, min(phase * 8, (1 - phase) * 4))
                if confetti && !(i / 2).isMultiple(of: 5) {
                    let strip = Path(roundedRect: CGRect(x: -1.8, y: -4, width: 3.6, height: 8), cornerRadius: 1.4)
                    particle.fill(strip, with: .color(palette[i % palette.count]))
                } else {
                    let r = (i.isMultiple(of: 3) ? 7.8 : 5.6) * sin(.pi * pow(phase, 0.72))
                    let star = Path { path in
                        for j in 0..<10 {
                            let a = Double(j) * .pi / 5
                            let length = j.isMultiple(of: 2) ? r : 0.53 * r
                            let point = CGPoint(x: sin(a) * length, y: -cos(a) * length)
                            if j == 0 { path.move(to: point) } else { path.addLine(to: point) }
                        }
                        path.closeSubpath()
                    }
                    particle.fill(star, with: .linearGradient(Gradient(colors: [Color(hex: 0xFFED67), Color(hex: 0xFFAA04)]),
                                                              startPoint: .init(x: 0, y: -r), endPoint: .init(x: 0, y: r)))
                    particle.stroke(star, with: .color(Color(hex: 0xFFA111)), style: .init(lineWidth: 0.8, lineJoin: .round))
                }
            }
        }
    }
}
