import AVFAudio
import SwiftUI
import PencilKit

/// Keep the question, answers and context in one scroll view. The pinned
/// progress and action controls live outside so the keyboard never covers them.
struct PracticeQuestionView: View {
    let question: Question
    // Reserve this line for a change of mode, such as a retry or review.
    // The progress bar already carries the exact totals for VoiceOver.
    var context: String? = nil
    var retry = false
    var eliminating = false
    var showTools = true
    var mathDesk = false
    var guidance: String?
    var heartHint: String?
    private var guiding: Bool { guidance != nil }
    let answer: String
    let phase: LessonRunnerView.QuestionPhase
    let isCorrect: Bool?
    var onCompletePairs: ((String) -> Bool)? = nil
    let onChange: (String) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.answerMascot) private var answerMascot
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var readingPrompt: Bool
    @State private var showingHint = false
    @State private var showingTools = false
    @State private var sketch = PKDrawing()
    @State private var audioNotice: String?
    @Environment(\.colorScheme) private var colorScheme

    private var retryInk: Color {
        colorScheme == .dark ? DuoColors.bee : DuoColors.underWhite(DuoColors.fox)
    }

    // While coaching, show what the child chose without a misleading blue
    // checkmark or the other options disappearing behind the retry dock.
    private var lastChoice: String? {
        guard guiding else { return nil }
        if question.type == .trueFalse && (answer == "对" || answer == "错") {
            return answer == "对" ? "说得对" : "说得不对"
        }
        guard question.type == .choice, answer.count == 1,
              let key = answer.first?.asciiValue, key >= 65 else { return nil }
        return question.options[safe: Int(key) - 65]
    }

    // Follow the learner's selection, never the stored solution.
    private var selectionFocus: Double? {
        guard phase == .answering else { return nil }
        if question.type == .trueFalse {
            return answer == "对" ? -0.85 : answer == "错" ? 0.85 : nil
        }
        guard question.type == .choice,
              let key = answer.last?.asciiValue, key >= 65,
              Int(key - 65) < question.options.count else { return nil }
        if question.options.count == 3 && question.options.allSatisfy({ $0.count == 1 && $0.first?.isNumber == true })
            && (!eliminating || CampusScene(question: question) != nil) {
            return Double(key - 65) - 1
        }
        if StudyCoach.numericChoices(question) && eliminating {
            let order = question.options.indices.sorted {
                question.options[$0].localizedStandardCompare(question.options[$1]) == .orderedAscending
            }
            guard let column = order.firstIndex(of: Int(key - 65)) else { return nil }
            return Double(column) * 2 / Double(max(order.count - 1, 1)) - 1
        }
        return (key - 65).isMultiple(of: 2) ? -0.85 : 0.85
    }

    // Keep the prompt near the top. Give a short set of answers more of
    // the space within thumb reach, leaving room for the feedback dock.
    private func exerciseLayout(size: CGSize, split: Bool, wide: Bool, compact: Bool) -> AnyLayout {
        if split { return AnyLayout(HStackLayout(alignment: .center, spacing: 40)) }
        if wide || typeSize.isAccessibilitySize {
            return AnyLayout(VStackLayout(alignment: .leading, spacing: wide ? 32 : 20))
        }
        let picture = question.practiceMode == .numberPicture && !guiding && !eliminating
        let campus = CampusScene(question: question) != nil
        let weight: CGFloat
        if picture {
            weight = 0.46
        } else if campus {
            weight = 0.56
        } else if question.type == .matching {
            weight = 0.52
        } else if question.type == .choice || question.type == .trueFalse {
            weight = 0.72
        } else {
            weight = 0
        }
        let insets: CGFloat = (compact ? 4 : 12) + ExerciseColumn.bottomInset
        return AnyLayout(ExerciseColumn(height: size.height - insets, spacing: compact ? 10 : 20,
                                        weight: weight, maxExtra: picture ? 52 : campus ? 36 : 116,
                                        spreadPicture: picture))
    }

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 620
            let tall = wide && geometry.size.height > 860
            let showMascot = !typeSize.isAccessibilitySize && question.question.count <= (wide ? 90 : 52)
            ScrollView {
                let split = geometry.size.width >= 850 && geometry.size.width > geometry.size.height && !typeSize.isAccessibilitySize
                // Keep the same board size when feedback or a keyboard changes height.
                let compact = geometry.size.width < 390 && !typeSize.isAccessibilitySize
                let viewport = CGSize(width: geometry.size.width,
                                      height: max(0, geometry.size.height - geometry.safeAreaInsets.bottom))
                let layout = exerciseLayout(size: viewport, split: split, wide: wide, compact: compact)
                layout {
                    VStack(alignment: .leading, spacing: wide ? 28 : compact ? 6 : 16) {
                        VStack(alignment: .leading, spacing: 8) {
                            let readingFeedback = typeSize.isAccessibilitySize && (phase == .checked || guiding)
                            if !readingFeedback, let context {
                                HStack(spacing: 6) {
                                    if retry {
                                        Image(systemName: "arrow.clockwise")
                                            .font(.system(size: 15, weight: .heavy))
                                            .foregroundStyle(retryInk)
                                            .accessibilityHidden(true)
                                    }
                                    Text(context).duoFont(.caption, weight: .bold)
                                        .foregroundStyle(retry ? retryInk : DuoColors.inkMuted)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            let instruction = instructionTitle
                            // Reserve the same tool slots in all phases. Grading should
                            // not push the question into another row on a small phone.
                            let toolWidth: CGFloat = 110 + (mathDesk || wide ? 52 : 0) +
                                (showTools && question.numberTask == nil ? 52 : 0)
                            let stacked = typeSize > .xLarge || geometry.size.width < 355 ||
                                CGFloat(instruction.count) * 21 + toolWidth + 46 > geometry.size.width
                            let heading = stacked
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                : AnyLayout(HStackLayout(spacing: 6))
                            heading {
                                if !readingFeedback {
                                    Text(instruction)
                                        .duoFont(.heading, weight: .heavy)
                                        .foregroundStyle(DuoColors.ink)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .accessibilityAddTraits(.isHeader)
                                        .accessibilityFocused($readingPrompt)
                                }
                                HStack(spacing: 3) {
                                    if showTools && question.numberTask == nil {
                                        Button {
                                            AudioPlayer.shared.stop()
                                            HapticEngine.shared.tap()
                                            SFXEngine.shared.play(.tap)
                                            showingHint = true
                                        } label: {
                                            Image(systemName: "lightbulb.fill")
                                                .font(.system(size: 21, weight: .semibold))
                                                .foregroundStyle(DuoColors.inkMuted)
                                                .frame(width: 44, height: 44)
                                                .contentShape(Rectangle())
                                        }.buttonStyle(StudyPressStyle()).accessibilityLabel("查看提示")
                                        .accessibilityIdentifier("show-hint")
                                        .opacity(guiding || phase == .checked ? 0 : 1)
                                        .disabled(guiding || phase == .checked)
                                    }
                                    if mathDesk || wide {
                                        Button {
                                            HapticEngine.shared.tap()
                                            SFXEngine.shared.play(.tap)
                                            showingTools.toggle()
                                        } label: {
                                            Image(systemName: showingTools ? "pencil.slash" : "pencil.and.ruler.fill")
                                                .foregroundStyle(showingTools ? DuoColors.linkInk : DuoColors.inkMuted)
                                                .font(.system(size: 19, weight: .bold))
                                                .frame(width: 44, height: 44)
                                                .contentShape(Rectangle())
                                        }.buttonStyle(StudyPressStyle()).accessibilityLabel(showingTools ? "收起草稿" : "打开草稿与教具")
                                        .accessibilityIdentifier("study-desk")
                                        .opacity(guiding || phase == .checked ? 0 : 1)
                                        .disabled(guiding || phase == .checked)
                                    }
                                    PromptAudioControls(question: question, notice: $audioNotice)
                                }
                            }
                            if let audioNotice {
                                Text(audioNotice)
                                    .duoFont(.caption, weight: .semibold)
                                    .foregroundStyle(DuoColors.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .accessibilityIdentifier("question-audio-notice")
                            }
                        }
                        if showMascot {
                            HStack(spacing: 16) {
                                let verdict = phase == .checked ? isCorrect : nil
                                MascotView(mood: verdict == true ? .cheer : (retry && verdict == nil ? .wave : .think),
                                           size: split ? (tall ? 172 : 142) : tall ? 184 : wide ? 140 : compact ? 70 : 88,
                                           reactTo: retry && verdict == true && answerMascot.promptVisible
                                               ? .levelup : answerMascot.reaction(correct: verdict, inPrompt: true),
                                           reactKey: answerMascot.key(checked: verdict != nil), narrates: true, focus: selectionFocus)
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
                        if !guiding && split && showingTools && phase == .answering {
                            StudyDesk(math: mathDesk, ink: $sketch)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 14) {
                        if let scene = CampusScene(question: question) {
                            // Reserve room for the graded answer above the feedback bar.
                            // Width stays fixed when the bottom controls change height.
                            CampusBoard(scene: scene, locked: phase == .checked || guiding,
                                        deskHeight: min(226, 154 + max(0, geometry.size.width - 390) * 1.8))
                        } else if let count = CountingBoard.parse(question.question) {
                            CountingBoard(symbols: count.symbols, locked: phase == .checked)
                        }
                        if let lastChoice {
                            previousAnswer(lastChoice)
                        } else if CampusScene(question: question) != nil {
                            ChoiceQuestionView(question: question, answer: answer, phase: phase, isCorrect: isCorrect, onChange: onChange)
                        } else if eliminating && StudyCoach.numericChoices(question) {
                            QuantityRail(question:question,answer:answer,checked:phase == .checked,onChange:onChange)
                        } else if eliminating {
                            EliminationBoard(question: question, locked: phase == .checked, onChange: onChange)
                        } else {
                            QuestionRendererView(question: question, answer: answer, phase: phase,
                                                 isCorrect: isCorrect, onCompletePairs: onCompletePairs, onChange: onChange)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .environment(\.compactMathTools, compact)
                    .disabled(guiding)
                    .modifier(GuidanceNote(text: guidance, heartHint: lastChoice == nil ? heartHint : nil))
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: split ? 1080 : LearningLayout.contentWidth - 40)
                .padding(.horizontal, LearningLayout.pagePadding)
                .padding(.top, wide ? 32 : compact ? 4 : 12)
                .padding(.bottom, ExerciseColumn.bottomInset)
                .id(ChoiceFeedbackReveal.answers)
                .frame(minHeight: wide ? geometry.size.height * 0.9 : 0)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .modifier(ChoiceFeedbackReveal(
                focusPhrase: question.type == .wordOrder || question.practiceMode == .spelling || question.practiceMode == .characters,
                checkedHeight: phase == .checked || guiding
                    ? geometry.size.height - geometry.safeAreaInsets.bottom : nil
            ))
            .onAppear { readingPrompt = true }
            .onChange(of: phase) { _, _ in audioNotice = nil }
            .sheet(isPresented: $showingHint) { HintPage(question: question) }
            .sheet(isPresented: Binding(get: {
                showingTools && !(geometry.size.width >= 850 && geometry.size.width > geometry.size.height && !typeSize.isAccessibilitySize)
            }, set: { showingTools = $0 })) {
                NavigationStack {
                    ScrollView {
                        VStack(spacing:16) {
                            Text(MathText.render(question.question)).duoFont(.body).foregroundStyle(DuoColors.ink)
                            StudyDesk(math: mathDesk, ink: $sketch)
                        }.padding()
                    }.navigationTitle("我的草稿").navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            Button("完成") { StudyActionFeedback.perform { showingTools = false } }.tint(DuoColors.linkInk)
                        }
                }.presentationDetents([.large])
            }
        }
        .task { await SFXEngine.shared.prepareAnswerSounds() }
    }

    private func previousAnswer(_ lastChoice: String) -> some View {
        let horizontal = lastChoice.count <= 6 && typeSize <= .xLarge
        let line = horizontal ? AnyLayout(HStackLayout(spacing: 14)) :
            AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        return VStack(spacing: 6) {
            line {
                Text("刚才选了")
                    .duoFont(.body, weight: .bold).foregroundStyle(DuoColors.inkMuted)
                Text(MathText.render(lastChoice))
                    .duoFont(horizontal ? .heading : .body, weight: .bold)
                    .foregroundStyle(DuoColors.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(DuoColors.retryFill, in: .rect(cornerRadius: Radius.control))
                    .transition(reduceMotion ? .identity : .offset(x: -5).combined(with: .opacity))
                    .accessibilityIdentifier("previous-answer")
            }
            if let heartHint {
                Text(heartHint)
                    .duoFont(.caption, weight: .bold)
                    .foregroundStyle(DuoColors.retryInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("lesson-heart-hint")
            }
        }
        .frame(maxWidth: .infinity, alignment: horizontal ? .center : .leading)
        .padding(.vertical, 8)
    }

    private var instructionTitle: String {
        if let scene = CampusScene(question: question) { return scene == .desks ? "数课桌" : "排第几" }
        if eliminating { return StudyCoach.numericChoices(question) ? "选一个数" : "排除错项" }
        if SchoolFloors.matches(question) { return typeSize > .xLarge ? "选出答案" : "选楼层" }
        if question.practiceMode == .original {
            switch question.type {
            case .choice: return Grade.multiChoice(question) == nil ? "选一选" : "选出所有答案"
            case .matching: return "配一配"
            case .wordOrder: return "排一排"
            default: break
            }
        }
        return question.instruction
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
        let text = switch question.practiceMode {
        case .cloze: "点一下合适的词，或长按后拖进空格。"
        case .punctuation: "读一读，把标点放回句子里。"
        default: MathText.render(CountingBoard.parse(question.question)?.prompt ?? question.question)
        }
        return Text(text)
            .duoFont(question.question.count > 24 ? .subhead : .heading, weight: .semibold)
            .foregroundStyle(DuoColors.ink)
            .lineSpacing(5)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Keep the coaching copy next to the selected answer. It can grow and
/// scroll with the question without displacing the retry button.
private struct GuidanceNote: ViewModifier {
    let text: String?
    let heartHint: String?
    @AccessibilityFocusState private var focused: Bool

    func body(content: Content) -> some View {
        VStack(spacing: 12) {
            content
            if let text {
                VStack(spacing: 5) {
                    Text(MathText.render(text))
                        .duoFont(.body, weight: .semibold)
                        .foregroundStyle(DuoColors.ink)
                        .lineSpacing(3)
                        .accessibilityIdentifier("guided-hint")
                        .accessibilityFocused($focused)
                    if let heartHint {
                        Text(heartHint)
                            .duoFont(.caption, weight: .bold)
                            .foregroundStyle(DuoColors.retryInk)
                            .accessibilityIdentifier("lesson-heart-hint")
                    }
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .onAppear { focused = true }
            }
        }
    }
}

/// A vertical pair of independently measured regions. Spend only spare
/// height on separation. A long question retains its natural scroll height.
private struct ExerciseColumn: Layout {
    static let bottomInset: CGFloat = 24
    let height: CGFloat
    let spacing: CGFloat
    let weight: CGFloat
    let maxExtra: CGFloat
    let spreadPicture: Bool

    private func measure(width: CGFloat?, subviews: Subviews) -> (sizes: [CGSize], gap: CGFloat) {
        let widthProposal = ProposedViewSize(width: width.flatMap { $0.isFinite ? $0 : nil }, height: nil)
        var sizes = subviews.map { $0.sizeThatFits(widthProposal) }
        let used = sizes.reduce(CGFloat.zero) { $0 + $1.height }
        // The viewport already excludes the current footer. Give back the
        // flexible gap first when an explanation or a verdict needs room.
        let surplus = max(0, height - used - spacing)
        // Share spare room on both sides of the illustration. The spacer
        // within the picture group absorbs its share, keeping the illustration
        // near the prompt when the check button becomes a taller verdict.
        if spreadPicture, sizes.count == 2 {
            sizes[1].height += min(60, surplus * 0.42)
        }
        return (sizes, spacing + min(maxExtra, surplus * weight))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (sizes, gap) = measure(width: proposal.width, subviews: subviews)
        let width = sizes.map(\.width).max() ?? 0
        return CGSize(width: width, height: sizes.reduce(gap) { $0 + $1.height })
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (sizes, gap) = measure(width: bounds.width, subviews: subviews)
        var y = bounds.minY
        for (view, size) in zip(subviews, sizes) {
            view.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: size.height))
            y += size.height + gap
        }
    }
}

/// The feedback dock changes the available height after grading. Follow that
/// change too, so the lower row stays above the dock even on a small phone.
private struct ChoiceFeedbackReveal: ViewModifier {
    static let answers = "graded-choices"
    static let phrase = "graded-phrase"
    let focusPhrase: Bool
    let checkedHeight: CGFloat?
    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.task(id: checkedHeight) {
                guard let checkedHeight, checkedHeight > 0 else { return }
                // A grid can fit before the dock expands. Let the scroll view
                // adopt its new bounds before asking it to move.
                await Task.yield()
                guard !Task.isCancelled else { return }
                var alignment = Transaction(animation: nil)
                alignment.disablesAnimations = true
                withTransaction(alignment) {
                    if focusPhrase {
                        proxy.scrollTo(Self.phrase, anchor: .center)
                    } else {
                        proxy.scrollTo(Self.answers, anchor: .bottom)
                    }
                }
            }
        }
    }
}

struct AnswerCheckLabel: View {
    let question: Question
    let ready: Bool
    var eliminating = false

    private var hint: String? {
        if CampusScene(question: question) == nil && eliminating { return StudyCoach.numericChoices(question) ? "点选一个数" : "只保留一个答案" }
        switch question.practiceMode {
        case .equalSums: return "选满两个算式"
        case .placeValue: return "拨动数位"
        case .numberRecall: return "输入算出的数"
        case .comparison: return "填入比较符号"
        case .counters: return "点格子摆圆片"
        case .cloze, .punctuation, .singleTile: return "把答案放进空格"
        case .compass: return "点一下方向"
        case .spelling, .characters: return "拼完整再检查"
        default: break
        }
        if question.type == .wordOrder { return "排好所有词块" }
        return nil
    }

    var body: some View {
        // Keep the ordinary CTA stable. Only spell out a special prerequisite.
        Text(ready ? "检查答案" : hint ?? "检查答案")
    }
}

extension Question {
    func isCompletePairing(_ value: String) -> Bool {
        guard type == .matching, !options.isEmpty, options.count.isMultiple(of: 2) else { return false }
        let pairs = Grade.matchingPairs(value)
        let count = options.count / 2
        guard value.split(separator: ",", omittingEmptySubsequences: false).count == count,
              pairs.count == count,
              Set(pairs.values) == Set((1...count).map { String($0) }) else { return false }
        return Grade.gradeAnswer(question: self, userAnswer: value)
    }

    func canSubmit(_ value: String) -> Bool {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if practiceMode == .numberRecall { return Self.wholeNumber(value) != nil }
        if type == .wordOrder {
            return value.filter { $0 == "," }.count == options.joined(separator: ",").filter { $0 == "," }.count || value == answer
        }
        if value == "." && answerKeyboard == .decimalPad { return false }
        return true
    }

    var instruction: String {
        if let scene = CampusScene(question: self) { return scene.instruction }
        if practiceMode == .numberPicture, let picture = numberTask?.visual {
            return picture.kind == "count" ? "数一数" : picture.kind == "share" ? "分一分" : "比一比"
        }
        if let title = practiceMode.title { return title }
        switch type {
        case .trueFalse: return "判断对错"
        case .choice:
            if Grade.multiChoice(self) != nil { return "选出所有正确答案" }
            if SchoolFloors.matches(self) { return "点一点正确的楼层" }
            return "选择正确答案"
        case .fillBlank, .fillBlankText: return "填写答案"
        case .calculation: return "算一算"
        case .wordOrder: return "按顺序排一排"
        case .matching: return "找出对应的两项"
        case .wordProblem: return "解答应用题"
        }
    }

    var feedbackAnswer: String {
        if practiceMode == .equalSums {
            return sumChoices.filter { String($0.total) == answer }.map(\.label).joined(separator: " 和 ") + "，结果都是 " + answer
        }
        switch type {
        case .wordOrder: return WordOrderFormat.readableAnswer(answer)
        case .choice:
            if let labels = Grade.multiChoice(self) {
                return options.enumerated().compactMap { i, item in
                    labels.contains(String(UnicodeScalar(65 + i)!)) ? item : nil
                }.joined(separator: "\n")
            }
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
    var onCompletePairs: ((String) -> Bool)? = nil
    let onChange: (String) -> Void

    var body: some View {
        switch question.practiceMode {
        case .original, .listenPairs: original
        case .numberPicture:
            if let task = question.numberTask {
                VStack(spacing: 0) {
                    PictureBoard(task: task, locked: phase == .checked)
                    Spacer(minLength: 14)
                    ChoiceQuestionView(question: question, answer: answer, phase: phase, isCorrect: isCorrect, onChange: onChange)
                }
            }
        case .numberRecall:
            FillBlankQuestionView(question: question, answer: answer, phase: phase, isCorrect: isCorrect, onChange: onChange, keyboard: .numberPad)
        case .spelling, .characters:
            WordOrderQuestionView(question: question, answer: answer, phase: phase, isCorrect: isCorrect, onChange: onChange)
        default:
            PracticeBoard(question: question, answer: answer, locked: phase == .checked,
                          verdict: phase == .checked ? isCorrect : nil, onChange: onChange)
        }
    }

    @ViewBuilder private var original: some View {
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
            WordOrderQuestionView(question: question, answer: answer, phase: phase, isCorrect: isCorrect, onChange: onChange)
        case .matching:
            MatchingQuestionView(question: question, answer: answer, phase: phase,
                                 onCompletePairs: onCompletePairs, onChange: onChange)
        }
    }
}

// MARK: - Choice

/// A direct request can play once even when automatic speech is muted.
private struct PromptAudioControls: View {
    let question: Question
    @Binding var notice: String?
    @State private var promptRun: Int?
    @State private var slowRun: Int?
    @ObservedObject private var player = AudioPlayer.shared
    @ObservedObject private var settings = SettingsStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let speaking = player.spokenQuestion == question.question
        let slow = speaking && player.currentRunId == slowRun
        HStack(spacing: 4) {
            Button {
                if speaking { player.stop() } else { play(slow: false) }
            } label: {
                Group {
                    if speaking {
                        Image(systemName: "waveform")
                            .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
                            .font(.system(size: 20, weight: .bold))
                    } else {
                        Text("听题").duoFont(.body, weight: .heavy)
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                }
                .foregroundStyle(DuoColors.linkInk).frame(width: 48, height: 44)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("tts-play")
            .accessibilityValue(speaking ? (slow ? "正在慢速朗读" : "正在朗读") : "")
            .accessibilityLabel(speaking ? "停止朗读" : settings.isMuted ? "只听这一题" : "朗读题目")
            Capsule().fill(DuoColors.selectedBorder).frame(width: 1.5, height: 20)
            Button {
                if slow { player.stop() } else { play(slow: true) }
            } label: {
                Image(systemName: slow ? "stop.fill" : "tortoise.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(DuoColors.linkInk).frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("question-slow")
            .accessibilityLabel(slow ? "停止慢速朗读" : "慢速朗读这一题")
        }
        .buttonStyle(StudyPressStyle())
        .background(DuoColors.selectedFill, in: Capsule())
        .background(Capsule().fill(DuoColors.selectedBorder).offset(y: 3))
        .padding(.bottom, 3)
        .onChange(of: player.failedSpeechRun) { _, run in
            guard let run, run == promptRun || player.failedPrompt == question.question else { return }
            notice = "这道题的录音暂时不可用，可以继续看题。"
        }
    }

    private func play(slow: Bool) {
        // Only an explicit playback request warrants a volume hint. Never
        // adjust system volume, audio routes or the classroom preference.
        player.narrate(text: question.question, path: question.audio?.question, slow: slow, preview: true)
        promptRun = player.currentRunId
        slowRun = slow ? player.currentRunId : nil
        notice = AVAudioSession.sharedInstance().outputVolume == 0 ? "媒体音量为零，调高音量后再听" : nil
    }
}

/// Keep quantities and their units together on short answer tiles.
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
                        .shadow(color: state.ledgeColor.opacity(0.4), radius: 0, y: 2)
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

/// Only the submitted answer moves. Highlighting an unchosen solution must
/// never look like a reward for a miss, including partial multiple choice.
private struct GradedAnswerMotion: ViewModifier {
    let verdict: Bool?
    @Environment(\.accessibilityReduceMotion) private var reduced

    func body(content: Content) -> some View {
        let result = reduced ? nil : verdict
        let retry = result == false
        let success = result == true
        content.keyframeAnimator(initialValue: CGFloat.zero, trigger: result) { view, delta in
            view.scaleEffect(success ? 1 + delta * 0.004 : 1)
                .offset(x: retry ? delta : 0, y: success ? -delta : 0)
        } keyframes: { _ in
            CubicKeyframe(retry ? -4 : -0.8, duration: 0.045)
            CubicKeyframe(retry ? 3 : 3.6, duration: 0.080)
            CubicKeyframe(retry ? -1.2 : -0.4, duration: 0.080)
            CubicKeyframe(0, duration: 0.065)
        }
    }
}

private struct ChoiceQuestionView: View {
    let question: Question
    let answer: String
    let phase: LessonRunnerView.QuestionPhase
    let isCorrect: Bool?
    let onChange: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.compactMathTools) private var compact

    private var tiled: Bool {
        !typeSize.isAccessibilitySize && [2, 4].contains(question.options.count)
            && question.options.allSatisfy { $0.count <= 5 }
    }

    var body: some View {
        let shortNumbers = question.options.count <= 3 && question.options.allSatisfy { $0.count == 1 && $0.first?.isNumber == true }
        let row = shortNumbers || (question.practiceMode == .numberPicture && typeSize <= .xLarge)
        let pictureKeys = shortNumbers && !compact && typeSize <= .xLarge && question.practiceMode == .numberPicture
        let compactVerdict = compact && tiled
        let columns = Array(repeating: GridItem(.flexible(), spacing: row ? 10 : 14), count: row ? question.options.count : tiled ? 2 : 1)
        LazyVGrid(columns: columns, spacing: compactVerdict ? 10 : 14) {
            ForEach(Array(question.options.enumerated()), id: \.offset) { i, opt in
                let letter = letterFor(i)
                let multiple = Grade.multiChoice(question) != nil
                let isSelected = answer.uppercased().components(separatedBy: "、").contains(letter)
                let state = cardState(letter: letter, isSelected: isSelected)
                let reacted = isSelected && (state == .wrong || (state == .correct && isCorrect == true))

                Button {
                    guard phase == .answering else { return }
                    let deselecting = multiple && isSelected
                    HapticEngine.shared.tap()
                    SFXEngine.shared.play(deselecting ? .remove : .place, pitchStep: i)
                    withAnimation(reduceMotion ? nil : Motion.press) {
                        onChange(multiple ? Grade.toggling(letter, in: answer) : letter)
                    }
                    AudioPlayer.shared.playOption(question, index: i, deselecting: deselecting)
                } label: {
                    HStack(spacing: 10) {
                        if !tiled && !row {
                            Text(letter).duoNumeral(.caption)
                                .frame(width: 28, height: 28)
                                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(state.ledgeColor, lineWidth: 2) }
                                .accessibilityHidden(true)
                        }
                        if row {
                            Text(opt == "够，还有剩下" ? "有多余" : opt)
                                .duoNumeral(shortNumbers ? .title : .subhead)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity).fixedSize(horizontal: false, vertical: true)
                        } else if tiled {
                            AnswerTileLabel(text: MathText.render(opt), state: state)
                        } else {
                            Text(MathText.render(opt))
                                .duoFont(.subhead)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            ZStack { lessonChoiceMark(for: state) }.frame(width: 22, height: 22)
                        }
                    }
                    .frame(minHeight: tiled && !compactVerdict ? 84 : pictureKeys ? 76 : row && !compact ? 52 : 44)
                    .optionCard(state: state)
                    .overlay(alignment: .topTrailing) {
                        if tiled || row && shortNumbers {
                            lessonChoiceMark(for: state)
                                .scaleEffect(row ? 0.85 : 1)
                                .padding(row ? 4 : 6)
                                .transition(reduceMotion ? .identity : .scale(scale: 0.7).combined(with: .opacity))
                                .accessibilityHidden(true)
                        }
                    }
                }
                .accessibilityLabel(MathText.render(opt))
                .buttonStyle(OptionCardButtonStyle(state: state))
                .disabled(phase == .checked)
                .modifier(GradedAnswerMotion(verdict: reacted ? isCorrect : nil))
                .accessibilityIdentifier("answer-option-\(letter)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityValue(optionA11yValue(for: state))
            }
        }
    }

    private func cardState(letter: String, isSelected: Bool) -> OptionCardState {
        guard phase == .checked else { return isSelected ? .selected : .default }
        if Grade.multiChoice(question)?.contains(letter) == true ||
            Grade.gradeAnswer(question: question, userAnswer: letter) { return .correct }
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
func lessonChoiceMark(for state: OptionCardState) -> some View {
    switch state {
    case .selected:
        Image(systemName: "record.circle.fill")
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
    var body: some View {
        HStack(spacing: 16) {
            tile("对")
            tile("错")
        }
    }

    private func tile(_ value: String) -> some View {
        let isSelected = answer == value
        let state = tfCardState(value: value, isSelected: isSelected)
        return Button {
            guard phase == .answering else { return }
            HapticEngine.shared.tap()
            SFXEngine.shared.play(.place, pitchStep: value == "对" ? 1 : 0)
            withAnimation(reduceMotion ? nil : Motion.press) { onChange(value) }
        } label: {
            Text(value == "对" ? "说得对" : "说得不对")
                .duoFont(.heading, weight: .bold)
                .multilineTextAlignment(.center)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity, minHeight: 84)
                .optionCard(state: state)
                .overlay(alignment: .topTrailing) {
                    lessonChoiceMark(for: state)
                        .padding(6)
                        .accessibilityHidden(true)
                }
        }
        .buttonStyle(OptionCardButtonStyle(state: state))
        .disabled(phase == .checked)
        .modifier(GradedAnswerMotion(verdict: isSelected && phase == .checked ? isCorrect : nil))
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
    @Environment(\.compactMathTools) private var compact
    @State private var showClues = false
    private var isNumeric: Bool { keyboard == .decimalPad || keyboard == .numberPad }
    private var isRecall: Bool { keyboard == .numberPad && question.type == .choice }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var state: OptionCardState {
        guard phase == .checked else { return answer.isEmpty ? .default : .selected }
        return (isCorrect ?? false) ? .correct : .wrong
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: compact ? 6 : 14) {
            if isRecall && phase == .answering {
                if showClues {
                    FlowRow {
                        ForEach(question.options, id: \.self) { option in
                            Button {
                                editing = false
                                HapticEngine.shared.tap()
                                SFXEngine.shared.play(.place)
                                onChange(option)
                            } label: {
                                Text(option).duoNumeral(.subhead)
                                    .foregroundStyle(DuoColors.linkInk)
                                    .padding(.horizontal, 12)
                                    .frame(minWidth: 48, minHeight: 44)
                                    .background(answer == option ? DuoColors.selectedFill : DuoColors.canvas, in: Capsule())
                                    .overlay { Capsule().strokeBorder(DuoColors.selectedBorder, lineWidth: 2) }
                            }
                            .buttonStyle(ChunkyChipStyle())
                            .accessibilityIdentifier("hint-" + option)
                        }
                    }
                } else {
                    Button {
                        editing = false
                        showClues = true
                        HapticEngine.shared.tap()
                        SFXEngine.shared.play(.tap)
                    } label: {
                        Label("需要提示？看看选项", systemImage: "lightbulb.fill")
                            .duoFont(.subhead).foregroundStyle(DuoColors.linkInk)
                            .frame(minHeight: 44)
                    }.buttonStyle(StudyPressStyle()).accessibilityIdentifier("show-options")
                }
            }
            field
                .onAppear {
                    if isRecall && StudyPlan.needsSupport(question, history: ProgressStore.shared.progress.skillHistory ?? [:]) {
                        showClues = true
                    }
                }
            if isNumeric && !editing && phase == .answering
                && !MathTool.usesTrack(question) && !typeSize.isAccessibilitySize {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: compact ? 6 : 10) {
                    ForEach(["1","2","3","4","5","6","7","8","9", isRecall ? "清空" : ".","0","⌫"], id: \.self) { key in
                        numberKey(key)
                    }
                }
                .frame(maxWidth: 420)
            }
        }
    }

    private func numberKey(_ key: String) -> some View {
        let erase = key == "⌫"
        let blocked = erase || key == "清空" ? answer.isEmpty : (key == "." && answer.contains(".")) || (isRecall && answer.count >= 6)
        return Button {
            HapticEngine.shared.tap()
            if erase || key == "清空" { SFXEngine.shared.play(.remove) }
            if key == "清空" { onChange("") }
            else if erase { onChange(String(answer.dropLast())) }
            else { onChange(answer.isEmpty && key == "." ? "0." : answer + key) }
        } label: {
            Group {
                if erase { Image(systemName: "delete.left.fill") }
                else { Text(key).duoNumeral(.heading) }
            }
            .frame(maxWidth: .infinity, minHeight: compact ? 44 : 50)
            .foregroundStyle(erase ? DuoColors.linkInk : DuoColors.ink)
            .background(erase ? DuoColors.selectedFill : DuoColors.canvas, in: .rect(cornerRadius: Radius.card))
            .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(DuoColors.border, lineWidth: 2) }
        }
        .buttonStyle(ChunkyChipStyle(isCapsule: false))
        .disabled(blocked).opacity(blocked ? 0.46 : 1)
        .accessibilityLabel(erase ? "删除一位" : key == "." ? "小数点" : key)
    }

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: isNumeric ? "number" : "pencil")
                .foregroundStyle(editing ? DuoColors.linkInk : DuoColors.inkMuted)
                .accessibilityHidden(true)
            TextField(
                isNumeric ? "输入数字" : "在这里作答",
                text: Binding(get: { answer }, set: { value in
                    guard phase == .answering, value != answer,
                          !isRecall || value.isEmpty || Question.wholeNumber(value) != nil else { return }
                    // Only edits made through the text field need a sound here.
                    // The keypad, hints and clear button own their feedback.
                    SFXEngine.shared.play(value.count < answer.count ? .remove : .tap)
                    onChange(value)
                }),
                prompt: Text(isNumeric ? "输入数字" : "在这里作答")
                    .foregroundStyle(DuoColors.inkMuted)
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
            if phase == .answering && !answer.isEmpty {
                Button {
                    SFXEngine.shared.play(.remove)
                    onChange("")
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(DuoColors.inkMuted)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(StudyPressStyle())
                .accessibilityLabel("清空答案")
            }
        }
        .frame(minHeight: compact ? 44 : 48)
        .padding(.horizontal, 14)
        .padding(.vertical, compact ? 2 : 6)
        .background(fieldBackground, in: .rect(cornerRadius: Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card)
                .strokeBorder(editing ? DuoColors.secondary : fieldBorder, lineWidth: editing ? 3 : 2)
        }
        .modifier(GradedAnswerMotion(verdict: phase == .checked ? isCorrect : nil))
        .disabled(phase == .checked)
        .animation(reduceMotion ? nil : Motion.reveal, value: state)
    }

    private var fieldBackground: Color {
        switch state {
        case .correct: return DuoColors.correctChoice
        case .wrong:   return DuoColors.wrongFill
        case .selected: return DuoColors.selectedFill
        default:       return DuoColors.canvas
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
    let isCorrect: Bool?
    let onChange: (String) -> Void

    private var phrase: OptionCardState {
        guard phase == .checked, let isCorrect else { return .selected }
        return isCorrect ? .correct : .wrong
    }
    private var phraseInk: Color {
        phrase == .correct ? DuoColors.successInk : phrase == .wrong ? DuoColors.errorInk : DuoColors.linkInk
    }
    private var phraseFill: Color {
        phrase == .correct ? DuoColors.correctChoice : phrase == .wrong ? DuoColors.wrongFill : DuoColors.selectedFill
    }

    private var spelling: Bool { question.type == .fillBlankText }
    private var bank: [String] { spelling ? question.spellingBank : question.options }
    private var required: Int { spelling ? question.answer.count : bank.count }

    @State private var picked: [Int] = []
    @Namespace private var ns
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .headline) private var wordHeight: CGFloat = 46
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("\(picked.count) / \(required)")
                        .monospacedDigit()
                        .accessibilityLabel("已排 \(picked.count) 个，共 \(required) 个")
                        .contentTransition(reduceMotion ? .identity : .numericText())
                    Spacer()
                    Button {
                        if let last = picked.last { unpick(last) }
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(StudyPressStyle())
                    .accessibilityLabel("撤回")
                    .disabled(picked.isEmpty || phase == .checked)
                    .opacity(picked.isEmpty || phase == .checked ? 0.42 : 1)
                }
                .duoFont(.body, weight: .bold)
                .foregroundStyle(phase == .checked ? phraseInk : DuoColors.inkMuted)
                FlowRow(rowSpacing: 17) {
                    ForEach(picked, id: \.self) { i in
                        chip(text: bank[i], filled: true) {
                            if phase == .answering { unpick(i) }
                        }
                        .matchedGeometryEffect(id: i, in: ns)
                        .transaction { if reduceMotion { $0.disablesAnimations = true } }
                        .draggable("word-\(i)")
                        .dropDestination(for: String.self) { tokens, _ in
                            guard phase == .answering, let token = tokens.first, token.hasPrefix("word-"),
                                  let source = Int(token.dropFirst(5)), let from = picked.firstIndex(of:source),
                                  let to = picked.firstIndex(of:i), from != to else { return false }
                            moveTile(from, to)
                            return true
                        }
                        .accessibilityAction(named:"左移") {
                            if let n = picked.firstIndex(of:i), n > 0 { moveTile(n,n-1) }
                        }
                        .accessibilityAction(named:"右移") {
                            if let n = picked.firstIndex(of:i), n+1 < picked.count { moveTile(n,n+1) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: (wordHeight + 20) * (typeSize.isAccessibilitySize ? 1 : 2),
                       alignment: .topLeading)
                .modifier(GradedAnswerMotion(verdict: phase == .checked ? isCorrect : nil))
                .id(ChoiceFeedbackReveal.phrase)
                .background {
                    // A ruled writing area keeps the first two lines available
                    // as chips fly in. No line may cross an opaque chip.
                    Canvas { context, size in
                        let step = wordHeight + 20
                        var y = step - 3
                        while y <= size.height {
                            context.fill(Path(roundedRect: CGRect(x: 0, y: y, width: size.width, height: 2),
                                              cornerRadius: 1), with: .color(DuoColors.border))
                            y += step
                        }
                    }
                    .accessibilityHidden(true)
                }
                .overlay(alignment: .topLeading) {
                    if picked.isEmpty && spelling && bank.count > required {
                        Text(question.practiceMode == .spelling ? "留意多余的字母" : "留意多余的字")
                            .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                            .frame(minHeight: wordHeight)
                            .allowsHitTesting(false)
                    }
                }
            }

            // Shelf — unpicked chips; picked slots leave a dim ghost so the
            // shelf doesn't reflow as tiles fly up.
            FlowRow(centered: true) {
                ForEach(bank.indices, id: \.self) { i in
                    if picked.contains(i) {
                        chipGhost(text: bank[i])
                    } else {
                        chip(text: bank[i], filled: false) {
                            if phase == .answering { pick(i) }
                        }
                        .matchedGeometryEffect(id: i, in: ns)
                        .transaction { if reduceMotion { $0.disablesAnimations = true } }
                    }
                }
            }
            .padding(.top, typeSize.isAccessibilitySize ? 8 : 46)
            .allowsHitTesting(phase == .answering)
            .accessibilityHidden(phase == .checked)
        }
        .onChange(of: picked) { _, newValue in
            let text = newValue.count == required ? newValue.map { bank[$0] }.joined(separator: spelling ? "" : ",") : ""
            if text != answer { onChange(text) }
        }
    }

    private func pick(_ i: Int) {
        guard picked.count < required, !picked.contains(i) else { return }
        HapticEngine.shared.tap(); SFXEngine.shared.play(.place, pitchStep: picked.count)
        withAnimation(reduceMotion ? nil : Motion.reveal) { picked.append(i) }
    }
    private func moveTile(_ from: Int, _ to: Int) {
        guard phase == .answering, picked.indices.contains(from), picked.indices.contains(to) else { return }
        HapticEngine.shared.tap()
        SFXEngine.shared.play(.place,pitchStep:to)
        withAnimation(reduceMotion ? nil : Motion.reveal) {
            let item = picked.remove(at:from)
            picked.insert(item,at:to)
        }
    }

    private func unpick(_ i: Int) {
        HapticEngine.shared.tap(); SFXEngine.shared.play(.remove)
        withAnimation(reduceMotion ? nil : Motion.reveal) { picked.removeAll { $0 == i } }
    }

    private func chip(text: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(MathText.render(text))
                .duoFont(.subhead, weight: .semibold)
                .padding(.horizontal, 14)
                .frame(minWidth: 44, minHeight: max(wordHeight, 44))
                .foregroundStyle(filled ? phraseInk : DuoColors.ink)
                .background(filled ? phraseFill : DuoColors.canvas,
                            in: .rect(cornerRadius: Radius.card))
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.card)
                        .strokeBorder(filled ? phrase.ledgeColor : DuoColors.border, lineWidth: 2)
                }
        }
        .disabled(phase == .checked || (!filled && picked.count == required))
        .opacity(!filled && picked.count == required ? 0.45 : 1)
        .accessibilityHint(phase == .checked ? "" : filled ? "轻点移回词库" : "轻点加入句子")
        // ios-feel-9：词块 3pt 底座按压（与大按钮同款手感）。
        .buttonStyle(ChunkyChipStyle(
            ledgeColor: filled ? phrase.ledgeColor : DuoColors.border,
            isCapsule: false
        ))
    }

    private func chipGhost(text: String) -> some View {
        Text(MathText.render(text))
            .duoFont(.subhead, weight: .semibold)
            .padding(.horizontal, 14)
            .frame(minWidth: 44, minHeight: max(wordHeight, 44))
            .foregroundStyle(.clear)
            .background(DuoColors.bgSofter, in: .rect(cornerRadius: Radius.card))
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

// MARK: - Matching

private struct MatchingQuestionView: View {
    let question: Question
    let answer: String
    let phase: LessonRunnerView.QuestionPhase
    let onCompletePairs: ((String) -> Bool)?
    let onChange: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var settings = SettingsStore.shared
    @State private var revealWords = false
    @State private var clip: (run: Int, index: Int)?
    @State private var unavailable = false
    @State private var activeRight: String? = nil
    @State private var matched: Set<String> = []          // resolved left keys
    @State private var activeLeft: String? = nil
    @State private var flashWrong: (left: String, right: String)? = nil

    private var leftKeys: [String] { correctMap.keys.sorted() }
    private var rightKeys: [String] { leftKeys.indices.map { String($0 + 1) } }

    private var correctMap: [String: String] { Grade.matchingPairs(question.answer) }

    @Environment(\.compactMathTools) private var compact
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject private var player = AudioPlayer.shared
    @State private var splitRounds = false
    @State private var roundStart = 0
    @State private var readOnly = false
    @State private var lastMatch: String?
    @State private var corrections = 0

    private var listening: Bool { question.practiceMode == .listenPairs }
    private var hiddenWords: Bool { listening && !revealWords && !settings.isMuted }
    private var complete: Bool { matched.count == leftKeys.count }
    private var round: [String] {
        let remaining = leftKeys.dropFirst(roundStart)
        // Never leave a one-item "match". A final odd group keeps three choices.
        return Array(remaining.prefix(splitRounds && remaining.count > 3 ? 2 : remaining.count))
    }
    private var roundRight: [String] {
        let targets = Set(round.compactMap { correctMap[$0] })
        return rightKeys.filter(targets.contains)
    }
    private var cue: String {
        if readOnly { return "点卡片听朗读" }
        if flashWrong != nil { return "再试一次" }
        if complete { return corrections == 0 ? "一次配齐" : "调整 \(corrections) 次后配齐" }
        if activeLeft != nil { return typeSize.isAccessibilitySize ? "再选下方的一项" : "选右边的一项" }
        if activeRight != nil { return typeSize.isAccessibilitySize ? "再选上方的一项" : "选左边的一项" }
        if splitRounds && round.count < leftKeys.count {
            return "第 \(roundStart / 2 + 1) 组 · 已配对"
        }
        return "已配对"
    }

    var body: some View {
        VStack(spacing: 6) {
            status
            if unavailable {
                Text(listening ? "暂时无法播放，已显示单词" : "暂时无法朗读，可以继续配对")
                    .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
            }
            board
                .id(roundStart)
                .transition(reduceMotion ? .identity : .opacity)
        }
        .onGeometryChange(for: Bool.self) { proxy in
            // Use the real viewport after font scaling, prompt wrapping and
            // insets. Split only an untouched question, never while tapping.
            guard let visible = proxy.bounds(of: .scrollView) else { return false }
            return proxy.size.height + 10 > visible.maxY - proxy.safeAreaInsets.bottom
        } action: { overflow in
            if overflow, phase == .answering, matched.isEmpty, activeLeft == nil, activeRight == nil,
               leftKeys.count > 3 { splitRounds = true }
        }
        .onChange(of: settings.isMuted) { _, muted in
            // Listening pairs use the same toolbar slot for word visibility
            // when sound returns. Do not leave an invisible read-only state.
            if listening && !muted { readOnly = false }
        }
        .task(id: corrections) {
            guard flashWrong != nil else { return }
            do { try await Task.sleep(for: .milliseconds(480)) } catch { return }
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) {
                flashWrong = nil
                activeLeft = nil
                activeRight = nil
            }
        }
        .task(id: matched.count) {
            guard let lastMatch, !matched.isEmpty else { return }
            let next = roundStart + round.count
            let finishedRound = !complete && round.allSatisfy(matched.contains)
            do { try await Task.sleep(for: .milliseconds(460)) } catch { return }
            guard !Task.isCancelled, self.lastMatch == lastMatch else { return }
            withAnimation(reduceMotion ? nil : Motion.press) {
                self.lastMatch = nil
                if finishedRound { roundStart = next }
            }
        }
        .onChange(of: player.failedSpeechRun) { _, run in
            guard let run, run == clip?.run else { return }
            unavailable = true
            revealWords = true
        }
    }

    private var status: some View {
        HStack(spacing: 6) {
            Text(cue).frame(maxWidth: .infinity, alignment: .leading)
                .contentTransition(.identity)
                .transaction { $0.animation = nil }
                .foregroundStyle(flashWrong != nil ? DuoColors.errorInk : complete ? DuoColors.successInk : DuoColors.linkInk)
                .accessibilityLabel(Text(cue))
            if phase == .answering && !complete {
                Button {
                    HapticEngine.shared.tap()
                    player.stop()
                    if listening && !settings.isMuted {
                        revealWords.toggle()
                    } else {
                        readOnly.toggle()
                    }
                } label: {
                    Group {
                        if listening && !settings.isMuted {
                            Label(revealWords ? "隐藏单词" : "显示单词", systemImage: revealWords ? "eye.slash" : "eye")
                        } else {
                            Text(readOnly ? "继续配对" : "点读")
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(readOnly ? DuoColors.selectedFill : Color.clear, in: Capsule())
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(StudyPressStyle())
                .accessibilityIdentifier("matching-audio")
                .accessibilityHint(listening && !settings.isMuted ? "切换英文单词的显示方式" :
                                   readOnly ? "退出点读，接着配对" : "只听读音，不改变选择")
            }
            Text("\(matched.count) / \(leftKeys.count)").monospacedDigit()
                .contentTransition(reduceMotion ? .identity : .numericText())
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(complete ? DuoColors.correctChoice : DuoColors.selectedFill, in: Capsule())
        }
        .duoFont(.caption, weight: .bold)
        .foregroundStyle(complete ? DuoColors.successInk : DuoColors.linkInk)
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
    }

    private var board: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(spacing: 20) {
                    VStack(spacing: 10) {
                        ForEach(round, id: \.self) { key in cell(.left, key: key) }
                    }
                    VStack(spacing: 10) {
                        ForEach(roundRight, id: \.self) { key in cell(.right, key: key) }
                    }
                }
            } else {
                // Both sides share the height of the longest item in each row.
                // Pairing still follows the shuffled columns, not the row index.
                let right = roundRight
                Grid(horizontalSpacing: 16, verticalSpacing: 12) {
                    ForEach(Array(round.enumerated()), id: \.element) { index, key in
                        GridRow {
                            cell(.left, key: key)
                            if let other = right[safe: index] { cell(.right, key: other) }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .overlayPreferenceValue(PairEnds.self) { ends in
            GeometryReader { proxy in
                if !typeSize.isAccessibilitySize {
                    ForEach(round, id: \.self) { id in
                        if let a = ends["L"+id], let b = ends["R"+(correctMap[id] ?? "")] {
                            let l = proxy[a], r = proxy[b]
                            PairStroke(left: .init(x: l.maxX-2, y: l.midY), right: .init(x: r.minX+2, y: r.midY),
                                       order: leftKeys.firstIndex(of: id) ?? 0)
                                .opacity(id == lastMatch ? 1 : 0)
                        }
                    }
                }
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    private func cell(_ side: Side, key: String) -> some View {
        let left = side == .left
        let index = (left ? leftKeys : rightKeys).firstIndex(of: key) ?? 0
        let at = index + (left ? 0 : leftKeys.count)
        let text = question.options[safe: at] ?? ""
        let owner = left ? key : leftKeys.first { correctMap[$0] == key } ?? ""
        let done = matched.contains(owner)
        let active = left ? activeLeft == key : activeRight == key
        let wrong = left ? flashWrong?.left == key : flashWrong?.right == key
        let number = (leftKeys.firstIndex(of: owner) ?? 0) + 1
        let hidden = left && hiddenWords && !done
        let label = hidden ? "试听 \(index + 1)" : MathText.render(text)
        let playing = player.isPlaying && clip?.run == player.currentRunId && clip?.index == at
        let newlyMatched = done && owner == lastMatch
        let style: OptionCardState = done ? (newlyMatched ? .correct : .disabled) : wrong ? .wrong : active ? .selected : .default
        return Button {
            guard phase == .answering, flashWrong == nil else { return }
            if readOnly { play(at: at); return }
            guard !done else { return }
            if hidden {
                play(at: at)
                if active { return }
            }
            if left { tapLeft(key) } else { tapRight(key) }
        } label: {
            ZStack {
                if left && listening {
                    tile(label: MathText.render(text), style: .default, pair: nil)
                        .hidden().accessibilityHidden(true)
                    tile(label: "试听 \(index + 1)", style: .default, pair: nil)
                        .hidden().accessibilityHidden(true)
                }
                tile(label: label, style: style, pair: done ? number : nil)
                    .overlay(alignment: .trailing) {
                        if playing {
                            Image(systemName: "waveform")
                                .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(DuoColors.linkInk)
                                .frame(width: 24).padding(.trailing, 2)
                                .accessibilityHidden(true)
                        }
                    }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ChunkyChipStyle(ledgeColor: done ? .clear : style.ledgeColor, isCapsule: false, depth: 4))
        .disabled(phase == .checked || done && !readOnly)
        .accessibilityLabel(done ? "第\(number)对，\(text)，已配对" : label)
        .accessibilityValue(playing ? "正在朗读" : "")
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityHint(readOnly ? "听读音" : done ? "" : typeSize.isAccessibilitySize ?
                           (left ? "选择下方对应的一项" : "选择上方对应的一项") :
                           (left ? "选择右边对应的一项" : "选择左边对应的一项"))
        .accessibilityAction(named: "朗读这张卡") { play(at: at) }
        .modifier(GradedAnswerMotion(verdict: wrong ? false : newlyMatched ? true : nil))
        .anchorPreference(key: PairEnds.self, value: .bounds) { done ? [(left ? "L" : "R") + key: $0] : [:] }
    }

    private func play(at index: Int) {
        unavailable = false
        player.playOption(question, index: index, preview: true)
        clip = (player.currentRunId, index)
    }

    private enum Side { case left, right }

    private func tapLeft(_ key: String) {
        guard flashWrong == nil else { return }
        if let right = activeRight { match(left: key, right: right); return }
        HapticEngine.shared.tap(); SFXEngine.shared.play(activeLeft == key ? .remove : .place)
        activeLeft = (activeLeft == key) ? nil : key
    }

    private func tapRight(_ key: String) {
        guard flashWrong == nil else { return }
        if let left = activeLeft { match(left: left, right: key); return }
        HapticEngine.shared.tap(); SFXEngine.shared.play(activeRight == key ? .remove : .place)
        activeRight = (activeRight == key) ? nil : key
    }

    private func match(left: String, right: String) {
        guard phase == .answering, !matched.contains(left) else { return }
        if correctMap[left] == right {
            // A persistent shared number keeps each pair readable.
            let previousCount = matched.count
            withAnimation(reduceMotion ? nil : Motion.reveal) {
                lastMatch = left
                _ = matched.insert(left)
                activeLeft = nil
                activeRight = nil
            }
            if matched.count == leftKeys.count {
                let text = leftKeys.compactMap { key in
                    correctMap[key].map { "\(key)-\($0)" }
                }.joined(separator: ",")
                // An automatic verdict owns its sound and haptic. Other
                // activities keep the explicit Check action.
                if onCompletePairs?(text) == true { return }
                onChange(text)
            }
            HapticEngine.shared.correct()
            SFXEngine.shared.play(.pairMatch, pitchStep: previousCount)
        } else {
            // The selected pair nudges once, then both tiles are released.
            HapticEngine.shared.verdict(false)
            corrections += 1
            flashWrong = (left, right)
        }
    }

    /// Equal insets reserve room for playback and verdicts without moving
    /// the center of the label. Long sentences still wrap at their real size.
    private func tile(label: String, style: OptionCardState, pair: Int?) -> some View {
        let dimmed = style == .disabled
        let fill: Color = switch style {
        case .correct: DuoColors.correctChoice
        case .wrong: DuoColors.wrongFill
        case .selected: DuoColors.selectedFill
        case .default: DuoColors.canvas
        case .disabled: DuoColors.bgSoft
        }
        let ink: Color = switch style {
        case .correct: DuoColors.successInk
        case .wrong: DuoColors.errorInk
        case .selected: DuoColors.linkInk
        case .default: DuoColors.ink
        case .disabled: DuoColors.inkMuted
        }
        return Text(label)
            .duoFont(.subhead, weight: .semibold)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 24)
            .padding(.vertical, compact ? 7 : 11)
            .frame(maxWidth: .infinity, minHeight: compact ? 49 : 60, maxHeight: .infinity)
            .overlay(alignment: .leading) {
                Group {
                    if style == .wrong {
                        Image(systemName: "xmark.circle.fill")
                    } else if let pair {
                        Text("\(pair)").font(.system(size: 12, weight: .heavy, design: .rounded))
                            .foregroundStyle(DuoColors.surface)
                            .frame(width: 17, height: 17).background(ink, in: Circle())
                    } else if style == .selected {
                        Image(systemName: "record.circle.fill")
                    }
                }
                .font(.system(size: 15, weight: .bold))
                .frame(width: 24, height: 20)
                .padding(.leading, 2)
                .accessibilityHidden(true)
            }
            .foregroundStyle(ink)
            .background(fill, in: .rect(cornerRadius: Radius.card))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card)
                    .strokeBorder(style.ledgeColor, lineWidth: dimmed ? 1 : 2)
            }
            .animation(reduceMotion ? nil : Motion.press, value: style)
    }
}

// MARK: - Helpers

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// Minimal flow-row layout for chip rows.
struct FlowRow<Content: View>: View {
    var centered = false
    var rowSpacing: CGFloat = 9
    @ViewBuilder var content: Content
    var body: some View { WrappingHStack(centered: centered, rowSpacing: rowSpacing) { content } }
}

private struct WrappingHStack: Layout {
    let centered: Bool
    let rowSpacing: CGFloat

    private func rows(width: CGFloat, subviews: Subviews) -> [[CGSize]] {
        var result = [[CGSize]]()
        var line = [CGSize]()
        var used: CGFloat = 0
        for view in subviews {
            let natural = view.sizeThatFits(.unspecified)
            let size = natural.width > width ? view.sizeThatFits(.init(width: width, height: nil)) : natural
            if !line.isEmpty && used + size.width > width {
                result.append(line)
                used = 0
                line = []
            }
            line.append(size)
            used += size.width + 8
        }
        if !line.isEmpty { result.append(line) }
        return result
    }

    private func lineWidth(_ sizes: [CGSize]) -> CGFloat {
        sizes.reduce(0) { $0 + $1.width } + CGFloat(max(0, sizes.count - 1) * 8)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = rows(width: proposal.width ?? .infinity, subviews: subviews)
        let naturalWidth = lines.map(lineWidth).max() ?? 0
        let height = lines.reduce(CGFloat.zero) { $0 + ($1.map(\.height).max() ?? 0) }
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? naturalWidth
        return CGSize(width: width, height: height + CGFloat(max(0, lines.count - 1)) * rowSpacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var index = 0
        var y = bounds.minY
        for line in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX + (centered ? max(0, bounds.width - lineWidth(line)) / 2 : 0)
            for size in line {
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                index += 1
                x += size.width + 8
            }
            y += (line.map(\.height).max() ?? 0) + rowSpacing
        }
    }
}

private struct PracticeBoard: View {
    let question: Question
    let answer: String
    let locked: Bool
    let verdict: Bool?
    let onChange: (String) -> Void
    @Environment(\.horizontalSizeClass) private var boardWidth
    @State private var filled = Set<Int>()
    @State private var selected = Set<Int>()
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        VStack(spacing: 14) {
            switch question.practiceMode {
            case .counters: counters
            case .placeValue: places
            case .equalSums: sums
            case .cloze, .comparison, .punctuation: cloze
            case .singleTile: tileDock
            case .compass: compass
            default: EmptyView()
            }
        }
        .disabled(locked)
        .animation(reduced ? nil : Motion.press, value: answer)
    }

    private func sound(_ removing: Bool, step: Int = 0) {
        HapticEngine.shared.tap()
        SFXEngine.shared.play(removing ? .remove : .place, pitchStep: step)
    }

    @ViewBuilder private var counters: some View {
        HStack {
            Text("已摆 \(filled.count) 个").duoFont(.heading).foregroundStyle(DuoColors.linkInk)
                .modifier(GradedAnswerMotion(verdict: verdict))
            Spacer()
            Button {
                sound(true)
                filled.removeAll()
                onChange("")
            } label: {
                Label("重摆", systemImage: "arrow.counterclockwise").frame(minHeight: 44)
            }.disabled(filled.isEmpty).buttonStyle(StudyPressStyle())
        }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 10) {
            ForEach(0..<10, id: \.self) { index in
                let active = filled.contains(index)
                Button {
                    if active { filled.remove(index) } else { filled.insert(index) }
                    sound(active, step: filled.count)
                    guard !filled.isEmpty else { onChange(""); return }
                    if let i = question.counterValues?.firstIndex(of: filled.count) {
                        onChange(String(UnicodeScalar(65 + i)!))
                    } else { onChange(String(filled.count)) }
                } label: {
                    ZStack {
                        Circle().fill(active ? DuoColors.secondary : DuoColors.surfaceAlt)
                        if active {
                            Circle().fill(.white.opacity(0.45)).frame(width: 10, height: 7).offset(x: -6, y: -7)
                        } else {
                            Image(systemName: "plus").foregroundStyle(DuoColors.inkMuted)
                        }
                    }
                    .frame(width: 40, height: 40)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(active ? DuoColors.selectedFill : DuoColors.canvas, in: .rect(cornerRadius: 14))
                    .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(active ? DuoColors.selectedBorder : DuoColors.border, lineWidth: 2) }
                }
                .buttonStyle(ChunkyChipStyle(isCapsule: false))
                .accessibilityIdentifier("disc-\(index)")
                .accessibilityLabel("第\(index + 1)格，" + (active ? "移走圆片" : "放入圆片"))
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }.frame(maxWidth: 390)
    }

    @ViewBuilder private var places: some View {
        HStack(spacing: 10) {
            ForEach([100, 10, 1], id: \.self) { unit in
                let digit = ((Int(answer) ?? 0) / unit) % 10
                let label = unit == 100 ? "百位" : unit == 10 ? "十位" : "个位"
                VStack(spacing: 10) {
                    Text(label).duoFont(.subhead).foregroundStyle(DuoColors.inkMuted)
                    wheelButton(1, digit, unit, label)
                    Text(String(digit)).duoNumeral(.title)
                        .foregroundStyle(digit == 0 ? DuoColors.inkMuted : DuoColors.linkInk)
                        .contentTransition(.numericText())
                    wheelButton(-1, digit, unit, label)
                }
                .padding(8).frame(maxWidth: .infinity)
                .background(DuoColors.selectedFill.opacity(0.55), in: .rect(cornerRadius: Radius.card))
            }
        }.frame(maxWidth: 420)
        Text(answer.isEmpty ? "用上下箭头调整每一位" : "组成的数是 " + answer)
            .duoFont(.subhead).foregroundStyle(DuoColors.ink)
            .modifier(GradedAnswerMotion(verdict: verdict))
    }

    private func wheelButton(_ delta: Int, _ digit: Int, _ unit: Int, _ label: String) -> some View {
        Button {
            let next = (digit + delta + 10) % 10
            sound(delta < 0, step: next)
            onChange(String((Int(answer) ?? 0) + (next - digit) * unit))
        } label: {
            Image(systemName: delta > 0 ? "chevron.up" : "chevron.down")
                .font(.system(size: 19, weight: .heavy)).foregroundStyle(DuoColors.linkInk)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(DuoColors.canvas, in: .rect(cornerRadius: Radius.card))
        }
        .buttonStyle(ChunkyChipStyle(isCapsule: false))
        .accessibilityLabel(label + (delta > 0 ? "加一" : "减一"))
    }

    @ViewBuilder private var sums: some View {
        let cards = question.sumChoices
        Text("选出和题目结果相同的算式  ·  \(selected.count) / 2")
            .duoFont(.subhead).foregroundStyle(DuoColors.linkInk)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: size.isAccessibilitySize ? 1 : 2), spacing: 14) {
            ForEach(cards.indices, id: \.self) { i in
                let active = selected.contains(i)
                let right = String(cards[i].total) == question.answer
                let state: OptionCardState = locked && right ? .correct : active ? (locked ? .wrong : .selected) : .default
                Button {
                    if active { selected.remove(i) } else { selected.insert(i) }
                    sound(active, step: selected.count)
                    guard selected.count == 2 else { onChange(""); return }
                    let totals = Set(selected.map { cards[$0].total })
                    onChange(totals.count == 1 ? String(cards[i].total) : totals.sorted().map(String.init).joined(separator: "、"))
                } label: {
                    HStack {
                        Image(systemName: active ? "checkmark.square.fill" : "square")
                        Text(cards[i].label).duoNumeral(.heading)
                    }.frame(maxWidth: .infinity, minHeight: 48).optionCard(state: state)
                }
                .buttonStyle(OptionCardButtonStyle(state: state))
                .disabled(selected.count == 2 && !active)
                .modifier(GradedAnswerMotion(verdict: active && (state == .wrong || verdict == true) ? verdict : nil))
                .accessibilityLabel(cards[i].label)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }

    private func insert(_ i: Int) {
        guard !locked, question.options.indices.contains(i) else { return }
        sound(false, step: i)
        onChange(String(UnicodeScalar(65 + i)!))
    }

    private var choiceIndex: Int { Int(answer.utf8.first ?? 0) - 65 }

    private func choiceState(_ index: Int) -> OptionCardState {
        let active = index == choiceIndex
        guard locked else { return active ? .selected : .default }
        let letter = String(UnicodeScalar(65 + index)!)
        if Grade.correctChoiceLetter(question: question) == letter { return .correct }
        return active ? .wrong : .disabled
    }

    private var tileDock: some View {
        let chosen = question.options[safe: choiceIndex]
        return VStack(spacing: 18) {
            Button {
                if chosen != nil { sound(true); onChange("") }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 21)
                        .fill(DuoColors.selectedFill)
                        .overlay { RoundedRectangle(cornerRadius: 21).strokeBorder(DuoColors.selectedBorder,
                                      style: StrokeStyle(lineWidth: 2, dash: chosen == nil ? [6,5] : [])) }
                    if let chosen {
                        Text(chosen).font(.system(size: 46, weight: .bold, design: .rounded))
                            .foregroundStyle(DuoColors.linkInk).transition(.scale.combined(with: .opacity))
                        if !locked {
                            Image(systemName: "arrow.uturn.backward").foregroundStyle(DuoColors.linkInk)
                                .font(.caption.bold()).offset(x: 31,y: -31)
                        }
                    } else {
                        Image(systemName: "arrow.down.to.line").font(.title.bold()).foregroundStyle(DuoColors.linkInk)
                    }
                }.frame(width: 96, height: 96)
            }
            .buttonStyle(StudyPressStyle())
            .accessibilityLabel(chosen.map { "已放入\($0)，点一下取回" } ?? "把字块放到这里")
            .accessibilityIdentifier("character-slot")
            .dropDestination(for: String.self) { values, _ in
                guard !locked, let value = values.first, let i = question.options.firstIndex(of: value) else { return false }
                insert(i)
                return true
            }
            Text("点一下，或长按后拖进方格里").duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: size.isAccessibilitySize ? 2 : question.options.count), spacing: 12) {
                ForEach(question.options.indices, id: \.self) { i in
                    let active = i == choiceIndex
                    let state = choiceState(i)
                    Button {
                        if active { sound(true); onChange("") } else { insert(i) }
                    } label: {
                        Text(question.options[i]).font(.system(size: 30, weight: .bold, design: .rounded))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .optionCard(state: state)
                            .overlay(alignment: .topTrailing) {
                                lessonChoiceMark(for: state).scaleEffect(0.72).accessibilityHidden(true)
                            }
                    }
                    .buttonStyle(OptionCardButtonStyle(state: state))
                    .modifier(GradedAnswerMotion(verdict: active ? verdict : nil))
                    .accessibilityValue(optionA11yValue(for: state))
                    .draggable(question.options[i])
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .accessibilityIdentifier("character-tile-\(i)")
                }
            }.frame(maxWidth: 420)
        }
    }

    private var compass: some View {
        let directions = ["北","东","南","西"]
        let selected = question.options[safe: choiceIndex]
        let angle = Double(directions.firstIndex(of: selected ?? "") ?? 0) * 90
        let scale: CGFloat = boardWidth == .regular ? 1.32 : 1
        return ZStack {
            Circle().fill(DuoColors.selectedFill)
                .overlay { Circle().strokeBorder(DuoColors.selectedBorder, lineWidth: 3) }
                .frame(width: 172, height: 172)
            ForEach(0..<16, id: \.self) { i in
                Capsule().fill(DuoColors.linkInk.opacity(0.40))
                    .frame(width: 3, height: 9).offset(y: -74)
                    .rotationEffect(.degrees(Double(i) * 22.5))
            }
            if selected != nil {
                ZStack {
                    Image(systemName: "location.north.fill").font(.system(size: 62))
                        .foregroundStyle(DuoColors.macaw).offset(y: -19)
                    Circle().fill(DuoColors.linkInk).frame(width: 18,height: 18)
                        .overlay { Circle().strokeBorder(.white,lineWidth: 3) }
                }
                .rotationEffect(.degrees(angle))
                .animation(reduced ? nil : Motion.bounce, value: angle)
                .accessibilityHidden(true)
            } else {
                StudyIcon(.star, size: 38)
            }
            ForEach(directions.indices, id: \.self) { n in
                let label = directions[n]
                if let i = question.options.firstIndex(of: label) {
                    let active = label == selected
                    let state = choiceState(i)
                    Button {
                        if active { sound(true); onChange("") } else { insert(i) }
                    } label: {
                        Text(label).duoFont(.heading).minimumScaleFactor(0.66)
                            .frame(maxWidth: .infinity)
                            .optionCard(state: state)
                    }.frame(width: 65)
                    .buttonStyle(OptionCardButtonStyle(state: state))
                    .modifier(GradedAnswerMotion(verdict: active ? verdict : nil))
                    .accessibilityIdentifier("direction-" + label)
                    .accessibilityValue(optionA11yValue(for: state))
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .offset(x: [0,94,0,-94][n], y: [-94,0,94,0][n])
                }
            }
        }
        .frame(width: 258, height: 258)
        .scaleEffect(scale)
        .frame(width: 258 * scale, height: 258 * scale)
    }

    @ViewBuilder private var cloze: some View {
        let comparison = question.practiceMode == .comparison
        let mark = question.practiceMode == .punctuation
        let parts = question.comparisonSides ?? question.blankParts ?? []
        let index = Int(answer.utf8.first ?? 0) - 65
        if parts.count == 2 {
            Button {
                guard !answer.isEmpty else { return }
                sound(true)
                onChange("")
            } label: {
                Text(parts[0] + "【" + (question.options[safe: index] ?? "     ") + "】" + parts[1])
                    .duoFont(comparison ? .title : .subhead).foregroundStyle(DuoColors.linkInk)
                    .lineSpacing(5)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: comparison ? .center : .leading)
                    .padding(12).background(DuoColors.selectedFill, in: .rect(cornerRadius: Radius.card))
            }
            .buttonStyle(StudyPressStyle())
            .accessibilityHint("点一下可移除已填的答案")
            .dropDestination(for: String.self) { items, _ in
                guard !locked, let word = items.first, let i = question.options.firstIndex(of: word) else { return false }
                insert(i)
                return true
            }
        }
        FlowRow(centered: true) {
            ForEach(question.options.indices, id: \.self) { i in
                let state = choiceState(i)
                Button {
                    if i == index { sound(true); onChange("") } else { insert(i) }
                } label: {
                    Text(question.options[i].trimmingCharacters(in: .whitespaces))
                        .duoFont(mark ? .title : comparison ? .heading : .subhead)
                        .frame(minWidth: mark || comparison ? 38 : 20, minHeight: 36)
                        .optionCard(state: state)
                        .overlay(alignment: .topTrailing) {
                            if locked {
                                lessonChoiceMark(for: state).scaleEffect(0.7).accessibilityHidden(true)
                            }
                        }
                }
                .buttonStyle(OptionCardButtonStyle(state: state))
                .modifier(GradedAnswerMotion(verdict: i == index ? verdict : nil))
                .draggable(question.options[i])
                .accessibilityValue(optionA11yValue(for: state))
                .accessibilityAddTraits(i == index ? .isSelected : [])
            }
        }
        .padding(.top, 16)
    }
}

/// A different way to solve long stretches of single-answer questions.
private struct EliminationBoard: View {
    let question: Question
    let locked: Bool
    let onChange: (String) -> Void
    @State private var state: EliminationState
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.compactMathTools) private var compact
    private var tiles: Bool {
        typeSize <= .xLarge && question.options.count == 4 && question.options.allSatisfy { $0.count <= 5 }
    }
    @Environment(\.accessibilityReduceMotion) private var reduced

    init(question: Question, locked: Bool, onChange: @escaping (String) -> Void) {
        self.question = question
        self.locked = locked
        self.onChange = onChange
        _state = State(initialValue: EliminationState(count: question.options.count))
    }

    private var instruction: String {
        if state.survivor != nil { return "留下的就是你的答案" }
        let remaining = state.count - state.removed.count - 1
        if state.removed.isEmpty { return "点掉 \(remaining) 个错答案，留下正确的" }
        return "还要点掉 \(remaining) 个，再点一下可恢复"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: state.survivor == nil ? "minus.circle.fill" : "checkmark.circle.fill")
                Text(instruction)
                    .accessibilityIdentifier("elimination-instruction")
                Spacer()
                if !locked {
                    Button {
                        state = EliminationState(count: question.options.count)
                        SFXEngine.shared.play(.remove)
                        onChange("")
                    } label: {
                        Label("重来", systemImage: "arrow.counterclockwise")
                            .fixedSize(horizontal: true, vertical: false).frame(minHeight: 44)
                    }.buttonStyle(StudyPressStyle()).disabled(state.removed.isEmpty)
                        .opacity(state.removed.isEmpty ? 0.4 : 1)
                }
            }.duoFont(.caption).foregroundStyle(DuoColors.linkInk)
            let pieces = MathTool.pieces(question)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: tiles ? 2 : 1), spacing: 12) {
                ForEach(question.options.indices, id: \.self) { i in row(i, piece: pieces?[i]) }
            }
        }
        .animation(reduced ? nil : Motion.press, value: state.removed)
    }

    private func row(_ i: Int, piece: PuzzlePiece?) -> some View {
        let crossed = state.removed.contains(i)
        let kept = state.survivor == i
        let letter = String(UnicodeScalar(65 + i)!)
        let correct = locked && Grade.correctChoiceLetter(question: question) == letter
        let style: OptionCardState = correct ? .correct : kept ? (locked ? .wrong : .selected) : crossed ? .disabled : .default
        return Button {
            guard !locked, !kept else { return }
            state.toggle(i)
            HapticEngine.shared.tap()
            SFXEngine.shared.play(crossed ? .place : .remove)
            onChange(state.answer)
        } label: {
            HStack(spacing: tiles ? 5 : 10) {
                if let piece {
                    let side: CGFloat = compact ? 30 : 46
                    StudyShape(kind: piece.kind, tint: piece.tint)
                        .frame(width: side, height: side)
                        .opacity(crossed && !correct ? 0.42 : 1)
                } else if !tiles {
                    Text(letter).duoNumeral(.subhead)
                }
                Text(MathText.render(question.options[i]))
                    .duoFont(tiles && compact ? .body : .subhead)
                    .strikethrough(crossed && !correct)
                    .foregroundStyle(crossed && !correct ? DuoColors.inkMuted : DuoColors.ink)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: correct ? "checkmark.circle.fill" : kept ? (locked ? "xmark.circle.fill" : "bookmark.fill") : crossed ? "arrow.uturn.backward" : "minus.circle")
                    .font(.system(size: tiles && compact ? 17 : 20, weight: .bold))
            }
            .frame(minHeight: tiles ? (compact ? 46 : 64) : 36)
            .optionCard(state: style)
        }
        .buttonStyle(OptionCardButtonStyle(state: style))
        .disabled(locked || kept)
        .modifier(GradedAnswerMotion(verdict: locked && kept ? correct : nil))
        .accessibilityLabel(question.options[i])
        .accessibilityValue(correct ? "正确答案" : crossed ? "已排除" : kept ? (locked ? "答错了" : "已保留") : "待判断")
        .accessibilityHint(locked || kept ? "" : crossed ? "轻点恢复" : "轻点排除")
        .accessibilityIdentifier("eliminate-" + letter)
    }
}

private struct PairEnds: PreferenceKey {
    static let defaultValue: [String:Anchor<CGRect>] = [:]
    static func reduce(value: inout [String:Anchor<CGRect>], nextValue: () -> [String:Anchor<CGRect>]) {
        value.merge(nextValue(),uniquingKeysWith: { _,new in new })
    }
}

private struct PairStroke: View {
    let left: CGPoint
    let right: CGPoint
    let order: Int
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        let x = (left.x+right.x)/2 + CGFloat(order-1)*3
        let color = DuoColors.successInk
        let path = Path { p in
            p.move(to:left)
            p.addCurve(to:right,control1:CGPoint(x:x,y:left.y),control2:CGPoint(x:x,y:right.y))
        }
        ZStack {
            path.stroke(DuoColors.surface,lineWidth:7)
            path.trim(from:0,to:drawn || reduced ? 1 : 0).stroke(color,style:StrokeStyle(lineWidth:3,lineCap:.round))
            Circle().fill(color).frame(width:7,height:7).position(left)
            Circle().fill(color).frame(width:7,height:7).position(right)
        }.onAppear { withAnimation(reduced ? nil : .easeOut(duration:0.28)) { drawn = true } }
    }
}
