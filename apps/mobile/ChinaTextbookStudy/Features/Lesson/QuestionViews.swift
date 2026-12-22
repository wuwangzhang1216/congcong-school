import SwiftUI

/// Keep the question, answers and context in one scroll view. The pinned
/// progress and action controls live outside so the keyboard never covers them.
struct PracticeQuestionView: View {
    let question: Question
    let context: String
    var progressText: String? = nil
    var retry = false
    let answer: String
    let phase: LessonRunnerView.QuestionPhase
    let isCorrect: Bool?
    let onChange: (String) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.answerMascot) private var answerMascot
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var readingPrompt: Bool

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 620
            let tall = wide && geometry.size.height > 860
            let showMascot = !typeSize.isAccessibilitySize && question.question.count <= (wide ? 90 : 52)
            ScrollView {
                let split = geometry.size.width >= 850 && !typeSize.isAccessibilitySize
                let compact = geometry.size.width <= 390 && geometry.size.height < 610 && !typeSize.isAccessibilitySize
                let layout = split ? AnyLayout(HStackLayout(alignment: .center, spacing: 40))
                                   : AnyLayout(VStackLayout(alignment: .leading, spacing: wide ? 32 : compact ? 10 : 20))
                layout {
                    VStack(alignment: .leading, spacing: wide ? 28 : compact ? 6 : 16) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(context).duoFont(.caption, weight: .semibold)
                                    .foregroundStyle(DuoColors.inkMuted)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if let progressText {
                                    Text(progressText).duoNumeral(.caption)
                                        .fixedSize().foregroundStyle(DuoColors.inkMuted)
                                }
                            }
                            HStack(spacing: 10) {
                                Text(question.instruction)
                                    .duoFont(.title, weight: .heavy)
                                    .foregroundStyle(DuoColors.ink)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .accessibilityAddTraits(.isHeader)
                                    .accessibilityFocused($readingPrompt)
                                SlowTTSButton(path: question.audio?.question)
                                    .tint(DuoColors.secondary)
                                    .accessibilityHint("长按切换慢速朗读")
                            }
                        }
                        if showMascot {
                            HStack(spacing: 12) {
                                let verdict = phase == .checked ? isCorrect : nil
                                MascotView(mood: verdict == true ? .cheer : (retry && verdict == nil ? .wave : .think),
                                           size: split ? (tall ? 172 : 142) : tall ? 184 : wide ? 140 : compact ? 70 : 88,
                                           reactTo: answerMascot.reaction(correct: verdict, inPrompt: true),
                                           reactKey: answerMascot.key(checked: verdict != nil), narrates: true)
                                    .background {
                                        GeometryReader { frame in
                                            let center = CGPoint(x: frame.size.width / 2, y: frame.size.height / 2)
                                            let visible = frame.bounds(of: .scrollView)?.contains(center) == true
                                            Color.clear.preference(key: VisibleQuestionMascotTurn.self,
                                                                   value: visible ? answerMascot.turn : nil)
                                        }
                                    }
                                    .accessibilityHidden(true)
                                prompt
                                    .padding(wide ? 24 : compact ? 10 : 16)
                                    .background(DuoColors.surface, in: .rect(cornerRadius: Radius.large))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: Radius.large)
                                            .strokeBorder(DuoColors.border, lineWidth: 2)
                                    }
                                    .overlay(alignment: .leading) { bubbleTail }
                            }
                        } else {
                            prompt
                        }
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 14) {
                        if let count = CountingBoard.parse(question.question) {
                            CountingBoard(symbols: count.symbols, locked: phase == .checked)
                        }
                        QuestionRendererView(question: question, answer: answer, phase: phase,
                                             isCorrect: isCorrect, onChange: onChange)
                    }
                    .frame(maxWidth: .infinity)
                    .environment(\.compactMathTools, compact)
                }
                .frame(maxWidth: split ? 1080 : LearningLayout.contentWidth - 40)
                .padding(.horizontal, LearningLayout.pagePadding)
                .padding(.top, wide ? 32 : compact ? 4 : 12)
                .padding(.bottom, 24)
                .frame(minHeight: wide ? geometry.size.height * 0.9 : 0)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear { readingPrompt = true }
        }
        .transition(reduceMotion ? .identity : .asymmetric(
            insertion: .offset(x: 32).combined(with: .opacity),
            removal: .offset(x: -22).combined(with: .opacity)))
    }

    private var bubbleTail: some View {
        Rectangle().fill(DuoColors.surface)
            .overlay { Rectangle().strokeBorder(DuoColors.border, lineWidth: 2) }
            .frame(width: 18, height: 18)
            .rotationEffect(.degrees(45))
            .frame(width: 26, height: 26)
            .mask(alignment: .leading) { Rectangle().frame(width: 15) }
            .offset(x: -13)
            .accessibilityHidden(true)
    }

    private var prompt: some View {
        Text(MathText.render(CountingBoard.parse(question.question)?.prompt ?? question.question))
            .duoFont(question.question.count > 24 ? .subhead : .heading, weight: .semibold)
            .foregroundStyle(DuoColors.ink)
            .lineSpacing(5)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Question {
    var instruction: String {
        switch type {
        case .trueFalse: return "判断对错"
        case .choice: return "选择正确答案"
        case .fillBlank, .fillBlankText: return "填写答案"
        case .calculation: return "算一算"
        case .wordOrder: return "组成正确的句子"
        case .matching: return "找出对应的两项"
        case .wordProblem: return "解答应用题"
        }
    }

    var feedbackAnswer: String {
        switch type {
        case .wordOrder: return WordOrderFormat.readableAnswer(answer)
        case .choice:
            guard let letter = Grade.correctChoiceLetter(question: self)?.utf8.first,
                  let option = options[safe: Int(letter) - 65] else { return answer }
            return option
        case .trueFalse: return Grade.gradeAnswer(question: self, userAnswer: "对") ? "对" : "错"
        case .matching:
            let map = Grade.matchingPairs(answer)
            let keys = map.keys.sorted()
            guard !keys.isEmpty, options.count == keys.count * 2 else { return answer }
            let lines = keys.enumerated().compactMap { i, key -> String? in
                guard let value = map[key], let index = Int(value),
                      (1...keys.count).contains(index) else { return nil }
                return "\(options[i]) ↔ \(options[keys.count + index - 1])"
            }
            return lines.count == keys.count ? lines.joined(separator: "\n") : answer
        default: return answer
        }
    }

    /// Some "numeric" exercises expect fractions, signed values, measurements
    /// or even Chinese text. A decimal pad would make those impossible to enter.
    var answerKeyboard: UIKeyboardType {
        let expected = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        if type == .fillBlankText || expected.isEmpty { return .default }
        if expected.allSatisfy({ "0123456789.".contains($0) }) { return .decimalPad }
        if expected.allSatisfy({ "0123456789-./%".contains($0) }) { return .numbersAndPunctuation }
        return .default
    }
}

// MARK: - Dispatcher

struct QuestionRendererView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let question: Question
    let answer: String
    let phase: LessonRunnerView.QuestionPhase
    let isCorrect: Bool?
    let onChange: (String) -> Void

    var body: some View {
        switch question.type {
        case .choice:
            if SchoolFloors.matches(question), typeSize <= .xLarge {
                SchoolFloors(question: question, answer: answer, checked: phase == .checked, onChange: onChange)
            } else if let pieces = MathTool.pieces(question), !typeSize.isAccessibilitySize {
                ShapePuzzle(question: question, pieces: pieces, answer: answer, checked: phase == .checked, onChange: onChange)
            } else {
                ChoiceQuestionView(question: question, answer: answer, phase: phase, isCorrect: isCorrect, onChange: onChange)
            }
        case .trueFalse:
            TrueFalseQuestionView(question: question, answer: answer, phase: phase, isCorrect: isCorrect, onChange: onChange)
        case .fillBlank, .calculation, .wordProblem, .fillBlankText:
            VStack(spacing: 14) {
                FillBlankQuestionView(question: question, answer: answer, phase: phase, isCorrect: isCorrect, onChange: onChange, keyboard: question.answerKeyboard)
                if MathTool.usesTrack(question), phase == .answering, !typeSize.isAccessibilitySize {
                    NumberWorkbench(prompt: question.question, answer: answer, onChange: onChange)
                }
            }
        case .wordOrder:
            WordOrderQuestionView(question: question, answer: answer, phase: phase, onChange: onChange)
        case .matching:
            MatchingQuestionView(question: question, answer: answer, phase: phase, onChange: onChange)
        }
    }
}

