import SwiftUI

/// Lazy, scrollable lesson trail. Unit headers pin natively, and a single
/// action area swaps between the current lesson and the selected preview.
struct PathMapView: View {
    let lessons: [PathMapNode]
    let onTap: (PathMapNode) -> Void
    /// 单元 banner 的指南按钮（Wave E2）：打开该单元的知识手册。
    var onGuideTap: ((Int) -> Void)? = nil
    /// 锁定单元 banner 的「⚡ 跳到这里」（Wave E2）：发起跳级测试。
    var onJumpTap: ((Int) -> Void)? = nil
    var focus: [MistakeEntry] = []
    var onFocus: (() -> Void)? = nil
    var footer: AnyView? = nil

    private let nodeSize: CGFloat = 82
    private let stepY: CGFloat = 96
    private static let offsets: [CGFloat] = [0, -0.7, -1, -0.7, 0, 0.7, 1, 0.7]

    // Keep the introduction and first chapter in the same green landscape.
    private static let palette: [(top: Color, ledge: Color)] = [
        (Color(hex: 0x49CE4C), Color(hex: 0x179942)),
        (Color(hex: 0x39BEF5), Color(hex: 0x138ECB)),
        (Color(hex: 0xFFBD38), Color(hex: 0xE88B1B)),
        (Color(hex: 0x28D3AB), Color(hex: 0x0CA583)),
        (Color(hex: 0xFF9478), Color(hex: 0xE6675D))
    ]

    private func unitColors(_ number: Int) -> (top: Color, ledge: Color) {
        Self.palette[(max(1, number) - 1) % Self.palette.count]
    }

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedIndex: Int?
    @AccessibilityFocusState private var previewFocused: Bool
    @State private var lockedShake = 0
    @State private var lockedIndex: Int?
    @State private var showLockedToast = false
    /// 锁定提示文案 —— 挑战节点与普通节点的解锁条件不同。
    @State private var lockedToastText = "先完成前面的课程再解锁哦"
    /// 结算返回时，刚从 current 变 completed 的节点做完成庆祝（金色 bounce + 星粒）。
    @State private var celebrationId: String?
    @State private var offscreenDirection: String?
    @State private var toastTask: Task<Void, Never>?

    private struct UnitSection: Identifiable {
        let id: Int
        let first: PathMapNode
        var rows: Range<Int>
        var completed: Int
        var total: Int
        var locked: Bool
        var lastLesson: Int?
    }

    /// Keep path order, including introductory activities whose unit numbers
    /// are deliberately out of sequence. Aggregate progress in one pass.
    private var units: [UnitSection] {
        var result: [UnitSection] = []
        for (index, node) in lessons.enumerated() {
            if result.last?.id != node.unitNumber {
                result.append(UnitSection(id: node.unitNumber, first: node, rows: index..<index,
                                          completed: 0, total: 0, locked: true))
            }
            let i = result.count - 1
            result[i].rows = result[i].rows.lowerBound..<(index + 1)
            if node.kind == .lesson {
                result[i].total += 1
                result[i].lastLesson = index
                if node.status == .completed { result[i].completed += 1 }
                if node.status != .locked { result[i].locked = false }
            }
        }
        return result
    }

    private var currentIndex: Int? {
        lessons.firstIndex { $0.status == .current && $0.kind == .lesson }
    }

