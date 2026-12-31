import SwiftUI

/// Tools only propose answers. Grade stays the single authority for scoring.
enum MathTool {
    static func usesTrack(_ q: Question) -> Bool {
        guard [.calculation, .wordProblem, .fillBlank].contains(q.type),
              let n = Int(q.answer), (0...20).contains(n), String(n) == q.answer else { return false }
        return q.type == .calculation || q.type == .wordProblem || q.question.contains(where: { "＋－□=+−".contains($0) })
    }

    static func partition(_ prompt: String) -> (total: Int, first: Int)? {
        let text = prompt.replacingOccurrences(of: " ", with: "")
        for pattern in [#"^([0-9]+)和几组成([0-9]+)"#, #"^([0-9]+)可以分成([0-9]+)和[□几]"#] {
            guard let range = text.range(of: pattern, options: .regularExpression) else { continue }
            let parts = text[range].split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            guard parts.count == 2 else { continue }
            let first = pattern.contains("组成") ? parts[0] : parts[1]
            let total = pattern.contains("组成") ? parts[1] : parts[0]
            if (2...20).contains(total), (1..<total).contains(first) { return (total, first) }
        }
        return nil
    }

    static func pieces(_ q: Question) -> [PuzzlePiece]? {
        guard q.type == .choice, (2...4).contains(q.options.count) else { return nil }
        let shapes = q.options.compactMap(PuzzlePiece.init)
        return shapes.count == q.options.count ? shapes : nil
    }

    static func mark(_ number: Int, maximum: Int = 20) -> Int {
        min(maximum, max(0, number))
    }
}

struct CountingBoard: View {
    let symbols: [Character]
    let locked: Bool
    @State private var order: [Int] = []
    @Environment(\.accessibilityReduceMotion) private var reduced

    static func parse(_ text: String) -> (symbols: [Character], prompt: String)? {
        let stem = text.hasPrefix("数一数：") ? String(text.dropFirst(4)) : text
        let prefix = stem.prefix { "★●○△".contains($0) || $0.isWhitespace }
        let objects = prefix.filter { !$0.isWhitespace }
        let rest = stem.dropFirst(prefix.count).drop(while: { "。 ，".contains($0) })
        guard (1...20).contains(objects.count), rest.contains("几") else { return nil }
        return (Array(objects), String(rest))
    }

    var body: some View {
        VStack(spacing: 8) {
            FlowRow {
                ForEach(symbols.indices, id: \.self) { index in
                    let mark = order.firstIndex(of: index)
                    let name = symbols[index] == "★" ? "星星" : symbols[index] == "△" ? "三角形" : "圆点"
                    Button {
                        withAnimation(reduced ? nil : Motion.press) {
                            if let mark { order.remove(at: mark) } else { order.append(index) }
                        }
                        HapticEngine.shared.tap()
                        SFXEngine.shared.play(.tap, pitchStep: order.count)
                    } label: {
                        ZStack {
                            StudyShape(kind: symbols[index] == "★" ? .star : symbols[index] == "△" ? .triangle : .circle,
                                       tint: mark != nil ? DuoColors.humpback : symbols[index] == "★" ? DuoColors.bee : DuoColors.macaw)
                                .frame(width: 37, height: 37)
                            if let mark {
                                Text("\(mark + 1)").duoNumeral(.body).foregroundStyle(.white)
                                    .offset(y: symbols[index] == "△" ? 4 : 0)
                            }
                        }
                        .frame(width: 44, height: 46).contentShape(Rectangle())
                    }
                    .buttonStyle(StudyPressStyle())
                    .accessibilityIdentifier("counter-\(index)")
                    .accessibilityLabel("\(name) \(index + 1)")
                    .accessibilityValue(mark.map { "第 \($0 + 1) 个" } ?? "还没数")
                    .disabled(locked)
                }
            }
            .frame(maxWidth: CGFloat(symbols.count * 52 - 8))
            Text(order.isEmpty ? "点一点，数一数" : "数到了 \(order.count) 个")
                .duoFont(.caption, weight: .bold)
                .foregroundStyle(DuoColors.inkMuted)
                .contentTransition(.numericText())
                .opacity(locked && order.isEmpty ? 0 : 1)
        }
    }
}

