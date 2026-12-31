import SwiftUI

/// Optional offline practice. It never writes lesson scores, hearts or review entries.
struct NumberWorkshop: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var group: String?
    @State private var questions: [Question] = []
    @State private var index = 0
    @State private var answer = ""
    @State private var feedback = AnswerReaction()
    @State private var correcting = false
    @State private var checked: Bool?
    @State private var missed: [Question] = []
    @State private var completed = Set<String>()

    static let library: [Question] = {
        guard let url = Bundle.main.url(forResource: "number-workshop", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let items = try? JSONDecoder().decode([Question].self, from: data) else { return [] }
        return items.filter { $0.practiceMode == .numberPicture }
    }()

    var body: some View {
        Group {
            if let group, questions.indices.contains(index) {
                lesson(group, questions[index])
            } else if let group {
                result(group)
            } else {
                menu
            }
        }
        .background(DuoColors.bg.ignoresSafeArea())
        .onDisappear { AudioPlayer.shared.stop() }
    }

    private var menu: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.title3.bold()).frame(width: 44, height: 44)
                }.accessibilityLabel("关闭动手数学").buttonStyle(StudyPressStyle())
                Spacer()
                MuteToggle()
            }.padding(.horizontal, 12)
            ScrollView {
                VStack(spacing: 16) {
                    MascotView(mood: .wave, size: 116, allowsTap: true)
                    Text("动手数学").duoFont(.title, weight: .heavy).accessibilityAddTraits(.isHeader)
                    Text("每组 6 题，不扣红心")
                        .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                    entry("count", "🍎", "数一数", "点过的苹果会带上数字")
                    entry("compare", "🐰", "比一比", "帮兔子和萝卜配成对")
                    entry("share", "🐱", "分一分", "给每只小猫分一个碗")
                }.learningContent()
            }
        }.foregroundStyle(DuoColors.ink)
    }

    private func entry(_ key: String, _ icon: String, _ name: String, _ subtitle: String) -> some View {
        Button {
            start(key, items: Self.library.filter { $0.numberTask?.visual.kind == key })
        } label: {
            HStack(spacing: 14) {
                WorkshopObject(symbol: icon, size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).duoFont(.heading)
                    Text(subtitle).duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: completed.contains(key) ? "checkmark.circle.fill" : "chevron.right")
                    .foregroundStyle(completed.contains(key) ? DuoColors.successInk : DuoColors.linkInk)
            }.multilineTextAlignment(.leading).padding(.vertical, 5)
                .optionCard(state: completed.contains(key) ? .correct : .default)
        }.buttonStyle(OptionCardButtonStyle(state: completed.contains(key) ? .correct : .default))
            .accessibilityIdentifier("workshop-" + key)
    }

    private func start(_ key: String, items: [Question], correcting: Bool = false) {
        HapticEngine.shared.tap()
        SFXEngine.shared.play(.tap)
        questions = items
        self.correcting = correcting
        group = key
        missed = []
        index = 0
        answer = ""
        checked = nil
        feedback = .init()
    }

    private func lesson(_ key: String, _ q: Question) -> some View {
        VStack(spacing: 0) {
            LearningActivityHeader(progress: Double(index + (checked == nil ? 0 : 1)) / Double(questions.count),
                                   position: "\(index + 1)/\(questions.count)", closeLabel: "返回动手数学", showsMute: true) {
                AudioPlayer.shared.stop()
                group = nil
            }.frame(maxWidth: LearningLayout.contentWidth)
            let turn = index
            PracticeTurn(id: q.id, verdict: checked) {
                PracticeQuestionView(question: q, answer: answer,
                                     phase: checked == nil ? .answering : .checked, isCorrect: checked,
                                     onChange: { if turn == index && checked == nil { answer = $0 } })
                    .task {
                        if turn == index && checked == nil && SettingsStore.shared.autoNarrate { AudioPlayer.shared.narrate(q) }
                    }
            } feedback: { ok in
                LearningFeedbackPanel(correct: ok, title: feedback.title, answer: q.feedbackAnswer,
                                      explanation: q.explanation, audio: q.audio?.explanation,
                                      buttonTitle: index + 1 == questions.count ? "看结果" : "继续", reactionKey: q.id) {
                    guard questions.indices.contains(index), questions[index].id == q.id, checked != nil else { return }
                    AudioPlayer.shared.advanceTurn()
                    if index + 1 == questions.count {
                        HapticEngine.shared.prepareForCompletion()
                    } else if ok {
                        SFXEngine.shared.play(.progressTick)
                    }
                    if index + 1 == questions.count && missed.isEmpty { completed.insert(key) }
                    withAnimation(reduced || index + 1 == questions.count ? nil : Motion.nextQuestion) {
                        index += 1
                        answer = ""
                        checked = nil
                    }
                }
            } check: {
                LearningActionDock {
                    Button {
                        guard checked == nil, questions.indices.contains(index), questions[index].id == q.id, q.canSubmit(answer) else { return }
                        AudioPlayer.shared.stop()
                        let ok = Grade.gradeAnswer(question: q, userAnswer: answer)
                        if !ok { missed.append(q) }
                        feedback.grade(ok, english: false, corrected: correcting)
                        feedback.play()
                        withAnimation(reduced ? nil : Motion.showVerdict) { checked = ok }
                    } label: { AnswerCheckLabel(question: q, ready: !answer.isEmpty) }
                    .buttonStyle(ChunkyButtonStyle(answer.isEmpty ? .disabled : .primary))
                    .disabled(answer.isEmpty).accessibilityIdentifier("检查答案")
                }
            }
        }
        .answerMascotPlacement(turn: q.id, checked: checked != nil, feedback: feedback)
    }

    private func result(_ key: String) -> some View {
        LearningCelebrationBody {
            VStack(spacing: 16) {
                MascotView(mood: .proud, size: 142, reactTo: missed.isEmpty ? .levelup : .correct)
                Text(missed.isEmpty ? "全部答对！" : "再练一练").duoFont(.title)
                Text("本轮答对 \(questions.count - missed.count) / \(questions.count)").duoFont(.heading)
                if !missed.isEmpty {
                    Button("只练这 \(missed.count) 道错题") { start(key, items: missed, correcting: true) }
                        .buttonStyle(ChunkyButtonStyle(.primary))
                }
                Button("回到动手数学") { group = nil }
                    .buttonStyle(ChunkyButtonStyle(missed.isEmpty ? .primary : .ghost))
            }
        }.onAppear {
            SFXEngine.shared.play(.complete)
            HapticEngine.shared.success()
        }
    }
}