    var body: some View {
        let current = currentIndex
        let sections = units
        ScrollViewReader { proxy in
            GeometryReader { geometry in
                let width = min(600, max(0, geometry.size.width - 32))
                ScrollView {
                    LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                        ForEach(sections) { unit in
                            Section {
                                ForEach(unit.rows, id: \.self) { index in
                                    if index == (current ?? lessons.count - 1), let first = focus.first {
                                        focusStop(first)
                                    }
                                    pathRow(index: index, unit: unit, width: width, current: current)
                                        .id(lessons[index].id)
                                }
                            } header: {
                                unitBannerView(unit)
                            }
                        }
                    }
                    .frame(width: width)
                    .padding(.bottom, 32)
                    .frame(maxWidth: .infinity)
                }
                .coordinateSpace(name: "pathViewport")
                .onPreferenceChange(VisibleRowsKey.self) { positions in
                    guard let current else { offscreenDirection = nil; return }
                    if let y = positions[current] {
                        offscreenDirection = y < 115 ? "arrow.up" : y > geometry.size.height - 35 ? "arrow.down" : nil
                    } else if let first = positions.keys.min() {
                        offscreenDirection = current < first ? "arrow.up" : "arrow.down"
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let direction = offscreenDirection, let current, selectedIndex == nil {
                        Button {
                            HapticEngine.shared.tap()
                            scroll(proxy, to: current)
                        } label: {
                            Image(systemName: direction)
                                .font(.system(size: 20, weight: .black))
                                .foregroundStyle(DuoColors.linkInk)
                                .frame(width: 48, height: 48)
                                .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
                                .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(DuoColors.border, lineWidth: 2) }
                                .background { RoundedRectangle(cornerRadius: Radius.card).fill(DuoColors.border).offset(y: 3) }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("back-to-current")
                        .accessibilityLabel("回到当前课程")
                        .padding(16)
                    }
                }
                .overlay(alignment: .bottom) { lockedToast }
                .onAppear {
                    if let current, current > 1 { scroll(proxy, to: current, animated: false) }
                }
                .onChange(of: current) { old, new in
                    selectedIndex = nil
                    if let old, lessons.indices.contains(old), lessons[old].status == .completed, !reduceMotion {
                        celebrationId = lessons[old].id
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
                            celebrationId = nil
                            if let new { scroll(proxy, to: new) }
                        }
                    } else if let new {
                        scroll(proxy, to: new)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let selectedIndex, lessons.indices.contains(selectedIndex) {
                    LearningActionDock { startPopup(index: selectedIndex) }
                } else if let footer {
                    LearningActionDock { footer }
                }
            }
            .background(DuoColors.bg)
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, to index: Int, animated: Bool = true) {
        guard lessons.indices.contains(index) else { return }
        withAnimation(animated && !reduceMotion ? .easeOut(duration: 0.35) : nil) {
            proxy.scrollTo(lessons[index].id, anchor: .center)
        }
    }

    // MARK: - Start popup

    @ViewBuilder
    private func startPopup(index: Int) -> some View {
        let node = lessons[index]
        let isExam = node.kind == .exam
        let unitNodes = lessons.filter { $0.kind == .lesson && $0.unitNumber == node.unitNumber }
        let lessonNo = (unitNodes.firstIndex(where: { $0.id == node.id }) ?? 0) + 1
        let subtitle = isExam ? "单元挑战 · \(node.questionCount) 道题" : "第 \(lessonNo) / \(unitNodes.count) 节"
        let title = isExam ? (node.status == .completed ? "再战一次" : "开始挑战")
                           : (node.status == .completed ? "再练一次" : "开始")

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(subtitle + (node.questionCount > 0 ? " · 最多 +\(maxXp(for: node)) XP" : ""))
                            .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                        Text(node.title)
                            .duoFont(.subhead).foregroundStyle(DuoColors.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityFocused($previewFocused)
                    .task(id: node.id) { previewFocused = true }
                }
                .id(node.id)
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 144)
                .fixedSize(horizontal: false, vertical: true)
                Button { withAnimation(reduceMotion ? nil : Motion.press) { selectedIndex = nil } } label: {
                    Image(systemName: "xmark").font(.system(size: 16, weight: .heavy))
                        .foregroundStyle(DuoColors.inkMuted)
                        .frame(width: 44, height: 44)
                        .background(DuoColors.surfaceAlt, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭课程预览")
            }
            if isExam, node.status != .completed {
                Text("答对 80% 就能赢得金色奖杯，挑战经验翻倍！")
                    .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
            }
            Button(title) {
                selectedIndex = nil
                onTap(node)
            }
            .buttonStyle(ChunkyButtonStyle(.primary))
            .accessibilityIdentifier(isExam ? "exam-start" : "lesson-start")
        }
    }

    /// Honest XP ceiling for the start bubble: full marks + perfect bonus,
    /// plus the first-3-star bonus while it's still winnable, weekend-aware.
    /// 挑战节点按 ×2 口径展示（与结算一致）。
    private func maxXp(for node: PathMapNode) -> Int {
        Economy.xpForLesson(
            correctCount: node.questionCount,
            perfect: true,
            firstPerfect: node.stars < 3,
            isWeekend: Economy.isWeekend(),
            isExam: node.kind == .exam
        )
    }

    private func unitBannerView(_ unit: UnitSection) -> some View {
        let colors = unitColors(unit.id)
        let node = unit.first
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text("\(node.displayLabel)  ·  \(unit.completed)/\(unit.total) 节")
                    .duoNumeral(.caption, weight: .bold)
                Text(node.unitTitle)
                    .duoFont(.heading, weight: .heavy)
                    .lineLimit(2).minimumScaleFactor(0.8)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.14), radius: 0, y: 1)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)

            if unit.locked, let onJumpTap {
                Button {
                    HapticEngine.shared.tap()
                    onJumpTap(unit.id)
                } label: {
                    Label("跳级", systemImage: "bolt.fill")
                        .duoFont(.caption, weight: .bold)
                        .padding(.horizontal, 8)
                        .frame(minHeight: 44)
                        .foregroundStyle(DuoColors.underWhite(colors.ledge))
                        .background(.white, in: .rect(cornerRadius: Radius.control))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("jump-here-u\(unit.id)")
                .accessibilityLabel("跳级测试，跳到\(node.displayLabel)")
            }
            if let onGuideTap {
                Button {
                    HapticEngine.shared.tap()
                    SFXEngine.shared.play(.tap)
                    onGuideTap(unit.id)
                } label: {
                    PathEmblem(kind: .book)
                        .frame(width: 42, height: 42)
                        .frame(width: 56, height: 52)
                        .background(.white.opacity(0.20), in: .rect(cornerRadius: 16))
                        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.62), lineWidth: 2) }
                        .background { RoundedRectangle(cornerRadius: 16).fill(colors.ledge.opacity(0.65)).offset(y: 4) }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("unit-guide-u\(unit.id)")
                .accessibilityLabel("\(node.displayLabel)知识手册")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.leading, 18)
        .padding(.trailing, 12)
        .padding(.vertical, 14)
        .background { UnitLandscape(top: colors.top, ledge: colors.ledge) }
        .padding(.top, 12)
        .padding(.bottom, 12)
        .background(DuoColors.bg)
    }

    private func pathRow(index: Int, unit: UnitSection, width: CGFloat, current: Int?) -> some View {
        let row = index - unit.rows.lowerBound
        let isCurrent = current == index
        let offset = Self.offsets[row % Self.offsets.count] * width * 0.24
        let next = Self.offsets[(row + 1) % Self.offsets.count] * width * 0.24
        let node = lessons[index]
        let progress = Double(unit.completed) / Double(max(1, unit.total))
        let withPanda = current.map {
            unit.rows.contains($0) && index == min($0 + 1, unit.rows.upperBound - 1)
        } ?? false
        let topInset: CGFloat = isCurrent ? 55 : 0
        return ZStack {
            if index < unit.rows.upperBound - 1 {
                let distance = stepY + (index + 1 == current ? 55 : 0)
                Path { path in
                    let from = CGPoint(x: width / 2 + offset, y: stepY / 2)
                    let to = CGPoint(x: width / 2 + next, y: stepY / 2 + distance)
                    path.move(to: from)
                    path.addCurve(to: to,
                                  control1: CGPoint(x: from.x, y: from.y + distance / 2),
                                  control2: CGPoint(x: to.x, y: to.y - distance / 2))
                }
                .stroke(node.status == .completed ? DuoColors.bee : DuoColors.border,
                        style: StrokeStyle(lineWidth: 7, lineCap: .round, dash: [2, 13]))
                .allowsHitTesting(false)
            }
            if row % 8 == 3 && !withPanda && width >= 286 {
                TrailFlowers()
                    .frame(width: min(78, width * 0.21), height: 56)
                    .offset(x: width * 0.285, y: 0)
            }
            if row % 4 == 0 && !withPanda && width >= 286 {
                GardenDetail()
                    .frame(width: min(68, width * 0.19), height: 54)
                    .offset(x: -width * 0.363, y: -12)
            }
            if withPanda || row % 4 == 2 {
                let size = min(184, width * 0.46)
                if withPanda {
                    let pandaSize = offset == 0 ? min(size, width * 0.32) : size
                    ZStack {
                        BambooIsland()
                        MascotView(mood: .wave, size: pandaSize * 0.76, allowsTap: true)
                            .offset(y: -pandaSize * 0.04)
                            .accessibilityLabel("熊猫聪聪")
                    }
                    .frame(width: pandaSize, height: pandaSize)
                    .offset(x: offset == 0 ? width * 0.335 : (offset > 0 ? -1 : 1) * width * 0.27)
                } else if current.map({ abs(index - $0) > 2 }) ?? true {
                    BambooIsland()
                        .frame(width: size * 0.56, height: size * 0.56)
                        .offset(x: (offset > 0 ? -1 : 1) * width * 0.26)
                }
            }
            nodeView(node: node, index: index, progress: progress, lastLesson: index == unit.lastLesson)
                .offset(x: offset)
            if isCurrent {
                Button { togglePreview(index) } label: {
                    Text(index == 0 ? "从这里开始" : "接着学")
                        .duoFont(.body, weight: .heavy)
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .foregroundStyle(DuoColors.successInk)
                        .padding(.horizontal, 17)
                        .padding(.bottom, 8)
                        .frame(height: 46)
                        .background { TrailSpeechBubble().fill(DuoColors.surface) }
                        .background { TrailSpeechBubble().fill(DuoColors.border).offset(y: 3) }
                        .overlay { TrailSpeechBubble().stroke(DuoColors.border, lineWidth: 2) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .offset(x: offset, y: -77)
                .accessibilityHidden(true)
            }
        }
        .frame(width: width, height: stepY)
        .background {
            GeometryReader { geometry in
                Color.clear.preference(key: VisibleRowsKey.self,
                                       value: [index: geometry.frame(in: .named("pathViewport")).midY])
            }
        }
        .padding(.top, topInset)
    }

    // MARK: - Node rendering

    private func focusStop(_ first: MistakeEntry) -> some View {
        Button {
            selectedIndex = nil
            HapticEngine.shared.tap()
            SFXEngine.shared.play(.tap)
            onFocus?()
        } label: {
            HStack(spacing: 14) {
                PathEmblem(kind: .practice).frame(width: 34, height: 34)
                    .frame(width: 56, height: 56)
                    .background(Color(hex: 0x7952D5), in: Circle())
                    .shadow(color: Color(hex: 0x5432A5), radius: 0, y: 4)
                VStack(alignment: .leading, spacing: 4) {
                    Text("专项练习 · \(focus.count) 题").duoFont(.subhead).foregroundStyle(DuoColors.ink)
                    Text(first.question.knowledgePoint.isEmpty ? first.lessonTitle ?? "复习错题" : first.question.knowledgePoint)
                        .duoFont(.body).foregroundStyle(DuoColors.inkMuted).lineLimit(2)
                    Text("不扣红心").duoFont(.caption).foregroundStyle(DuoColors.linkInk)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").bold().foregroundStyle(DuoColors.linkInk)
            }
            .padding(14)
            .multilineTextAlignment(.leading)
            .background(DuoColors.selectedFill, in: .rect(cornerRadius: Radius.card))
            .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(DuoColors.selectedBorder, lineWidth: 2) }
        }
        .buttonStyle(ChunkyChipStyle(ledgeColor: DuoColors.selectedBorder, isCapsule: false))
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("path-review")
        .padding(.vertical, 12)
    }

    private func togglePreview(_ index: Int) {
        HapticEngine.shared.tap()
        SFXEngine.shared.play(.tap)
        withAnimation(reduceMotion ? nil : Motion.reveal) {
            selectedIndex = selectedIndex == index ? nil : index
        }
    }

    private func nodeKind(at index: Int, node: PathMapNode, lastLesson: Bool) -> PathEmblem.Kind {
        if node.kind == .chest { return .chest }
        if node.kind == .exam { return .exam }
        if lastLesson { return .finish }
        return .star
    }

    private func nodeView(node: PathMapNode, index: Int, progress: Double, lastLesson: Bool) -> some View {
        let kind = nodeKind(at: index, node: node, lastLesson: lastLesson)
        let isCurrent = node.status == .current

        return Button {
            if node.status == .locked {
                selectedIndex = nil
                lockedIndex = index
                HapticEngine.shared.wrong()
                if !reduceMotion { withAnimation(.linear(duration: 0.4)) { lockedShake += 1 } }
                // 挑战节点的解锁条件是「本单元全通」，提示要说清楚。
                lockedToastText = node.kind == .exam
                    ? "完成本单元全部课程，就能开启单元挑战啦"
                    : "先完成前面的课程再解锁哦"
                showLockedHint()
            } else if node.kind == .chest {
                selectedIndex = nil
                // Unlocked chest: claim directly (no start popup). Already-
                // opened chests just acknowledge the tap.
                HapticEngine.shared.tap()
                if !node.chestClaimed {
                    SFXEngine.shared.play(.tap)
                    onTap(node)
                }
            } else {
                togglePreview(index)
            }
        } label: {
            ZStack {
                if isCurrent && node.kind == .lesson {
                    progressRing(progress: progress, tint: unitColors(node.unitNumber).top)
                }

                let locked = node.status == .locked || node.chestClaimed
                let (face, edge) = stoneColors(node)
                let diameter = isCurrent ? nodeSize : nodeSize - 6

                Ellipse()
                    .fill(edge.gradient)
                    .frame(width: diameter, height: diameter * 0.855)
                    .offset(y: 5)
                    .shadow(color: edge.opacity(0.18), radius: 2, y: 4)
                NodePressSink {
                    ZStack {
                        StoneFace(color: face, edge: edge, locked: locked)
                            .frame(width: diameter, height: diameter * 0.855)
                        PathEmblem(kind: kind, locked: locked, stars: node.stars,
                                   checked: node.chestClaimed || (kind == .exam && node.status == .completed))
                            .frame(width: diameter * 0.6, height: diameter * 0.6)
                    }
                    .offset(y: -3)
                }
                // 结算返回的完成庆祝：金色光晕 + 星粒迸发（ios-path-7）。
                if celebrationId == node.id {
                    NodeCompletionBurst(size: nodeSize)
                }
            }
            .overlay(alignment: .bottom) {
                if node.kind == .exam && isCurrent {
                    Text("挑战")
                        .duoFont(.caption, weight: .heavy)
                        .foregroundStyle(DuoColors.navy)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(DuoColors.bee, in: .capsule)
                        .offset(y: 9)
                }
            }
            .contentShape(Circle())
            .modifier(ShakeEffect(animatableData: CGFloat(lockedIndex == index ? lockedShake : 0)))
            .modifier(CelebrationPop(active: celebrationId == node.id))
        }
        .buttonStyle(PathNodeButtonStyle())
        .accessibilityIdentifier(
            node.kind == .chest ? "chest-node-\(node.id)"
            : node.kind == .exam ? "exam-node-\(node.id)"
            : "lesson-row-\(node.id)")
        .accessibilityLabel(node.kind == .chest
            ? "宝箱, \(node.status == .locked ? "未解锁" : node.chestClaimed ? "已领取" : "可领取")"
            : node.kind == .exam
            ? "\(node.title), \(node.status == .locked ? "未解锁" : node.conquered ? "已征服" : node.status == .completed ? "已完成" : "可挑战")"
            : "\(node.title), \(node.status == .completed ? "已完成" : node.status == .current ? "当前" : "未解锁")")
    }

    private func stoneColors(_ node: PathMapNode) -> (Color, Color) {
        if node.status == .locked || node.chestClaimed {
            return scheme == .dark
                ? (Color(hex: 0x394F5A), Color(hex: 0x172933))
                : (Color(hex: 0xD9E6ED), Color(hex: 0xAFC7D3))
        }
        if node.kind == .exam && !node.conquered {
            return (DuoColors.beetle, Color(hex: 0xA45FD6))
        }
        if node.status == .completed {
            return (DuoColors.bee, Color(hex: 0xED982B))
        }
        return unitColors(node.unitNumber)
    }

    // MARK: - Node visuals

    private func progressRing(progress: Double, tint: Color) -> some View {
        ZStack {
            Ellipse().fill(DuoColors.bg)
            Ellipse().stroke(DuoColors.border, lineWidth: 6)
            Ellipse()
                .trim(from: 0, to: progress)
                .stroke(tint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .frame(width: nodeSize + 8, height: nodeSize + 18)
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : Motion.reveal, value: progress)
        }
        .frame(width: nodeSize + 18, height: nodeSize + 8)
    }

    // MARK: - Locked toast

    @ViewBuilder
    private var lockedToast: some View {
        if showLockedToast {
            Text(lockedToastText)
                .duoFont(.caption)
                .foregroundStyle(DuoColors.bg)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(DuoColors.ink.opacity(0.9), in: .capsule)
                .padding(.bottom, 24)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func showLockedHint() {
        withAnimation(reduceMotion ? nil : Motion.reveal) { showLockedToast = true }
        UIAccessibility.post(notification: .announcement, argument: lockedToastText)
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { showLockedToast = false }
        }
    }
}

/// Only the rows materialized by the lazy stack report their positions.
private struct VisibleRowsKey: PreferenceKey {
    static let defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct TrailSpeechBubble: Shape {
    func path(in rect: CGRect) -> Path {
        let y = rect.maxY - 8
        let x = rect.midX
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + 14, y: 0))
        p.addLine(to: CGPoint(x: rect.maxX - 14, y: 0))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: 14), control: CGPoint(x: rect.maxX, y: 0))
        p.addLine(to: CGPoint(x: rect.maxX, y: y - 14))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - 14, y: y), control: CGPoint(x: rect.maxX, y: y))
        p.addLine(to: CGPoint(x: x + 9, y: y))
        p.addLine(to: CGPoint(x: x + 2, y: y + 7))
        p.addQuadCurve(to: CGPoint(x: x - 2, y: y + 7), control: CGPoint(x: x, y: y + 9))
        p.addLine(to: CGPoint(x: x - 9, y: y))
        p.addLine(to: CGPoint(x: 14, y: y))
        p.addQuadCurve(to: CGPoint(x: 0, y: y - 14), control: CGPoint(x: 0, y: y))
        p.addLine(to: CGPoint(x: 0, y: 14))
        p.addQuadCurve(to: CGPoint(x: 14, y: 0), control: .zero)
        p.closeSubpath()
        return p
    }
}

