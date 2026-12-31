import SwiftUI

/// The second attack in the correct-answer sound lands at 119 ms. Sample a
/// single, bounded envelope for the mark, count and progress highlight.
struct AnswerBeat: Equatable {
    static let peak = TimeInterval(SFXEngine.rewardAccentMilliseconds) / 1_000
    static let duration: TimeInterval = 0.40
    static let settled = AnswerBeat(at: duration)

    let drawn: CGFloat
    let strength: CGFloat
    let travel: CGFloat

    init(at time: TimeInterval) {
        let attack = CGFloat(min(1, max(0, time / Self.peak)))
        let release = CGFloat(min(1, max(0, (time - Self.peak) / (Self.duration - Self.peak))))
        drawn = 1 - (1 - attack) * (1 - attack)
        strength = drawn * (1 - release) * (1 - release)
        // Centre the glint on the beat, then let it coast out of the fill.
        travel = time < Self.peak ? 0.5 * attack : 1 - 0.5 * (1 - release) * (1 - release)
    }

    func emphasis(combo: Int) -> CGFloat {
        switch AnswerMilestone.at(combo) {
        case .triple: strength * 0.09
        case .five: strength * 0.12
        case .big: strength * 0.15
        case nil: strength * 0.055
        }
    }
}

/// Grade feedback lives above the fill. The 44pt hit targets and the first
/// question baseline do not move, even on a milestone or a short last turn.
struct AnswerProgressTrack: View {
    let progress: Double
    let position: String
    var label = "学习进度"
    var sweep = 0
    var xp = 0
    @Environment(\.answerMascot) private var turn
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var beatID = 0

    var body: some View {
        KeyframeAnimator(initialValue: AnswerBeat.duration, trigger: beatID) { time in
            track(beat: turn.earned && !reduced ? AnswerBeat(at: time) : .settled)
        } keyframes: { _ in
            MoveKeyframe(0)
            LinearKeyframe(AnswerBeat.duration, duration: AnswerBeat.duration)
        }
        // Respond to a fresh award, not a change in the question index.
        // Review, stories and workshops count attempts, including mistakes.
        .onChange(of: turn.earned ? max(sweep, turn.combo) : 0) { previous, award in
            if previous == 0 && award > 0 && !reduced { beatID += 1 }
        }
    }

    private func track(beat: AnswerBeat) -> some View {
        StyledProgressBar(progress: progress, height: 16, answerBeat: beat, comboLevel: turn.combo)
            .accessibilityLabel(Text(label))
            .accessibilityValue(Text(position))
            .frame(maxWidth: .infinity, minHeight: 44)
            .overlay(alignment: .top) {
                GeometryReader { box in
                    let inset = min(box.size.width / 2, 62)
                    let tip = max(inset, min(box.size.width - inset, box.size.width * progress))
                    Group {
                        if turn.combo > 1 {
                            ComboOverlayView(combo: turn.combo, beat: beat, roomForRays: box.size.width >= 124)
                        } else if xp > 0 && turn.earned {
                            XPFloaterView(amount: xp)
                                .dynamicTypeSize(...DynamicTypeSize.large)
                        }
                    }
                    .frame(width: min(90, box.size.width / 1.15), height: 16)
                    .position(x: tip, y: 4.5)
                    .animation(reduced ? nil : Motion.showVerdict, value: progress)
                }
                .allowsHitTesting(false)
            }
    }
}

struct ComboOverlayView: View {
    let combo: Int
    let beat: AnswerBeat
    let roomForRays: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast

    static func isMilestone(_ count: Int) -> Bool { AnswerMilestone.at(count) != nil }

    private var tint: Color {
        if contrast == .increased { return DuoColors.ink }
        return combo >= 3 ? DuoColors.retryInk : DuoColors.successInk
    }

    var body: some View {
        HStack(spacing: 3) {
            // Keep both anchors present as 2 rolls to 3. Inserting the
            // flame mid-flight used to draw it over the first character.
            StudyIcon(.flame, size: 15).opacity(combo >= 3 ? 1 : 0)
            Text("连击 ×\(combo.formatted(.number.grouping(.never)))")
                .font(.system(size: 13, weight: .black, design: .rounded))
                .monospacedDigit()
                .contentTransition(reduced ? .identity : .numericText(value: Double(combo)))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        // Centre the two-answer label while its 15pt icon and 3pt gap are hidden.
        .offset(x: combo >= 3 ? 0 : -9)
        .animation(reduced ? nil : .easeOut(duration: AnswerBeat.peak), value: combo)
        .scaleEffect(1 + beat.emphasis(combo: combo), anchor: .bottom)
        .overlay {
            if roomForRays, let tier = AnswerMilestone.at(combo), !reduced {
                StreakRays(tier: tier, beat: beat)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("连续答对 \(combo) 题")
        .accessibilityIdentifier("combo-award")
        .allowsHitTesting(false)
    }
}

/// Stay outside the glyphs and inside the space between the header controls.
private struct StreakRays: View {
    let tier: AnswerMilestone
    let beat: AnswerBeat

    var body: some View {
        Canvas { context, size in
            guard beat.strength > 0 else { return }
            context.opacity = Double(beat.strength)
            for side in [CGFloat(-1), CGFloat(1)] {
                for ray in -1...1 where tier != .triple || ray != 0 {
                    let x = size.width / 2 + (size.width / 2 - 12 + 5 * beat.travel) * side
                    let y = size.height / 2 - 1 + CGFloat(ray) * 3
                    let length: CGFloat = ray == 0 && tier == .big ? 7 : 4
                    var path = Path()
                    path.move(to: CGPoint(x: x, y: y))
                    path.addLine(to: CGPoint(x: x + side * length, y: y + CGFloat(ray) * 2.5))
                    context.stroke(path, with: .color(ray == 0 ? DuoColors.fox : DuoColors.bee),
                                   style: StrokeStyle(lineWidth: tier == .big ? 2.7 : 2, lineCap: .round))
                }
            }
        }
        .padding(.horizontal, -17)
        .accessibilityHidden(true)
    }
}