// MARK: - Choice

/// Make values like “第 2 层” and “5 个” easy to scan without shrinking
/// the units. Long option text and accessibility sizes use the normal row.
private struct AnswerTileLabel: View {
    let text: String
    let state: OptionCardState
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if typeSize <= .xxLarge, let number = text.range(of: #"[0-9]{1,2}"#, options: .regularExpression),
               text.range(of: #"^第?\s*[0-9]{1,2}\s*\p{Han}{0,2}$"#, options: .regularExpression) != nil {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    let prefix = text[..<number.lowerBound].trimmingCharacters(in: .whitespaces)
                    let unit = text[number.upperBound...].trimmingCharacters(in: .whitespaces)
                    if !prefix.isEmpty { Text(prefix).duoFont(.subhead, weight: .bold) }
                    Text(String(text[number]))
                        .duoNumeral(.display, weight: .black)
                        .foregroundStyle(state == .default ? DuoColors.linkInk : DuoColors.ink)
                        .shadow(color: (state == .default ? DuoColors.secondary : state.ledgeColor).opacity(0.38), radius: 0, y: 2)
                    if !unit.isEmpty { Text(unit).duoFont(.subhead, weight: .bold) }
                }
                .fixedSize()
            }
            Text(text)
                .duoFont(.heading)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

/// A raised enamel token with a curved rim and a recessed, high-contrast mark.
/// The mark expresses the learner’s choice. Feedback stays on the tile itself.
private struct VerdictToken: View {
    let yes: Bool
    let state: OptionCardState