/// Touches manipulate objects, never select an answer. Learners can count
/// in any order, undo a pairing, and redistribute scarce resources.
struct PictureBoard: View {
    let task: NumberTask
    let locked: Bool
    @State private var order: [Int] = []
    @State private var hint = 0
    @State private var shortfall = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.compactMathTools) private var compact
    private var wide: Bool { widthClass == .regular }
    private var picture: NumberTask.Picture { task.visual }
    private var counting: Bool { picture.kind == "count" }
    private var sharing: Bool { picture.kind == "share" }
    // A short, single row can carry the illustration. A longer set still
    // needs the smaller cells so that every row remains countable.
    private var illustrated: Bool {
        counting && picture.firstCount <= 3 && !compact && !typeSize.isAccessibilitySize
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(counting ? (order.isEmpty ? "点一个，数一个" : "已数 \(order.count) 个") : sharing ? "点动物分物品" : "点一列，配一对")
                    .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                    .contentTransition(reduced ? .identity : .numericText())
                Spacer()
                if !task.hints.isEmpty {
                    Button {
                        withAnimation(reduced ? nil : Motion.reveal) {
                            hint = (hint + 1) % (task.hints.count + 1)
                        }
                        HapticEngine.shared.tap()
                        SFXEngine.shared.play(.tap)
                        if hint > 0 && SettingsStore.shared.autoNarrate {
                            AudioPlayer.shared.narrate(text: task.hints[hint - 1], path: nil)
                        } else if let active = AudioPlayer.shared.spokenQuestion, task.hints.contains(active) {
                            AudioPlayer.shared.stop()
                        }
                    } label: {
                        Label(hint == task.hints.count ? "收起" : hint == 0 ? "提示" : "再提示", systemImage: "lightbulb.fill")
                            .duoFont(.caption).frame(minHeight: 44)
                    }.buttonStyle(StudyPressStyle()).foregroundStyle(DuoColors.linkInk)
                }
            }
            if hint > 0 {
                Text(task.hints[hint - 1]).duoFont(.body).foregroundStyle(DuoColors.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if sharing {
                HStack(spacing: 6) {
                    ForEach(0..<picture.secondCount, id: \.self) { i in
                        WorkshopObject(symbol: picture.secondIcon, size: wide ? 43 : 29)
                            .opacity(i < order.count ? 0.15 : 1)
                    }
                }.accessibilityElement(children: .ignore)
                    .accessibilityLabel("还剩\(picture.secondCount - order.count)个\(picture.secondName)")
            }
            let n = counting || sharing ? picture.firstCount : max(picture.firstCount, picture.secondCount)
            let columns = min(n, counting && picture.layout == "scatter" ? 3 : counting || sharing ? 5 : 6)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 44), spacing: illustrated ? 8 : 2), count: columns), spacing: 6) {
                ForEach(0..<n, id: \.self) { i in tile(i) }
            }.frame(maxWidth: CGFloat(columns) * (wide || illustrated ? 108 : 66))
            if shortfall {
                Text("没有多余的\(picture.secondName)了，点已分好的可以收回。")
                    .duoFont(.caption).foregroundStyle(DuoColors.linkInk)
            }
        }
        .padding(.horizontal, 10).padding(.bottom, 12)
        .background(DuoColors.bgSoft, in: .rect(cornerRadius: Radius.card))
        .disabled(locked)
        .animation(reduced ? nil : Motion.press, value: order)
    }

    private func tile(_ i: Int) -> some View {
        let mark = order.firstIndex(of: i)
        let first = i < picture.firstCount
        let second = sharing ? mark != nil : !counting && i < picture.secondCount
        let available = first && (counting || sharing || second)
        return Button {
            shortfall = false
            if let mark {
                order.remove(at: mark)
                SFXEngine.shared.play(.remove)
            } else if sharing && order.count >= picture.secondCount {
                shortfall = true
                SFXEngine.shared.play(.tap)
            } else {
                SFXEngine.shared.play(counting ? .place : .pairMatch, pitchStep: order.count)
                order.append(i)
            }
            HapticEngine.shared.tap()
        } label: {
            VStack(spacing: 3) {
                WorkshopObject(symbol: picture.firstIcon, size: illustrated ? 72 : wide ? 52 : 35)
                    .opacity(first ? 1 : 0)
                if !counting {
                    Image(systemName: mark == nil ? "circle.dotted" : "link")
                        .font(.system(size: 13, weight: .bold)).foregroundStyle(DuoColors.linkInk)
                    WorkshopObject(symbol: picture.secondIcon, size: wide ? 42 : 28)
                        .opacity(second ? 1 : 0)
                }
            }.frame(maxWidth: .infinity, minHeight: illustrated ? 102 : wide ? 78 : 49)
                .padding(.vertical, counting ? 2 : 6)
                .background(mark == nil ? DuoColors.canvas : DuoColors.selectedFill, in: .rect(cornerRadius: 14))
                .overlay {
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(mark == nil ? DuoColors.border : DuoColors.selectedBorder, lineWidth: 1.5)
                }
                .overlay(alignment: .bottomTrailing) {
                    if counting, let mark {
                        Text(String(mark + 1)).duoNumeral(.caption).foregroundStyle(.white)
                            .frame(width: wide || illustrated ? 30 : 22, height: wide || illustrated ? 30 : 22)
                            .background(DuoColors.humpback, in: Circle())
                            .transition(reduced ? .identity : .scale(scale: 0.55).combined(with: .opacity))
                    }
                }
                .offset(y: picture.layout == "scatter" ? (i.isMultiple(of: 2) ? -3 : 3) : 0)
        }
        .buttonStyle(StudyPressStyle()).disabled(!available)
        .accessibilityAddTraits(mark == nil ? [] : .isSelected)
        .accessibilityIdentifier("object-\(i)")
        .accessibilityLabel("第\(i + 1)格，" + (first ? picture.firstName : "") + (second ? picture.secondName : ""))
        .accessibilityValue(mark.map { counting ? "数到\($0 + 1)" : "已配对" } ?? "未标记")
    }
}