/// A draggable thumb and step controls share their binding with the keyboard.
struct NumberWorkbench: View {
    let prompt: String
    let answer: String
    let onChange: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var value: Int? { Int(answer).flatMap { (0...20).contains($0) ? $0 : nil } }
    private let color = DuoColors.linkInk

    var body: some View {
        VStack(spacing: 14) {
            if let split = MathTool.partition(prompt) {
                SplitTray(total: split.total, target: split.first, onChange: onChange)
            } else {
                HStack {
                    Text("拖动数轴").duoFont(.subhead)
                    Spacer()
                    Text(value.map { "\($0 / 10) 个十 · \($0 % 10) 个一" } ?? "每排 10 颗")
                        .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                }
                VStack(spacing: 6) {
                    ForEach(0..<2) { row in
                        HStack(spacing: 5) {
                            ForEach(1...10, id: \.self) { i in
                                let active = row * 10 + i <= (value ?? 0)
                                Circle().fill(active ? (row == 0 ? DuoColors.macaw : DuoColors.bee) : DuoColors.border)
                                    .aspectRatio(1, contentMode: .fit)
                                    .shadow(color: active ? (row == 0 ? DuoColors.whale : DuoColors.fox) : Color.clear, radius: 0, y: 2)
                                    .padding(.leading, i == 6 ? 5 : 0)
                            }
                        }
                        .frame(maxWidth: 340)
                    }
                }.accessibilityHidden(true)
            }
            GeometryReader { geometry in
                let width = max(1, geometry.size.width - 36)
                ZStack(alignment: .topLeading) {
                    Capsule().fill(DuoColors.border).frame(width: width, height: 7).offset(x: 18, y: 21)
                    Capsule().fill(DuoColors.macaw).frame(width: width * CGFloat(value ?? 0) / 20, height: 7).offset(x: 18, y: 21)
                    ForEach(0...20, id: \.self) { i in
                        let major = i.isMultiple(of: 5)
                        VStack(spacing: 3) {
                            Capsule().fill(major ? DuoColors.inkMuted : DuoColors.inkMuted.opacity(0.5))
                                .frame(width: 2, height: major ? 14 : 8)
                            if major { Text("\(i)").duoNumeral(.caption) }
                        }
                        .frame(width: 36)
                        .offset(x: CGFloat(i) * width / 20, y: 29)
                    }
                    Text(value.map(String.init) ?? "?")
                        .duoNumeral(.subhead).foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(DuoColors.humpback, in: Circle())
                        .shadow(color: DuoColors.navy.opacity(0.28), radius: 1, y: 3)
                        .offset(x: width * CGFloat(value ?? 0) / 20, y: 3)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    set(Int(((drag.location.x - 18) * 20 / width).rounded()))
                })
            }
            .frame(height: 70)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("数轴，零到二十")
            .accessibilityIdentifier("math-track")
            .accessibilityValue(value.map(String.init) ?? "未选")
            .accessibilityAdjustableAction { set((value ?? 0) + ($0 == .increment ? 1 : -1)) }
            HStack {
                step(-1)
                Spacer()
                Text("也可以直接输入").duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                Spacer()
                step(1)
            }
        }
        .foregroundStyle(DuoColors.ink)
        .padding(16)
        .background(DuoColors.selectedFill.opacity(0.56), in: .rect(cornerRadius: Radius.card))
    }

    private func set(_ raw: Int) {
        let next = MathTool.mark(raw)
        guard value != next else { return }
        HapticEngine.shared.tap()
        SFXEngine.shared.play(.tap, pitchStep: next / 3)
        onChange(String(next))
    }

    private func step(_ delta: Int) -> some View {
        Button { set((value ?? 0) + delta) } label: {
            Image(systemName: delta > 0 ? "plus" : "minus").font(.title3.bold())
                .frame(width: 54, height: 44)
                .foregroundStyle(color).background(DuoColors.canvas, in: .rect(cornerRadius: Radius.card))
        }
        .buttonStyle(ChunkyChipStyle(isCapsule: false))
        .fixedSize()
        .accessibilityLabel(delta > 0 ? "加一" : "减一")
    }
}