/// The width of the landscape follows its banner. The sky and hills live
/// behind the guide, leaving the text side calm even on very narrow windows.
private struct UnitLandscape: View {
    let top: Color
    let ledge: Color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.large, style: .continuous)
        ZStack {
            let shade = DuoColors.underWhite(ledge, minimum: 4.7)
            shape.fill(DuoColors.darken(shade, by: 0.09)).offset(y: 5)
            Canvas { ctx, size in
                let w = size.width, h = size.height
                let field = CGRect(origin: .zero, size: size)
                ctx.fill(Path(field), with: .linearGradient(Gradient(colors: [top, ledge]), startPoint: .zero, endPoint: CGPoint(x: w * 1.45, y: h)))
                ctx.fill(Path(ellipseIn: CGRect(x: w * 0.52, y: -h * 0.15, width: h * 1.65, height: h * 1.65)), with: .color(.white.opacity(0.08)))
                ctx.fill(Path(ellipseIn: CGRect(x: w * 0.57, y: h * 0.10, width: h, height: h)), with: .color(.white.opacity(0.1)))
                var far = Path()
                far.move(to: CGPoint(x: w * 0.34, y: h))
                far.addCurve(to: CGPoint(x: w, y: h * 0.3), control1: CGPoint(x: w * 0.58, y: h * 0.92), control2: CGPoint(x: w * 0.63, y: h * 0.02))
                far.addLine(to: CGPoint(x: w, y: h))
                far.closeSubpath()
                ctx.fill(far, with: .color(ledge.opacity(0.6)))
                var near = Path()
                near.move(to: CGPoint(x: w * 0.18, y: h))
                near.addCurve(to: CGPoint(x: w, y: h * 0.65), control1: CGPoint(x: w * 0.53, y: h * 0.38), control2: CGPoint(x: w * 0.68, y: h * 1.02))
                near.addLine(to: CGPoint(x: w, y: h))
                near.closeSubpath()
                ctx.fill(near, with: .color(top.opacity(0.7)))
                // Keep white captions on a solid field, with bright hills by the book.
                let sky = Gradient(stops: [.init(color: shade, location: 0),
                                           .init(color: shade, location: 0.40),
                                           .init(color: .clear, location: 0.92)])
                ctx.fill(Path(field), with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: w, y: 0)))
            }
            .clipShape(shape)
            shape.strokeBorder(.white.opacity(0.27), lineWidth: 2)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct StoneFace: View {
    let color: Color
    let edge: Color
    let locked: Bool

    var body: some View {
        ZStack {
            Ellipse().fill(LinearGradient(colors: [color, color, edge.opacity(0.64)], startPoint: .top, endPoint: .bottom))
            Ellipse().fill(LinearGradient(colors: [.white.opacity(0.32), .clear], startPoint: .top, endPoint: .center))
            Ellipse().strokeBorder(.white.opacity(locked ? 0.27 : 0.34), lineWidth: 2)
            Canvas { context, size in
                context.scaleBy(x: size.width / 100, y: size.height / 100)
                var glint = Path()
                glint.move(to: CGPoint(x: 17, y: 29))
                glint.addQuadCurve(to: CGPoint(x: 44, y: 11), control: CGPoint(x: 26, y: 14))
                context.stroke(glint, with: .color(.white.opacity(0.60)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                context.fill(Path(ellipseIn: CGRect(x: 9, y: 36, width: 6, height: 8)), with: .color(.white.opacity(0.60)))
            }
        }
    }
}

/// All lesson emblems share the same 100-unit drawing surface. Raised edges
/// and inset shading carry through from the path stones to the guide book.
private struct PathEmblem: View {
    enum Kind { case star, practice, chest, finish, exam, book }
    let kind: Kind
    var locked = false
    var stars = 0
    var checked = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { ctx, size in
            ctx.scaleBy(x: size.width / 100, y: size.height / 100)
            let base = locked ? Color(hex: scheme == .dark ? 0xA0BBC7 : 0x94ACBA) : .white
            let shadow = locked ? Color(hex: scheme == .dark ? 0x1C333F : 0x809EA9) : Color.black.opacity(0.17)
            func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat) -> Path {
                Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: radius)
            }
            func raised(_ path: Path, _ tint: Color, bevel: Color? = nil) {
                ctx.fill(path.offsetBy(dx: 0, dy: 4), with: .color(bevel ?? shadow))
                ctx.fill(path, with: .color(tint))
            }
            func line(_ path: Path, _ tint: Color, _ width: CGFloat) {
                ctx.stroke(path, with: .color(tint), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            func star(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ tint: Color) {
                var p = Path()
                for i in 0..<10 {
                    let angle = CGFloat(i) * .pi / 5 - .pi / 2
                    let radius = i.isMultiple(of: 2) ? r : r * 0.53
                    let pt = CGPoint(x: x + cos(angle) * radius, y: y + sin(angle) * radius)
                    if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                }
                p.closeSubpath()
                let expanded = p.strokedPath(StrokeStyle(lineWidth: r * 0.32, lineJoin: .round))
                ctx.fill(p, with: .color(tint))
                ctx.fill(expanded, with: .color(tint))
            }
            switch kind {
            case .star:
                if stars == 0 {
                    star(50, 56, 36, shadow)
                    star(50, 51, 36, base)
                } else {
                    star(50, 40, 28, shadow)
                    star(50, 36, 28, base)
                    for n in 0..<3 { star(26 + CGFloat(n) * 24, 83, 9, n < stars ? base : shadow) }
                }
            case .practice:
                ctx.translateBy(x: 50, y: 50)
                ctx.rotate(by: .degrees(-31))
                ctx.translateBy(x: -50, y: -50)
                raised(rounded(0, 43, 100, 14, 7), base)
                for x: CGFloat in [10, 72] {
                    raised(rounded(x, 20, 18, 60, 8), base)
                    ctx.fill(rounded(x + 3, 25, 5, 44, 3), with: .color(.white.opacity(0.35)))
                }
            case .finish:
                raised(rounded(15, 8, 12, 82, 6), base)
                var flag = Path()
                flag.move(to: CGPoint(x: 25, y: 14))
                flag.addCurve(to: CGPoint(x: 86, y: 17), control1: CGPoint(x: 52, y: -6), control2: CGPoint(x: 67, y: 32))
                flag.addLine(to: CGPoint(x: 86, y: 60))
                flag.addCurve(to: CGPoint(x: 25, y: 57), control1: CGPoint(x: 61, y: 74), control2: CGPoint(x: 58, y: 38))
                flag.closeSubpath()
                raised(flag, base)
                star(53, 32, 12, shadow)
            case .book:
                for side in 0..<2 {
                    var page = Path()
                    page.move(to: CGPoint(x: 50, y: 24))
                    page.addQuadCurve(to: CGPoint(x: 9, y: 13), control: CGPoint(x: 36, y: 11))
                    page.addLine(to: CGPoint(x: 9, y: 76))
                    page.addQuadCurve(to: CGPoint(x: 50, y: 87), control: CGPoint(x: 37, y: 75))
                    page.closeSubpath()
                    if side == 1 { page = page.applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 100, ty: 0)) }
                    line(page.offsetBy(dx: 0, dy: 5), Color(hex: 0x156DA8), 10)
                    raised(page, side == 0 ? .white : Color(hex: 0xDBF1FF), bevel: Color(hex: 0x75C9F9))
                    for y: CGFloat in [33, 47, 61] {
                        let x: CGFloat = side == 0 ? 19 : 81
                        let end: CGFloat = side == 0 ? 40 : 60
                        var rule = Path()
                        rule.move(to: CGPoint(x: x, y: y))
                        rule.addLine(to: CGPoint(x: end, y: y + 4))
                        line(rule, Color(hex: 0x93C9DB), 5)
                    }
                }
                ctx.fill(rounded(68, 10, 11, 28, 3), with: .color(Color(hex: 0xFF8336)))
            case .exam:
                let gold = locked ? base : Color(hex: 0xFFE052)
                for x: CGFloat in [6, 62] {
                    line(rounded(x, 17, 32, 36, 15), gold, 9)
                }
                raised(rounded(43, 56, 14, 26, 6), gold)
                raised(rounded(23, 78, 54, 12, 6), gold)
                var bowl = Path()
                bowl.move(to: CGPoint(x: 20, y: 10))
                bowl.addLine(to: CGPoint(x: 80, y: 10))
                bowl.addCurve(to: CGPoint(x: 20, y: 10), control1: CGPoint(x: 80, y: 88), control2: CGPoint(x: 20, y: 88))
                raised(bowl, gold)
                raised(rounded(17, 6, 66, 10, 5), gold)
                star(50, 35, 14, locked ? .white.opacity(0.65) : Color(hex: 0xF49E19))
            case .chest:
                let wood = locked ? base : Color(hex: 0xBD5833)
                raised(rounded(9, 19, 82, 68, 15), wood)
                raised(rounded(7, 43, 86, 13, 4), locked ? .white.opacity(0.5) : Color(hex: 0xFFDB52))
                raised(rounded(37, 39, 26, 25, 6), locked ? base : Color(hex: 0xFFF4BD))
                ctx.fill(rounded(45, 45, 10, 14, 5), with: .color(shadow))
            }
            if checked {
                ctx.fill(Path(ellipseIn: CGRect(x: 64, y: 62, width: 36, height: 36)), with: .color(Color(hex: 0x118942)))
                var check = Path()
                check.move(to: CGPoint(x: 73, y: 79))
                check.addLine(to: CGPoint(x: 80, y: 87))
                check.addLine(to: CGPoint(x: 92, y: 73))
                line(check, .white, 6)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A few hand-drawn leaves, pebbles and flowers give the trail a sense of
/// scale. They are intentionally decorative and never intercept touches.
private struct TrailFlowers: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 82, y: size.height / 56)
            let shadow = Color(hex: 0x7CDB9C)
            context.fill(Path(ellipseIn: CGRect(x: 8, y: 33, width: 59, height: 12)), with: .color(shadow.opacity(0.21)))
            for (x, dx) in [(29.0, -16.0), (31, -4), (42, 12), (46, 17)] {
                drawLeaf(&context, from: CGPoint(x: x, y: 38), dx: dx, dy: -16)
            }
            for (x, y, r) in [(23.0, 32.0, 3.0), (42, 23, 5), (56, 35, 3)] {
                for i in 0..<5 {
                    let angle = Double(i) * 2 * .pi / 5
                    let bounds = CGRect(x: x + cos(angle) * r * 1.25 - r, y: y + sin(angle) * r * 1.25 - r,
                                        width: r * 2, height: r * 2)
                    context.fill(Path(ellipseIn: bounds), with: .color(DuoColors.bee))
                }
                context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white))
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct GardenDetail: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 80, y: size.height / 64)
            context.fill(Path(ellipseIn: CGRect(x: 8, y: 32, width: 58, height: 16)),
                         with: .color(Color(hex: 0x69CE8A).opacity(0.18)))
            for (x, y, w) in [(28.0, 28.0, 23.0), (47.0, 35.0, 15.0), (60.0, 45.0, 7.0)] {
                let pebble = Path(roundedRect: CGRect(x: x, y: y, width: w, height: w * 0.62), cornerRadius: w * 0.30)
                context.fill(pebble.offsetBy(dx: 0, dy: 3), with: .color(Color(hex: 0xA6C2CE)))
                context.fill(pebble, with: .color(Color(hex: 0xC9DFE6)))
                context.fill(Path(ellipseIn: CGRect(x: x + 4, y: y + 2, width: w * 0.42, height: w * 0.16)), with: .color(.white.opacity(0.72)))
            }
            for (x, y, dx, dy) in [(23.0, 36.0, -14.0, -13.0), (26, 36, -1, -22), (28, 35, 12, -16)] {
                drawLeaf(&context, from: CGPoint(x: x, y: y), dx: dx, dy: dy)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private func drawLeaf(_ context: inout GraphicsContext, from p: CGPoint, dx: CGFloat, dy: CGFloat) {
    let end = CGPoint(x: p.x + dx, y: p.y + dy)
    let middle = CGPoint(x: p.x + dx * 0.5, y: p.y + dy * 0.5)
    var leaf = Path()
    leaf.move(to: p)
    leaf.addQuadCurve(to: end, control: CGPoint(x: middle.x + dy * 0.46, y: middle.y - dx * 0.46))
    leaf.addQuadCurve(to: p, control: CGPoint(x: middle.x - dy * 0.46, y: middle.y + dx * 0.46))
    let colors = Gradient(colors: [Color(hex: 0x1EAA65), Color(hex: 0x88E359)])
    context.fill(leaf, with: .linearGradient(colors, startPoint: p, endPoint: end))
    var vein = Path()
    vein.move(to: p)
    vein.addLine(to: end)
    vein.addQuadCurve(to: p, control: CGPoint(x: middle.x - dy * 0.46, y: middle.y + dx * 0.46))
    context.fill(vein, with: .color(Color(hex: 0x087F54).opacity(0.23)))
}

struct BambooIsland: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 160, y: size.height / 160)
            let mint = Color(hex: 0xBCF377)
            let green = Color(hex: 0x76D84C)
            let deep = Color(hex: 0x219D5C)
            func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: Color) {
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h)), with: .color(color))
            }
            oval(10, 116, 144, 32, deep.opacity(0.13))
            oval(6, 110, 148, 33, deep)
            oval(6, 106, 148, 34, green)
            oval(6, 102, 148, 33, mint)
            oval(25, 109, 110, 18, green.opacity(0.6))
            oval(39, 111, 81, 15, deep.opacity(0.35))
            for (x, y, count) in [(20.0, 59.0, 3), (123.0, 35.0, 4), (136.0, 66.0, 2)] {
                for n in 0..<count {
                    let yy = y + Double(n * 20)
                    let rect = CGRect(x: x, y: yy, width: 10, height: 20)
                    let colors = Gradient(colors: [green, deep])
                    context.fill(Path(roundedRect: rect, cornerRadius: 2),
                                 with: .linearGradient(colors, startPoint: rect.origin, endPoint: CGPoint(x: x + 10, y: yy)))
                    context.fill(Path(roundedRect: CGRect(x: x + 1, y: yy + 3, width: 2, height: 14), cornerRadius: 1), with: .color(mint))
                    oval(x - 1, yy, 12, 4, deep)
                    oval(x - 1, yy - 1, 12, 3, mint)
                }
                let point = CGPoint(x: x + 5, y: y + 2)
                drawLeaf(&context, from: point, dx: -19, dy: -9)
                drawLeaf(&context, from: point, dx: 1, dy: -21)
                drawLeaf(&context, from: point, dx: 18, dy: -14)
            }
            for (x, dx) in [(18.0, -13.0), (20, 3), (29, 10), (137, 14), (132, -6)] {
                drawLeaf(&context, from: CGPoint(x: x, y: 114), dx: dx, dy: -23)
            }
            for (x, y) in [(16.0, 106.0), (31.0, 116.0), (132.0, 113.0)] {
                oval(x - 7, y - 4, 14, 14, deep.opacity(0.28))
                for i in 0..<5 {
                    let angle = Double(i) * 2 * .pi / 5
                    oval(x + cos(angle) * 5 - 4, y + sin(angle) * 5 - 4, 8, 8, .white)
                }
                oval(x - 3, y - 3, 6, 6, DuoColors.fox)
                oval(x - 2, y - 3, 4, 4, DuoColors.bee)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

// MARK: - Press style (顶面下沉，底座不动 — ios-path-12)

/// ButtonStyle 把按压状态注入 environment，让 label 里的 `NodePressSink`
/// 只下沉顶面 —— 3D 底座保持原位，更接近真实按钮的物理感。
private struct NodePressedKey: EnvironmentKey {
    static let defaultValue = false
}

private extension EnvironmentValues {
    var pathNodePressed: Bool {
        get { self[NodePressedKey.self] }
        set { self[NodePressedKey.self] = newValue }
    }
}

private struct PathNodeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.pathNodePressed, configuration.isPressed)
    }
}