/// The same silhouettes introduce a group and appear on its manipulatives.
/// Downloaded lessons may specify different symbols, so retain a text fallback.
private struct WorkshopObject: View {
    let symbol: String
    let size: CGFloat

    var body: some View {
        Group {
            if ["🍎", "🐦", "🐰", "🥕", "🐱", "🥣", "🐻", "🥤", "🪹"].contains(symbol) {
                Canvas { context, extent in
                    context.scaleBy(x: extent.width / 100, y: extent.height / 100)
                    draw(&context)
                }
            } else {
                Text(symbol).font(.system(size: size * 0.9))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func draw(_ context: inout GraphicsContext) {
        func oval(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ tint: UInt32) {
            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: width, height: height)), with: .color(Color(hex: tint)))
        }
        func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ tint: UInt32) {
            context.fill(Path(roundedRect: CGRect(x: x, y: y, width: width, height: height),
                              cornerRadius: min(width, height) / 2), with: .color(Color(hex: tint)))
        }
        func shape(_ tint: UInt32, _ points: CGPoint...) {
            var p = Path()
            p.addLines(points)
            p.closeSubpath()
            context.fill(p, with: .color(Color(hex: tint)))
        }
        let ink: UInt32 = 0x25374A
        switch symbol {
        case "🍎":
            bar(45, 9, 8, 37, 0x80522A)
            oval(47, 3, 32, 19, 0x61C242)
            oval(5, 28, 62, 68, 0xCC3544)
            oval(33, 28, 62, 68, 0xCC3544)
            oval(5, 24, 62, 62, 0xFF575A)
            oval(33, 24, 62, 62, 0xFF575A)
            oval(19, 35, 15, 18, 0xFFE0C5)
        case "🐦":
            bar(34, 73, 7, 19, 0xE98826)
            bar(56, 73, 7, 19, 0xE98826)
            shape(0x1289C0, .init(x: 1,y: 39), .init(x: 37,y: 48), .init(x: 19,y: 67))
            oval(11, 32, 72, 54, 0x1289C0)
            oval(16, 29, 66, 49, 0x38C4EE)
            oval(36, 9, 49, 53, 0x38C4EE)
            shape(0xFFAE21, .init(x: 80,y: 30), .init(x: 99,y: 41), .init(x: 79,y: 49))
            oval(60, 22, 12, 15, ink)
            oval(62, 24, 4, 5, 0xFFFFFF)
            oval(11, 42, 40, 25, 0x1571BA)
            oval(14, 40, 32, 16, 0x207FD4)
        case "🐻", "🐰", "🐱":
            let rabbit = symbol == "🐰", bear = symbol == "🐻"
            let base: UInt32 = rabbit ? 0xFFE4E9 : bear ? 0xBC7544 : 0xFFA52D
            let rim: UInt32 = rabbit ? 0xE5A6AD : bear ? 0x7A4224 : 0xE37919
            for x: CGFloat in [14, 60] {
                if rabbit {
                    bar(x + 2, 1, 24, 59, rim)
                    bar(x + 4, 1, 20, 56, base)
                    bar(x + 9, 10, 10, 41, 0xFF8796)
                } else if bear {
                    oval(x - 4, 12, 34, 37, rim)
                    oval(x + 3, 20, 20, 20, base)
                } else {
                    shape(rim, .init(x: x - 4, y: 58), .init(x: x, y: 11), .init(x: x + 29, y: 32))
                    shape(0xFFB950, .init(x: x, y: 52), .init(x: x + 4, y: 21), .init(x: x + 25, y: 35))
                }
            }
            oval(5, 28, 90, 68, rim)
            oval(6, 23, 88, 67, base)
            oval(31, 55, 38, 31, 0xFFF2D4)
            for x: CGFloat in [24, 66] {
                oval(x, 45, 10, 14, ink)
                oval(x + 2, 46, 4, 5, 0xFFFFFF)
            }
            oval(43, 58, 14, 10, ink)
            bar(48, 64, 4, 8, ink)
            bar(41, 70, 18, 4, ink)
        case "🥕":
            bar(44, 0, 12, 35, 0x2FB762)
            oval(21, 7, 24, 29, 0x81D140)
            oval(55, 7, 24, 29, 0x81D140)
            shape(0xE6781D, .init(x: 19,y: 44), .init(x: 81,y: 44), .init(x: 54,y: 95), .init(x: 46,y: 95))
            shape(0xFFA52A, .init(x: 19,y: 44), .init(x: 72,y: 44), .init(x: 47,y: 95))
            oval(19, 24, 62, 37, 0xFFA52A)
            bar(26, 42, 25, 6, 0xFFD775)
            bar(47, 61, 18, 6, 0xE6781D)
        case "🥣", "🪹":
            let nest = symbol == "🪹"
            let rim: UInt32 = nest ? 0xA85B27 : 0x126DAD
            let base: UInt32 = nest ? 0xE39639 : 0x23AEDF
            bar(26, 78, 48, 10, rim)
            oval(7, 22, 86, 62, base)
            oval(2, 13, 96, 43, rim)
            oval(10, 16, 80, 28, nest ? 0x854520 : 0xD6F5FF)
            if nest {
                bar(14, 50, 49, 7, 0xF8C960)
                bar(42, 64, 39, 7, 0xBF652B)
            } else {
                bar(20, 58, 16, 7, 0xA6E9FF)
            }
        default:
            bar(52, 8, 12, 35, 0x0789B6)
            bar(52, 6, 31, 10, 0x0789B6)
            shape(0xE14755, .init(x: 18,y: 32), .init(x: 82,y: 32), .init(x: 74,y: 94), .init(x: 26,y: 94))
            bar(11, 25, 78, 15, 0xFFA637)
            bar(15, 24, 70, 7, 0xFFDB70)
            oval(35, 51, 30, 30, 0xFFF7D8)
        }
    }
}
