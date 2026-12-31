import SwiftUI

/// Shared compositions for the native app. Keep the learning canvas readable
/// on iPad, while allowing cards and labels to grow with Dynamic Type.
enum LearningLayout {
    static let contentWidth: CGFloat = 680
    static let pagePadding: CGFloat = 16
}

extension Motion {
    // Give the card and badge the spring. The viewport itself should never
    // overshoot the height left by the feedback or keyboard.
    static let showVerdict = Animation.timingCurve(0.18, 0.68, 0.26, 1, duration: 0.265)
    static let nextQuestion = Animation.timingCurve(0.22, 0.64, 0.26, 1, duration: 0.215)
}

/// A prompt changes identity only on Continue. Keep its viewport separate
/// from the action row so a departing scroll view cannot cover the next CTA.
struct PracticeTurn<ID: Hashable, Prompt: View, Verdict: View, Check: View>: View {
    let id: ID
    let verdict: Bool?
    var samePrompt = false
    @ViewBuilder var prompt: () -> Prompt
    @ViewBuilder var feedback: (Bool) -> Verdict
    @ViewBuilder var check: () -> Check
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var leave: AnyTransition {
        .modifier(active: RetiringTurn(leaving: true), identity: RetiringTurn(leaving: false))
            .animation(.easeOut(duration: 0.105))
    }

    private var arrive: AnyTransition {
        if samePrompt { return .opacity.animation(.easeOut(duration: 0.13)) }
        return .opacity.combined(with: .offset(x: 20)).animation(Motion.nextQuestion)
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                prompt().id(id)
                    .transition(reduced ? .identity : .asymmetric(insertion: arrive, removal: leave))
            }
            .clipped()
            ZStack(alignment: .bottom) {
                if let verdict {
                    feedback(verdict)
                        .transition(reduced ? .identity : .asymmetric(insertion: .identity, removal: leave))
                } else {
                    // Replace the old button face immediately. Only the
                    // explanation behind it fades as the next card arrives.
                    check().transition(.identity).zIndex(1)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct RetiringTurn: ViewModifier {
    let leaving: Bool
    func body(content: Content) -> some View {
        content
            .opacity(leaving ? 0 : 1)
            .allowsHitTesting(!leaving)
            .accessibilityHidden(leaving)
    }
}

/// The only bottom action container used by activities, sheets and results.
/// Content respects the keyboard; only its background extends to the home indicator.
struct LearningActionDock<Content: View>: View {
    var background: Color = DuoColors.bg
    var showsDivider = true
    var topInset: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(maxWidth: LearningLayout.contentWidth - 2 * LearningLayout.pagePadding)
            .padding(.horizontal, LearningLayout.pagePadding)
            .padding(.top, topInset)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity)
            .background(background.ignoresSafeArea(.container, edges: .bottom))
            .overlay(alignment: .top) {
                if showsDivider { Rectangle().fill(DuoColors.border).frame(height: 1) }
            }
    }
}

/// Move the feedback surface independently of its action. The primary
/// button is laid out and tappable in its final position on the first frame.
struct FeedbackDock<Details: View, Action: View>: View {
    let color: Color
    var topInset: CGFloat = 8
    @ViewBuilder var details: Details
    @ViewBuilder var action: Action
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.displayScale) private var scale
    @State private var presented = false

    var body: some View {
        let visible = presented || reduced
        LearningActionDock(background: .clear, showsDivider: false, topInset: topInset) {
            VStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 8) { details }
                    .visualEffect { content, proxy in
                        content.offset(y: visible ? 0 : proxy.size.height + 96)
                    }
                    // Allow the 28pt mark and its expanding correction ring
                    // to paint into the gutter without moving the title.
                    .padding(.horizontal, 8)
                    .clipped()
                    .padding(.horizontal, -8)
                action
            }
        }
        .background {
            GeometryReader { geometry in
                color
                    .padding(.top, -1 / scale)
                    .offset(y: visible ? 0 : geometry.size.height)
            }
            .ignoresSafeArea(.container, edges: .bottom)
            .allowsHitTesting(false)
        }
        .task(id: reduced) {
            guard !presented else { return }
            guard !reduced else { presented = true; return }
            // Commit the first layout before starting the lift. Otherwise a
            // complex question can consume the first few frames of travel.
            do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            guard !Task.isCancelled else { return }
            // Clear the pinned action before the mark's second beat. The
            // question viewport still settles independently, without bounce.
            withAnimation(.timingCurve(0.12, 0.78, 0.22, 1, duration: 0.21)) {
                presented = true
            }
        }
        .transition(.identity)
    }
}