    private var muted: Bool { state == .disabled }
    private var green: Bool { state == .correct || (state != .wrong && yes) }
    private var face: Color { green ? Color(hex: 0x4ED568) : Color(hex: 0xFF6661) }
    private var edge: Color { green ? Color(hex: 0x159955) : Color(hex: 0xD93D53) }

    var body: some View {
        ZStack {
            Circle().fill(edge).offset(y: 4)
            Circle().fill(LinearGradient(
                colors: [green ? Color(hex: 0x9CEA64) : Color(hex: 0xFF9781), face, edge],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ))
            Circle().inset(by: 5).trim(from: 0.57, to: 0.77)
                .stroke(.white.opacity(0.58), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            Image(systemName: yes ? "checkmark" : "xmark")
                .font(.system(size: 28, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: edge, radius: 0, y: 2)
        }
        .frame(width: 60, height: 60)
        .padding(.bottom, 4)
        .saturation(muted ? 0 : 1)
        .opacity(muted ? 0.5 : 1)
        .accessibilityHidden(true)
    }
}

private struct ChoiceQuestionView: View {
    let question: Question
    let answer: String
    let phase: LessonRunnerView.QuestionPhase
    let isCorrect: Bool?
    let onChange: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shakeTrigger = 0
    @Environment(\.dynamicTypeSize) private var typeSize

    private var tiled: Bool {
        !typeSize.isAccessibilitySize && [2, 4].contains(question.options.count)
            && question.options.allSatisfy { $0.count <= 5 }
    }

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: tiled ? 2 : 1)
        LazyVGrid(columns: columns, spacing: 14) {
            ForEach(Array(question.options.enumerated()), id: \.offset) { i, opt in
                let letter = letterFor(i)
                let isSelected = answer.uppercased() == letter
                let state = cardState(letter: letter, isSelected: isSelected)

                Button {
                    guard phase == .answering else { return }
                    HapticEngine.shared.tap()
                    SFXEngine.shared.play(.tap)
                    withAnimation(reduceMotion ? nil : Motion.press) { onChange(letter) }
                    if let optAudio = question.audio?.options?[safe: i] ?? nil {
                        AudioPlayer.shared.play(path: optAudio)
                    }
                } label: {
                    HStack(spacing: 10) {
                        if !tiled {
                            Text(letter).duoNumeral(.caption)
                                .frame(width: 28, height: 28)
                                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(state.ledgeColor, lineWidth: 2) }
                                .accessibilityHidden(true)
                        }
                        if tiled {
                            AnswerTileLabel(text: MathText.render(opt), state: state)
                        } else {
                            Text(MathText.render(opt))
                                .duoFont(.subhead)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            checkMark(for: state)
                        }
                    }
                    .frame(minHeight: tiled ? 80 : 44)
                    .optionCard(state: state)
                    .overlay(alignment: .topTrailing) {
                        if tiled { checkMark(for: state).padding(8) }
                    }
                }
                .accessibilityLabel(MathText.render(opt))
                .buttonStyle(OptionCardButtonStyle(state: state))
                .disabled(phase == .checked)
                .modifier(ShakeEffect(animatableData: CGFloat(state == .wrong ? shakeTrigger : 0)))
                .accessibilityIdentifier("answer-option-\(letter)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityValue(optionA11yValue(for: state))
            }
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .checked, isCorrect == false {
                withAnimation(reduceMotion ? nil : .linear(duration: 0.4)) { shakeTrigger += 1 }
            }
        }
    }