private struct SplitTray: View {
    let total: Int
    let target: Int
    let onChange: (String) -> Void
    @State private var left = Set<Int>()
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        VStack(spacing: 10) {
            Text("把 \(target) 颗珠子移到左边，右边还剩多少？")
                .duoFont(.subhead).frame(maxWidth: .infinity, alignment: .leading)
            HStack(alignment: .top, spacing: 12) {
                tray(true)
                tray(false)
            }
            Text("点一下珠子，或长按后拖到另一边").duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
        }
    }

    private func tray(_ isLeft: Bool) -> some View {
        let items = (0..<total).filter { left.contains($0) == isLeft }
        return VStack(spacing: 6) {
            Text("\(items.count)").duoNumeral(.heading)
                .foregroundStyle(DuoColors.ink)
                .contentTransition(.numericText())
                .accessibilityLabel((isLeft ? "左边" : "右边") + "\(items.count) 颗")
            LazyVGrid(columns: [.init(.adaptive(minimum: 44), spacing: 2)], spacing: 2) {
                ForEach(items, id: \.self) { bead in
                    Button { move(bead, toLeft: !isLeft) } label: {
                        StudyShape(kind: .circle, tint: isLeft ? DuoColors.macaw : DuoColors.bee)
                            .frame(width: 30, height: 30).frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }.buttonStyle(StudyPressStyle())
                    .accessibilityLabel(isLeft ? "移到右边" : "移到左边")
                    .draggable("bead-\(bead)")
                }
            }
        }
        .padding(6).frame(maxWidth: .infinity, minHeight: 100, alignment: .top)
        .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
        .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(DuoColors.selectedBorder, style: .init(lineWidth: 2, dash: [5, 4])) }
        .dropDestination(for: String.self) { values, _ in
            guard let id = values.first, id.hasPrefix("bead-"), let bead = Int(id.dropFirst(5)),
                  (0..<total).contains(bead), left.contains(bead) != isLeft else { return false }
            move(bead, toLeft: isLeft)
            return true
        }
    }

    private func move(_ bead: Int, toLeft: Bool) {
        withAnimation(reduced ? nil : Motion.reveal) {
            if toLeft { left.insert(bead) } else { left.remove(bead) }
        }
        HapticEngine.shared.tap()
        SFXEngine.shared.play(.tap, pitchStep: left.count)
        onChange(String(total - left.count))
    }
}

struct PuzzlePiece {
    enum Kind { case star, triangle, rectangle, square, circle, cylinder, box, cube, ball }
    let kind: Kind
    let tint: Color

    init?(_ option: String) {
        let option = option.trimmingCharacters(in: .whitespaces)
        let shapes: [(String, Kind)] = [("三角形", .triangle), ("长方形", .rectangle), ("正方形", .square),
                                        ("圆形", .circle), ("圆柱", .cylinder), ("长方体", .box), ("正方体", .cube), ("球", .ball)]
        guard let match = shapes.first(where: { option.contains($0.0) }) else { return nil }
        guard let range = option.range(of: match.0),
              ["", "两张", "两块", "两个", "黄色", "蓝色", "红色", "绿色", "紫色"].contains(String(option[..<range.lowerBound])),
              ["", "体", "纸片", "积木"].contains(String(option[range.upperBound...])) else { return nil }
        kind = match.1
        if option.contains("黄") { tint = DuoColors.bee }
        else if option.contains("红") { tint = DuoColors.cardinal }
        else if option.contains("蓝") { tint = DuoColors.macaw }
        else if option.contains("绿") { tint = DuoColors.feather }
        else if option.contains("紫") { tint = DuoColors.beetle }
        else { tint = kind == .box ? DuoColors.fox : DuoColors.macaw }
    }
}

struct StudyShape: View {
    let kind: PuzzlePiece.Kind
    let tint: Color