/// Tall content scrolls independently from its pinned action, including at
/// accessibility font sizes and on the smallest supported iPhone.
struct LearningCelebrationBody<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                content
                    .frame(width: min(LearningLayout.contentWidth - 40, max(0, geometry.size.width - 40)))
                    .frame(minHeight: max(0, geometry.size.height - 40))
                    .padding(20)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

/// A bounded native dialog: content can scroll, decisions stay visible.
/// Shared by quit/resume, daily gifts, heart gates and restore prompts.
struct LearningDialog<Content: View, Actions: View>: View {
    var preferredHeight: CGFloat = 420
    var onDismiss: (() -> Void)? = nil
    @ViewBuilder var content: Content
    @ViewBuilder var actions: Actions
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.opacity(0.4).ignoresSafeArea().onTapGesture { onDismiss?() }
                VStack(spacing: 0) {
                    ScrollView { content.padding(24).frame(maxWidth: .infinity) }
                    LearningActionDock { actions }
                }
                .frame(width: min(360, max(0, geometry.size.width - 40)),
                       height: min(max(0, geometry.size.height - 40), preferredHeight * (typeSize.isAccessibilitySize ? 1.5 : 1)))
                .background(DuoColors.surface)
                .clipShape(RoundedRectangle(cornerRadius: Radius.large))
                .overlay { RoundedRectangle(cornerRadius: Radius.large).strokeBorder(DuoColors.border, lineWidth: 2) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct LearningActivityHeader: View {
    let progress: Double
    let position: String
    var closeLabel = "关闭"
    var showsMute = false
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 20, weight: .bold))
                    .foregroundStyle(DuoColors.inkMuted).frame(width: 44, height: 44)
            }
            .buttonStyle(StudyPressStyle()).accessibilityLabel(closeLabel)
            AnswerProgressTrack(progress: progress, position: position)
            if showsMute { MuteToggle().frame(width: 44, height: 44) }
        }
        .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 10)
    }
}

/// Pick one place to play an answer reaction. The prompt can scroll offscreen
/// before grading, and long questions omit its illustration altogether.
struct VisibleQuestionMascotTurn: PreferenceKey {
    static var defaultValue: Int? { nil }

    static func reduce(value: inout Int?, nextValue: () -> Int?) {
        value = nextValue() ?? value
    }
}

struct AnswerMascot: Equatable {
    let turn: Int
    let promptVisible: Bool
    var combo = 0
    var earned = false
    var celebrates = false
    var corrected = false

    // The prompt already exists before grading. Change the key when checking,
    // including when a mistake is re-queued with the same question ID.
    func key(checked: Bool) -> Int { checked ? turn + 1 : 0 }

    func reaction(correct: Bool?, inPrompt: Bool) -> MascotReaction? {
        guard promptVisible == inPrompt, let correct else { return nil }
        return correct ? (celebrates ? .levelup : .correct) : .wrong
    }
}

private struct AnswerMascotKey: EnvironmentKey {
    static let defaultValue = AnswerMascot(turn: 0, promptVisible: false)
}

extension EnvironmentValues {
    var answerMascot: AnswerMascot {
        get { self[AnswerMascotKey.self] }
        set { self[AnswerMascotKey.self] = newValue }
    }
}

private struct AnswerMascotPlacement: ViewModifier {
    let turn: Int
    let checked: Bool
    let feedback: AnswerReaction
    @State private var visibleTurn: Int?

    func body(content: Content) -> some View {
        content
            .environment(\.answerMascot, AnswerMascot(
                turn: turn, promptVisible: visibleTurn == turn, combo: feedback.combo,
                earned: checked && feedback.combo > 0, celebrates: checked && feedback.celebrates,
                corrected: checked && feedback.corrected))
            .onPreferenceChange(VisibleQuestionMascotTurn.self) { visible in
                // Opening the feedback dock changes the viewport. Don't start
                // a second animation if the question moves during the reveal.
                if !checked { visibleTurn = visible }
            }
    }
}

extension View {
    func answerMascotPlacement(turn: Int, checked: Bool, feedback: AnswerReaction = .init()) -> some View {
        modifier(AnswerMascotPlacement(turn: turn, checked: checked, feedback: feedback))
    }
}

/// Draw the mark as the dock clears the action. Animating the stroke rather
/// than replacing the label keeps the title and VoiceOver focus stationary.
private struct VerdictStroke: Shape {
    let correct: Bool

    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        return Path { line in
            if correct {
                line.move(to: point(0.24, 0.52))
                line.addLine(to: point(0.43, 0.71))
                line.addLine(to: point(0.76, 0.32))
            } else {
                line.move(to: point(0.30, 0.30))
                line.addLine(to: point(0.70, 0.70))
                line.move(to: point(0.70, 0.30))
                line.addLine(to: point(0.30, 0.70))
            }
        }
    }
}