/// 包住节点「顶面」的容器：按压时向下沉到底座上。
private struct NodePressSink<Content: View>: View {
    @Environment(\.pathNodePressed) private var pressed
    @ViewBuilder var content: Content

    var body: some View {
        content
            .offset(y: pressed ? 7 : 0)
            .animation(.easeOut(duration: 0.1), value: pressed)
    }
}

// MARK: - Completion celebration (ios-path-7)

/// current → completed 的金色弹跳：结算返回时该节点先「跳一下」再交棒。
private struct CelebrationPop: ViewModifier {
    let active: Bool
    @State private var popped = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(active && popped ? 1.0 : (active ? 0.98 : 1.0))
            .onChange(of: active) { _, isActive in
                guard isActive else { popped = false; return }
                withAnimation(.spring(response: 0.35, dampingFraction: 0.45)) { popped = true }
            }
            .onAppear {
                if active {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.45)) { popped = true }
                }
            }
    }
}

/// 金色光晕 + 星粒迸发（配合节点从绿变金 + 单元进度环生长）。
private struct NodeCompletionBurst: View {
    let size: CGFloat
    @State private var burst = false

    var body: some View {
        ZStack {
            // 金色光晕扩散
            Circle()
                .stroke(DuoColors.bee.opacity(burst ? 0 : 0.8), lineWidth: 5)
                .frame(width: size + 6, height: size + 6)
                .scaleEffect(burst ? 1.8 : 1.0)

            // 星粒向外迸发
            ForEach(0..<8, id: \.self) { i in
                let angle = Double(i) / 8 * 2 * .pi
                Image(systemName: "star.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(DuoColors.bee)
                    .opacity(burst ? 0 : 1)
                    .offset(
                        x: burst ? cos(angle) * (size * 0.95) : cos(angle) * (size * 0.4),
                        y: burst ? sin(angle) * (size * 0.95) : sin(angle) * (size * 0.4)
                    )
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            SFXEngine.shared.play(.star)
            HapticEngine.shared.success()
            withAnimation(.easeOut(duration: 0.85)) { burst = true }
        }
    }
}

// MARK: - Node building

/// Shared builder for a book's path nodes: lesson nodes with status/stars, a
/// chest node after every 5th lesson of a unit (see `Chest.slots`), plus a
/// trophy「单元挑战」node closing each unit that ships an exam lesson
/// (Wave E1). Used by both the Home tab and BookDetailView so the two paths
/// can't drift.
@MainActor
enum PathNodeBuilder {
    static func nodes(
        bookId: String,
        lessons: [PathLessonMeta],
        progressStore: ProgressStore,
        examSlots: [ExamSlot] = []
    ) -> [PathMapNode] {
        var foundCurrent = false
        let chestByAfterLesson = Dictionary(
            uniqueKeysWithValues: Chest.slots(bookId: bookId, lessons: lessons)
                .map { ($0.afterLessonId, $0) }
        )
        let examByUnit = Dictionary(
            uniqueKeysWithValues: examSlots.map { ($0.unitNumber, $0) }
        )
        var nodes: [PathMapNode] = []
        for (i, row) in lessons.enumerated() {
            let stars = progressStore.stars(for: row.id) ?? 0
            let isCompleted = stars > 0
            let status: LessonStatus
            if isCompleted {
                status = .completed
            } else if !foundCurrent {
                status = .current
                foundCurrent = true
            } else {
                status = .locked
            }
            nodes.append(PathMapNode(
                id: row.id,
                title: row.title,
                unitNumber: row.unitNumber,
                unitTitle: row.unitTitle,
                status: status,
                stars: stars,
                questionCount: row.questionCount,
                unitLabel: row.unitLabel
            ))
            if let slot = chestByAfterLesson[row.id] {
                nodes.append(PathMapNode(
                    id: slot.id,
                    title: "宝箱",
                    unitNumber: slot.unitNumber,
                    unitTitle: slot.unitTitle,
                    status: isCompleted ? .completed : .locked,
                    stars: 0,
                    kind: .chest,
                    chestClaimed: progressStore.isChestClaimed(slot.id),
                    unitLabel: row.unitLabel
                ))
            }
            // 单元最后一节普通课之后挂「单元挑战」奖杯节点：
            // 本单元全部普通课完成才解锁；accuracy ≥ 0.8 视为征服（金色态）。
            let isLastOfUnit = i + 1 >= lessons.count || lessons[i + 1].unitNumber != row.unitNumber
            if isLastOfUnit, let exam = examByUnit[row.unitNumber] {
                let unitDone = lessons
                    .filter { $0.unitNumber == row.unitNumber }
                    .allSatisfy { progressStore.isLessonCompleted($0.id) }
                let result = progressStore.progress.completedLessons[exam.lessonId]
                let examStatus: LessonStatus = result != nil
                    ? .completed
                    : unitDone ? .current : .locked
                nodes.append(PathMapNode(
                    id: exam.lessonId,
                    title: exam.title,
                    unitNumber: exam.unitNumber,
                    unitTitle: exam.unitTitle,
                    status: examStatus,
                    stars: result?.stars ?? 0,
                    kind: .exam,
                    conquered: (result?.accuracy ?? 0) >= 0.8,
                    questionCount: exam.questionCount,
                    unitLabel: row.unitLabel
                ))
            }
        }
        return nodes
    }
}

// MARK: - Data model

struct PathMapNode: Identifiable, Hashable {
    enum Kind: Hashable { case lesson, chest, exam }

    let id: String
    let title: String
    let unitNumber: Int
    let unitTitle: String
    let status: LessonStatus
    let stars: Int
    var kind: Kind = .lesson
    /// Chest nodes only: whether the reward was already collected.
    var chestClaimed: Bool = false
    /// Exam nodes only: accuracy ≥ 0.8 conquered the unit (golden trophy).
    var conquered: Bool = false
    /// Lesson nodes only: drives the "+N XP" line in the start popup (0 = unknown).
    var questionCount: Int = 0
    var unitLabel: String? = nil
    var displayLabel: String { unitLabel ?? "第 \(unitNumber) 单元" }
}