    var body: some View {
        Canvas { ctx, size in
            ctx.scaleBy(x: size.width / 100, y: size.height / 100)
            let dark = DuoColors.darken(tint, by: 0.21)
            let paint = GraphicsContext.Shading.linearGradient(Gradient(colors: [tint, dark]), startPoint: .init(x: 14, y: 10), endPoint: .init(x: 96, y: 120))
            func polygon(_ points: [(CGFloat, CGFloat)]) -> Path {
                Path { p in
                    for (i, pair) in points.enumerated() {
                        let point = CGPoint(x: pair.0, y: pair.1)
                        if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
                    }
                    p.closeSubpath()
                }
            }
            let face: Path
            switch kind {
            case .triangle:
                face = polygon([(50, 7), (98, 88), (2, 88)])
            case .star:
                let n = 10
                face = polygon((0..<n).map { i in
                    let a = CGFloat(i) * 2 * .pi / CGFloat(n)
                    let r: CGFloat = i % 2 != 0 ? 26 : 48
                    return (50 + r * sin(a), 49 - r * cos(a))
                })
            case .circle, .ball:
                face = Path(ellipseIn: CGRect(x: 6, y: 5, width: 88, height: 88))
                if kind == .ball {
                    ctx.fill(face, with: .radialGradient(Gradient(colors: [.white, tint, dark]), center: .init(x: 31, y: 27), startRadius: 1, endRadius: 60))
                    return
                }
            case .cylinder:
                let cap = Path(ellipseIn: CGRect(x: 16, y: 5, width: 68, height: 28))
                ctx.fill(cap.offsetBy(dx: 0, dy: 61), with: .color(dark))
                ctx.fill(Path(CGRect(x: 16, y: 19, width: 68, height: 61)), with: paint)
                ctx.fill(cap, with: .color(tint))
                ctx.fill(cap, with: .color(.white.opacity(0.30)))
                return
            case .box, .cube:
                let y: CGFloat = kind == .cube ? 24 : 54
                ctx.fill(polygon([(5,y),(29,y-19),(95,y-19),(95,71),(71,90),(5,90)]), with: .color(dark))
                ctx.fill(polygon([(5,y),(29,y-19),(95,y-19),(71,y)]), with: .color(tint))
                ctx.fill(polygon([(5,y),(29,y-19),(95,y-19),(71,y)]), with: .color(.white.opacity(0.32)))
                ctx.fill(Path(CGRect(x: 5, y: y, width: 66, height: 90-y)), with: paint)
                return
            case .rectangle: face = Path(roundedRect: .init(x: 4,y: 22,width: 92,height: 52), cornerRadius: 5)
            case .square: face = Path(roundedRect: .init(x: 9,y: 8,width: 82,height: 82), cornerRadius: 5)
            }
            ctx.fill(face.offsetBy(dx: 0, dy: 6), with: .color(dark))
            ctx.fill(face, with: paint)
            ctx.stroke(face, with: .color(.white.opacity(0.23)), lineWidth: 3)
        }
    }
}

private enum CompactMathKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var compactMathTools: Bool {
        get { self[CompactMathKey.self] }
        set { self[CompactMathKey.self] = newValue }
    }
}

struct ShapePuzzle: View {
    @Environment(\.compactMathTools) private var compact
    let question: Question
    let pieces: [PuzzlePiece]
    let answer: String
    let checked: Bool
    let onChange: (String) -> Void
    @State private var targeted = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var house: Bool { question.question.contains("屋顶") }
    private var car: Bool { question.question.contains("车轮") }