    private func cardState(letter: String, isSelected: Bool) -> OptionCardState {
        guard phase == .checked else { return isSelected ? .selected : .default }
        if Grade.gradeAnswer(question: question, userAnswer: letter) { return .correct }
        if isSelected { return .wrong }
        return .disabled
    }

    private func letterFor(_ i: Int) -> String {
        guard let scalar = Unicode.Scalar(65 + i) else { return "?" }
        return String(scalar)
    }
}

/// VoiceOver：判卷后把「对 / 错」读出来（ios-lesson-21）。
private func optionA11yValue(for state: OptionCardState) -> String {
    switch state {
    case .correct: return "正确答案"
    case .wrong:   return "答错了"
    case .selected: return "已选择"
    default:       return ""
    }
}

@ViewBuilder
private func checkMark(for state: OptionCardState) -> some View {
    switch state {
    case .selected:
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 20, weight: .bold))
            .foregroundStyle(DuoColors.linkInk)
    case .correct:
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(DuoColors.successInk)
    case .wrong:
        Image(systemName: "xmark.circle.fill")
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(DuoColors.errorInk)
    default:
        EmptyView()
    }
}

// MARK: - True / False

private struct TrueFalseQuestionView: View {
    let question: Question
    let answer: String
    let phase: LessonRunnerView.QuestionPhase
    let isCorrect: Bool?
    let onChange: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shakeTrigger = 0

    var body: some View {
        HStack(spacing: 16) {
            tile("对")
            tile("错")
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .checked, isCorrect == false {
                withAnimation(reduceMotion ? nil : .linear(duration: 0.4)) { shakeTrigger += 1 }
            }
        }
    }