private struct VerdictBadge: View {
    let correct: Bool
    let tint: Color
    let fill: Color
    @Environment(\.answerMascot) private var turn
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var arrived = false

    var body: some View {
        Circle()
            .fill(tint)
            .frame(width: 28, height: 28)
            .keyframeAnimator(initialValue: AnswerBeat.duration, trigger: arrived) { [reduced, turn] content, time in
                let beat = reduced ? AnswerBeat.settled : AnswerBeat(at: time)
                // The selected answer already shakes on a miss. Just draw
                // the cross here and let the explanation stay still.
                let scale = correct ? 0.72 + 0.28 * beat.drawn + beat.emphasis(combo: turn.combo)
                                    : 0.88 + 0.12 * beat.drawn
                content
                    .overlay {
                        VerdictStroke(correct: correct)
                            .trim(from: 0, to: beat.drawn)
                            .stroke(fill, style: StrokeStyle(lineWidth: 3.6, lineCap: .round, lineJoin: .round))
                    }
                    .scaleEffect(scale)
                    .background {
                        if correct && turn.corrected {
                            Circle().stroke(tint, lineWidth: 1.6)
                                .scaleEffect(1 + 0.44 * beat.travel)
                                .opacity(Double(beat.strength) * 0.70)
                        }
                    }
            } keyframes: { _ in
                MoveKeyframe(0)
                LinearKeyframe(AnswerBeat.duration, duration: AnswerBeat.duration)
            }
            .frame(minHeight: 44)
            .onAppear { if !reduced { arrived = true } }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Shared verdict in lessons, stories, review and tests.
struct LearningFeedbackPanel: View {
    let correct: Bool
    let title: String
    var answer: String? = nil
    var message: String? = nil
    var heartHint: String? = nil
    var explanation = ""
    var audio: String? = nil
    let buttonTitle: String
    var buttonIdentifier = "activity-continue"
    var mood: MascotMood? = nil
    var reaction: MascotReaction? = nil
    var reactionKey = 0
    var onReport: (() -> Void)? = nil
    let onContinue: () -> Void
    @Environment(\.answerMascot) private var answerMascot
    @AccessibilityFocusState private var focused: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast
    private var accent: Color {
        if !correct { return contrast == .increased ? DuoColors.errorInk : DuoColors.verdictRed }
        return contrast == .increased ? DuoColors.successInk : DuoColors.verdictGreen
    }

    private var ink: Color { correct ? DuoColors.successInk : DuoColors.errorInk }
    private var fill: Color { correct ? DuoColors.correctFill : DuoColors.wrongFill }
    @State private var explanationOpen = false

    // Give the verdict a single focal point. The character joins the row
    // only when the prompt has scrolled away or has no character of its own.
    private var verdict: some View {
        HStack(spacing: 9) {
            if !typeSize.isAccessibilitySize && !answerMascot.promptVisible {
                MascotView(mood: mood ?? (correct ? .cheer : .think), size: 50,
                           reactTo: reaction ?? answerMascot.reaction(correct: correct, inPrompt: false),
                           reactKey: reactionKey, narrates: true)
                    .accessibilityHidden(true)
            }
            VerdictBadge(correct: correct, tint: accent, fill: fill)
            Text(title)
                .duoFont(.heading, weight: .heavy)
                .minimumScaleFactor(typeSize.isAccessibilitySize ? 1 : 0.88)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .accessibilityValue(correct ? "回答正确" : "回答有误")
                .accessibilityFocused($focused)
        }
        .accessibilityElement(children: .contain)
    }

    private var controls: some View {
        HStack(spacing: 4) {
            if !explanation.isEmpty {
                if correct {
                    Button {
                        if explanationOpen, AudioPlayer.shared.spokenQuestion == explanation {
                            AudioPlayer.shared.stop()
                        }
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                            explanationOpen.toggle()
                        }
                    } label: {
                        Text(explanationOpen ? "收起" : "解析")
                            .duoFont(.body, weight: .bold)
                            .frame(minWidth: 56, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(StudyPressStyle())
                    .accessibilityLabel(explanationOpen ? "收起解析" : "查看解析")
                    .accessibilityIdentifier("feedback-explanation")
                    .accessibilityValue(explanationOpen ? "已展开" : "已收起")
                } else {
                    ExplanationReplay(text: explanation, audio: audio)
                }
            }
            if let onReport {
                Button(action: onReport) {
                    Image(systemName: "flag").font(.system(size: 17, weight: .bold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(StudyPressStyle()).accessibilityLabel("报告题目问题")
                .accessibilityIdentifier("question-report-flag")
            }
        }
    }

    @ViewBuilder private var answerLabel: some View {
        if let answer, !answer.isEmpty, !correct {
            Text("正确答案是 \(Text(MathText.render(answer)).fontWeight(.heavy))")
                .duoFont(.body, weight: .semibold)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var reminders: some View {
        if let message, !message.isEmpty {
            Text(message).duoFont(.caption, weight: .bold)
        }
        if let heartHint {
            Text(heartHint).duoFont(.caption, weight: .bold)
                .accessibilityIdentifier("lesson-heart-hint")
        }
    }

    private var verdictLine: some View {
        HStack(spacing: 6) {
            verdict
            if !typeSize.isAccessibilitySize { controls }
        }
    }

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        FeedbackDock(color: fill, topInset: correct ? 8 : 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if !correct && answer != nil && !typeSize.isAccessibilitySize {
                        // Put a short answer by the verdict. Long text takes
                        // another line instead of shrinking the audio controls.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 10) {
                                verdict
                                answerLabel
                                controls
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                verdictLine
                                answerLabel
                            }
                        }
                    } else {
                        verdictLine
                        answerLabel
                    }
                    if !explanation.isEmpty && (!correct || explanationOpen) {
                        Text(MathText.render(explanation))
                            .duoFont(.body, weight: .medium)
                            .lineSpacing(3)
                            .foregroundStyle(DuoColors.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("lesson-explanation")
                        if correct {
                            ExplanationReplay(text: explanation, audio: audio)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                    if !correct, message?.isEmpty == false, heartHint != nil {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 16) { reminders }
                            VStack(alignment: .leading, spacing: 4) { reminders }
                        }
                    } else {
                        reminders
                    }
                    if typeSize.isAccessibilitySize { controls }
                }
                .foregroundStyle(ink)
                .padding(.vertical, correct ? 0 : 3)
                .frame(minHeight: correct ? 0 : 103 + 1 / displayScale)
            }
            // FeedbackDock clips the vertical travel and leaves room for
            // the badge on the leading edge, even while scrolling.
            .scrollClipDisabled()
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: typeSize.isAccessibilitySize ? 214 : 182)
            .fixedSize(horizontal: false, vertical: true)
        } action: {
            Button(buttonTitle, action: onContinue)
                .buttonStyle(ChunkyButtonStyle(correct ? .primary : .danger))
                .accessibilityIdentifier(buttonIdentifier)
        }
        .onAppear { focused = true }
        .task(id: reactionKey) {
            guard !correct else { return }
            await AudioPlayer.shared.narrateFeedback(explanation, path: audio, after: .milliseconds(350))
        }
        .transition(.identity)
    }
}

private struct ExplanationReplay: View {
    let text: String
    let audio: String?
    @ObservedObject private var player = AudioPlayer.shared

    var body: some View {
        let active = player.isPlaying && player.spokenQuestion == text
        Button {
            if active { player.stop() }
            else { player.narrate(text: text, path: audio, preview: true) }
        } label: {
            Text(active ? "停止" : player.failedPrompt == text ? "录音不可用" : "听解析")
                .duoFont(.body, weight: .bold)
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(minWidth: 56, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(StudyPressStyle())
        .accessibilityLabel(active ? "停止朗读解析" : player.failedPrompt == text ? "解析录音不可用，轻点重试" : "朗读解析")
        .accessibilityIdentifier("explanation-replay")
    }
}

struct LearningPageHeader: View {
    let eyebrow: String
    let title: String
    let subtitle: String
    var tint: Color = DuoColors.primary
    var mood: MascotMood = .wave

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(eyebrow)
                    .duoFont(.caption)
                    .foregroundStyle(DuoColors.inkMuted)
                Text(title)
                    .duoFont(.heading)
                    .foregroundStyle(DuoColors.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .duoFont(.caption)
                    .foregroundStyle(DuoColors.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            MascotView(mood: mood, size: 76)
                .padding(6)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

struct LearningSectionTitle: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).duoFont(.subhead).foregroundStyle(DuoColors.ink)
            if let detail {
                Text(detail).duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct LearningCardModifier: ViewModifier {
    var tint: Color?
    func body(content: Content) -> some View {
        content
            .padding(18)
            .background(DuoColors.surface, in: RoundedRectangle(cornerRadius: Radius.large))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.large)
                    .strokeBorder(tint ?? DuoColors.border, lineWidth: 2)
            }
    }
}

extension View {
    func learningCard(tint: Color? = nil) -> some View {
        modifier(LearningCardModifier(tint: tint))
    }

    /// Apply inside a ScrollView so wide layouts stay centered, without
    /// constraining the scroll view's own viewport or safe-area behavior.
    func learningContent() -> some View {
        self.frame(maxWidth: LearningLayout.contentWidth)
            .padding(.horizontal, LearningLayout.pagePadding)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
    }
}