    var body: some View {
        VStack(spacing: compact ? 6 : 12) {
            if !checked {
                HStack(spacing: 8) {
                    if house || car {
                        Text(house ? "把屋顶拼上去" : "给小车装上车轮")
                            .duoFont(.subhead).foregroundStyle(DuoColors.ink)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    Text("点一下，或长按后拖进框里")
                        .duoFont(house || car ? .caption : .subhead).foregroundStyle(DuoColors.ink)
                }
                ZStack {
                    if house || car {
                        Ellipse().fill(DuoColors.ink.opacity(0.10))
                            .frame(width: house ? 116 : 180, height: 11).offset(y: 49)
                    }
                    if house {
                        RoundedRectangle(cornerRadius: 5).fill(DuoColors.macaw)
                            .frame(width: 76, height: 48).offset(y: 26)
                        HStack(alignment: .top, spacing: 7) {
                            window
                            RoundedRectangle(cornerRadius: 3).fill(.white).frame(width: 19, height: 31)
                                .overlay(alignment: .trailing) {
                                    Circle().fill(DuoColors.macaw).frame(width: 5, height: 5).padding(2)
                                }
                            window
                        }
                        .offset(y: 34)
                    } else if car {
                        RoundedRectangle(cornerRadius: 14).fill(DuoColors.bee).frame(width: 90, height: 40).offset(y: -23)
                        HStack(spacing: 5) {
                            ForEach(0..<2, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 6).fill(.white).frame(width: 35, height: 18)
                            }
                        }.offset(y: -29)
                        RoundedRectangle(cornerRadius: 9).fill(DuoColors.fox).frame(width: 155, height: 34)
                            .overlay(alignment: .trailing) {
                                Capsule().fill(.white).frame(width: 12, height: 7).padding(6)
                            }
                            .offset(y: -4)
                    }
                    HStack(spacing: 40) {
                        slot
                        if car { slot }
                    }.offset(y: house ? (compact ? -14 : -18) : car ? 22 : 0)
                }
                .frame(maxWidth: .infinity, minHeight: compact ? 108 : 126)
                .background(targeted ? DuoColors.correctFill : DuoColors.selectedFill, in: .rect(cornerRadius: Radius.card))
                .dropDestination(for: String.self) { items, _ in
                    guard let id = items.first, let i = pieces.indices.first(where: { id == "piece-\($0)" }) else { return false }
                    choose(i)
                    return true
                } isTargeted: { targeted = $0 }
                .accessibilityHidden(true)
            }
            LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 10) {
                ForEach(pieces.indices, id: \.self) { i in
                    let state = state(i)
                    Button { choose(i) } label: {
                        let layout = compact ? AnyLayout(HStackLayout(spacing: 5)) : AnyLayout(VStackLayout(spacing: 6))
                        layout {
                            StudyShape(kind: pieces[i].kind, tint: pieces[i].tint)
                                .frame(width: compact ? 31 : 50, height: compact ? 31 : 50)
                            Text(question.options[i]).duoFont(compact ? .caption : .body, weight: .bold)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .optionCard(state: state)
                        .overlay(alignment: .topTrailing) {
                            lessonChoiceMark(for: state)
                                .padding(6).accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(OptionCardButtonStyle(state: state))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("answer-option-\(letter(i))")
                    .accessibilityAddTraits(answer == letter(i) ? .isSelected : [])
                    .accessibilityValue(state == .correct ? "正确答案" : state == .wrong ? "答错了" : "")
                    .draggable("piece-\(i)") {
                        StudyShape(kind: pieces[i].kind, tint: pieces[i].tint).frame(width: 72, height: 72)
                    }
                    .disabled(checked)
                }
            }
        }
    }

    private var window: some View {
        RoundedRectangle(cornerRadius: 2).fill(.white)
            .frame(width: 13, height: 13)
            .overlay {
                Rectangle().fill(DuoColors.macaw).frame(width: 2)
                Rectangle().fill(DuoColors.macaw).frame(height: 2)
            }
    }

    @ViewBuilder private var slot: some View {
        let width: CGFloat = car ? 46 : 92
        if let i = pieces.indices.first(where: { letter($0) == answer }) {
            StudyShape(kind: pieces[i].kind, tint: pieces[i].tint)
                .frame(width: width, height: house ? (compact ? 52 : 61) : width)
                .id(i).transition(reduced ? .identity : .scale.combined(with: .opacity))
        } else {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(DuoColors.linkInk.opacity(0.65), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                .frame(width: width, height: house ? 58 : width)
                .overlay { Text("?").duoFont(.heading).foregroundStyle(DuoColors.linkInk) }
        }
    }

    private func letter(_ i: Int) -> String { String(UnicodeScalar(65 + i)!) }
    private func state(_ i: Int) -> OptionCardState {
        if checked && Grade.correctChoiceLetter(question: question) == letter(i) { return .correct }
        if answer == letter(i) { return checked ? .wrong : .selected }
        return .default
    }

    private func choose(_ i: Int) {
        guard !checked else { return }
        withAnimation(reduced ? nil : Motion.reveal) { onChange(letter(i)) }
        HapticEngine.shared.tap()
        SFXEngine.shared.play(.tap)
        AudioPlayer.shared.playOption(question, index: i)
    }
}