    private func tile(_ value: String) -> some View {
        let isSelected = answer == value
        let state = tfCardState(value: value, isSelected: isSelected)
        return Button {
            guard phase == .answering else { return }
            HapticEngine.shared.tap()
            SFXEngine.shared.play(.tap)
            withAnimation(reduceMotion ? nil : Motion.press) { onChange(value) }
        } label: {
            VStack(spacing: 12) {
                VerdictToken(yes: value == "对", state: state)
                Text(value).duoFont(.heading, weight: .heavy)
            }
            .frame(maxWidth: .infinity, minHeight: 104)
            .optionCard(state: state)
            .overlay(alignment: .topTrailing) {
                if state == .selected {
                    Image(systemName: "record.circle.fill")
                        .foregroundStyle(DuoColors.linkInk).padding(10)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(OptionCardButtonStyle(state: state))
        .disabled(phase == .checked)
        .modifier(ShakeEffect(animatableData: CGFloat(state == .wrong ? shakeTrigger : 0)))
        .accessibilityIdentifier("tf-\(value)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityValue(optionA11yValue(for: state))
    }

    private func tfCardState(value: String, isSelected: Bool) -> OptionCardState {
        guard phase == .checked else { return isSelected ? .selected : .default }
        if Grade.gradeAnswer(question: question, userAnswer: value) { return .correct }
        if isSelected { return .wrong }
        return .disabled
    }
}

// MARK: - Fill blank (numeric / text)

private struct FillBlankQuestionView: View {
    let question: Question
    let answer: String
    let phase: LessonRunnerView.QuestionPhase
    let isCorrect: Bool?
    let onChange: (String) -> Void
    let keyboard: UIKeyboardType
    @FocusState private var editing: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shakeTrigger = 0

    private var state: OptionCardState {
        guard phase == .checked else { return answer.isEmpty ? .default : .selected }
        return (isCorrect ?? false) ? .correct : .wrong
    }

    var body: some View {
        TextField(
            keyboard == .decimalPad ? "输入数字" : "在这里作答",
            text: Binding(get: { answer }, set: onChange),
            prompt: Text(keyboard == .decimalPad ? "输入数字" : "在这里作答")
                .foregroundStyle(DuoColors.inkSofter)
        )
        .keyboardType(keyboard)
        .focused($editing)
        .onChange(of: phase) { _, next in if next == .checked { editing = false } }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .duoFont(.heading)
        .submitLabel(.done)
        .accessibilityIdentifier("answer-field")
        .foregroundStyle(fieldForeground)
        .padding(.horizontal, 18)
        .padding(.vertical, 18)
        .background(fieldBackground, in: .rect(cornerRadius: Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card)
                .strokeBorder(fieldBorder, lineWidth: state == .default ? 2 : 2.5)
        }
        .modifier(ShakeEffect(animatableData: CGFloat(shakeTrigger)))
        .disabled(phase == .checked)
        .animation(reduceMotion ? nil : Motion.reveal, value: state)
        .onChange(of: phase) { _, newPhase in
            if newPhase == .checked, isCorrect == false {
                withAnimation(reduceMotion ? nil : .linear(duration: 0.4)) { shakeTrigger += 1 }
            }
        }
    }

    private var fieldBackground: Color {
        switch state {
        case .correct: return DuoColors.correctFill
        case .wrong:   return DuoColors.wrongFill
        case .selected: return DuoColors.selectedFill
        default:       return DuoColors.surface
        }
    }
    private var fieldBorder: Color {
        switch state {
        case .correct: return DuoColors.correctBorder
        case .wrong:   return DuoColors.wrongBorder
        case .selected: return DuoColors.selectedBorder
        default:       return DuoColors.border
        }
    }
    private var fieldForeground: Color {
        switch state {
        case .correct: return DuoColors.successInk
        case .wrong:   return DuoColors.errorInk
        default:       return DuoColors.ink
        }
    }
}

// MARK: - Word order

private struct WordOrderQuestionView: View {
    let question: Question
    let answer: String
    let phase: LessonRunnerView.QuestionPhase
    let onChange: (String) -> Void

    @State private var picked: [Int] = []
    @Namespace private var ns
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Answer line — underline placeholders + picked chips that fly in.
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 36) {
                    ForEach(0..<2, id: \.self) { _ in
                        Rectangle()
                            .fill(DuoColors.border)
                            .frame(height: 2)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 32)
                .padding(.horizontal, 4)

                FlowRow {
                    ForEach(picked, id: \.self) { i in
                        chip(text: question.options[i], filled: true) {
                            if phase == .answering { unpick(i) }
                        }
                        .matchedGeometryEffect(id: i, in: ns)
                    }
                }
                .frame(minHeight: 72, alignment: .topLeading)
            }
            .frame(minHeight: 120, alignment: .top)

            // Shelf — unpicked chips; picked slots leave a dim ghost so the
            // shelf doesn't reflow as tiles fly up.
            FlowRow {
                ForEach(question.options.indices, id: \.self) { i in
                    if picked.contains(i) {
                        chipGhost(text: question.options[i])
                    } else {
                        chip(text: question.options[i], filled: false) {
                            if phase == .answering { pick(i) }
                        }
                        .matchedGeometryEffect(id: i, in: ns)
                    }
                }
            }

            // 答错后把正确答案拼成可读的句子展示（ios-lesson-21）：
            // 英文词块空格连接，中文直接连接，不再露出逗号串。
            if phase == .checked, !Grade.gradeAnswer(question: question, userAnswer: answer) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("正确的句子是：")
                        .duoFont(.caption)
                        .foregroundStyle(DuoColors.inkMuted)
                    Text(MathText.render(WordOrderFormat.readableAnswer(question.answer)))
                        .duoFont(.subhead)
                        .foregroundStyle(DuoColors.primary)
                        .multilineTextAlignment(.leading)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DuoColors.primary.opacity(0.08), in: .rect(cornerRadius: Radius.card))
                .transition(.opacity)
            }
        }
        .onChange(of: picked) { _, newValue in
            let text = newValue.map { question.options[$0] }.joined(separator: ",")
            if text != answer { onChange(text) }
        }
    }

    private func pick(_ i: Int) {
        HapticEngine.shared.tap(); SFXEngine.shared.play(.tap)
        withAnimation(reduceMotion ? nil : Motion.reveal) { picked.append(i) }
    }
    private func unpick(_ i: Int) {
        HapticEngine.shared.tap(); SFXEngine.shared.play(.tap)
        withAnimation(reduceMotion ? nil : Motion.reveal) { picked.removeAll { $0 == i } }
    }

    private func chip(text: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(MathText.render(text))
                .duoFont(.subhead)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .foregroundStyle(filled ? DuoColors.primary : DuoColors.ink)
                .background(DuoColors.surface, in: .capsule)
                .overlay {
                    Capsule().strokeBorder(filled ? DuoColors.primary : DuoColors.border, lineWidth: 2)
                }
        }
        .disabled(phase == .checked)
        .accessibilityHint(filled ? "轻点移回词库" : "轻点加入句子")
        // ios-feel-9：词块 3pt 底座按压（与大按钮同款手感）。
        .buttonStyle(ChunkyChipStyle(
            ledgeColor: filled ? DuoColors.primaryDark : DuoColors.border,
            isCapsule: true
        ))
    }

    private func chipGhost(text: String) -> some View {
        Text(MathText.render(text))
            .duoFont(.subhead)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .foregroundStyle(.clear)
            .background(DuoColors.surfaceAlt.opacity(0.5), in: .capsule)
            // 底座样式给真词块加了 3pt 底边距，幽灵占位补齐防止货架抖动。
            .padding(.bottom, 3)
            .accessibilityHidden(true)
    }
}

/// wordOrder 正确答案的「人话」格式化：
/// 含英文/拉丁词块 → 空格连接；纯中文 → 直接连接。
enum WordOrderFormat {
    static func readableAnswer(_ answer: String) -> String {
        let parts = answer
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !parts.isEmpty else { return answer }
        let hasLatin = parts.contains { $0.range(of: "[A-Za-z]", options: .regularExpression) != nil }
        return parts.joined(separator: hasLatin ? " " : "")
    }
}

// MARK: - Matching (flash-green-and-vanish)

private struct MatchingQuestionView: View {
    let question: Question
    let answer: String
    let phase: LessonRunnerView.QuestionPhase
    let onChange: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var activeRight: String? = nil
    @State private var matched: Set<String> = []          // left keys resolved & hidden
    @State private var activeLeft: String? = nil
    @State private var flashWrong: (left: String, right: String)? = nil
    @State private var shakeTrigger = 0

    private var leftKeys: [String] { correctMap.keys.sorted() }
    private var rightKeys: [String] { leftKeys.indices.map { String($0 + 1) } }

    private var correctMap: [String: String] { Grade.matchingPairs(question.answer) }

    var body: some View {
        let leftItems = Array(question.options.prefix(leftKeys.count))
        let rightItems = Array(question.options.dropFirst(leftKeys.count))

        return HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 10) {
                ForEach(leftKeys.indices, id: \.self) { i in
                    let key = leftKeys[i]
                    if !matched.contains(key) {
                        Button { if phase == .answering { tapLeft(key) } } label: {
                            matchTile(label: leftItems[safe: i] ?? "", side: .left, key: key)
                        }
                        .buttonStyle(ChunkyChipStyle(ledgeColor: tileLedge(side: .left, key: key), isCapsule: false))
                        .accessibilityAddTraits(activeLeft == key ? .isSelected : [])
                        .accessibilityHint("选择右边对应的一项")
                        .modifier(ShakeEffect(animatableData: CGFloat(flashWrong?.left == key ? shakeTrigger : 0)))
                    } else {
                        matchedGhost()
                    }
                }
            }
            VStack(spacing: 10) {
                ForEach(rightKeys.indices, id: \.self) { i in
                    let key = rightKeys[i]
                    let ownerLeft = matched.first { correctMap[$0] == key }
                    if ownerLeft == nil {
                        Button { if phase == .answering { tapRight(key) } } label: {
                            matchTile(label: rightItems[safe: i] ?? "", side: .right, key: key)
                        }
                        .buttonStyle(ChunkyChipStyle(ledgeColor: tileLedge(side: .right, key: key), isCapsule: false))
                        .accessibilityAddTraits(activeRight == key ? .isSelected : [])
                        .accessibilityHint("选择左边对应的一项")
                        .modifier(ShakeEffect(animatableData: CGFloat(flashWrong?.right == key ? shakeTrigger : 0)))
                    } else {
                        matchedGhost()
                    }
                }
            }
        }
    }

    private enum Side { case left, right }

    private func tapLeft(_ key: String) {
        guard flashWrong == nil else { return }
        if let right = activeRight { match(left: key, right: right); return }
        HapticEngine.shared.tap(); SFXEngine.shared.play(.tap)
        activeLeft = (activeLeft == key) ? nil : key
    }

    private func tapRight(_ key: String) {
        guard flashWrong == nil else { return }
        if let left = activeLeft { match(left: left, right: key); return }
        HapticEngine.shared.tap(); SFXEngine.shared.play(.tap)
        activeRight = (activeRight == key) ? nil : key
    }

    private func match(left: String, right: String) {
        if correctMap[left] == right {
            // Correct pair — flash green, then vanish both tiles.
            // ios-feel-10：配对成功播上行双音，每多配一对整体升一级音高。
            HapticEngine.shared.correct()
            SFXEngine.shared.play(.pairMatch, pitchStep: matched.count)
            withAnimation(reduceMotion ? nil : Motion.reveal) {
                _ = matched.insert(left)
                activeLeft = nil
                activeRight = nil
            }
            if matched.count == leftKeys.count { commitAllMatched() }
        } else {
            // Wrong — flash red + shake, then deselect.
            HapticEngine.shared.wrong()
            flashWrong = (left, right)
            withAnimation(reduceMotion ? nil : .linear(duration: 0.4)) { shakeTrigger += 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                flashWrong = nil
                activeLeft = nil
                activeRight = nil
            }
        }
    }

    /// When every pair is matched, hand the grader the canonical string.
    private func commitAllMatched() {
        let text = leftKeys.compactMap { k in correctMap[k].map { "\(k)-\($0)" } }.joined(separator: ",")
        onChange(text)
    }

    /// 方块底座颜色：跟着激活 / 错误状态换色，底座与描边一体。
    private func tileLedge(side: Side, key: String) -> Color {
        let isActive = side == .left ? activeLeft == key : activeRight == key
        let isWrong = (side == .left && flashWrong?.left == key) || (side == .right && flashWrong?.right == key)
        if isWrong { return DuoColors.dangerDark }
        if isActive { return DuoColors.secondaryDark }
        return DuoColors.border
    }

    private func matchedGhost() -> some View {
        RoundedRectangle(cornerRadius: Radius.card)
            .fill(DuoColors.surfaceAlt.opacity(0.4))
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .overlay {
                Image(systemName: "checkmark")
                    .font(.system(size: 16, weight: .heavy))
                    .foregroundStyle(DuoColors.primary.opacity(0.6))
            }
            // 补齐底座样式的 3pt 底边距，两列高度保持对齐。
            .padding(.bottom, 3)
    }

    private func matchTile(label: String, side: Side, key: String) -> some View {
        let isActive = side == .left ? activeLeft == key : activeRight == key
        let isWrong = (side == .left && flashWrong?.left == key) || (side == .right && flashWrong?.right == key)
        let border: Color = isWrong ? DuoColors.danger : (isActive ? DuoColors.secondary : DuoColors.border)
        let fill: Color = isWrong ? DuoColors.danger.opacity(0.14) : (isActive ? DuoColors.secondary.opacity(0.12) : DuoColors.surface)
        return Text(MathText.render(label))
            .duoFont(.subhead)
            .foregroundStyle(DuoColors.ink)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .frame(minHeight: 52)
            .background(fill, in: .rect(cornerRadius: Radius.card))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card)
                    .strokeBorder(border, lineWidth: isActive || isWrong ? 2.5 : 2)
            }
            .animation(Motion.press, value: isActive)
    }
}

// MARK: - Helpers

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// Minimal flow-row layout for chip rows.
struct FlowRow<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { WrappingHStack { content } }
}

private struct WrappingHStack: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineH: CGFloat = 0, totalW: CGFloat = 0
        for v in subviews {
            let natural = v.sizeThatFits(.unspecified)
            let s = natural.width > maxW ? v.sizeThatFits(.init(width: maxW, height: nil)) : natural
            if x + s.width > maxW { x = 0; y += lineH + 6; lineH = 0 }
            x += s.width + 8
            lineH = max(lineH, s.height)
            totalW = max(totalW, x)
        }
        return CGSize(width: maxW.isFinite ? maxW : totalW, height: y + lineH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxW = bounds.width
        var x = bounds.minX, y = bounds.minY, lineH: CGFloat = 0
        for v in subviews {
            let natural = v.sizeThatFits(.unspecified)
            let s = natural.width > maxW ? v.sizeThatFits(.init(width: maxW, height: nil)) : natural
            if x + s.width - bounds.minX > maxW { x = bounds.minX; y += lineH + 6; lineH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + 8
            lineH = max(lineH, s.height)
        }
    }
}
