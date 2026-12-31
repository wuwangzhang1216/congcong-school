import SwiftUI

/// Lazy, scrollable lesson trail. Unit headers pin natively, and a single
/// anchored preview stays beside the tapped lesson while the map is visible.
struct PathMapView: View {
    var greeting: PandaGreeting? = nil
    @State private var greetingID: UUID?
    let bookId: String
    let lessons: [PathMapNode]
    let onTap: (PathMapNode) -> Void
    var stageLabel: String? = nil
    /// 打开本单元的指南。
    var onGuideTap: ((Int) -> Void)? = nil
    /// 锁定单元 banner 的「⚡ 跳到这里」（Wave E2）：发起跳级测试。
    var onJumpTap: ((Int) -> Void)? = nil
    var focus: [MistakeEntry] = []
    var onFocus: (() -> Void)? = nil
    var footer: ((Bool) -> AnyView)? = nil
    var shortcuts: [AnyView] = []
    var directStart: ((PathMapNode) -> Void)? = nil

    /// On the phone the current lesson has one direct action, beside the
    /// star while visible and in the dock when the learner browses away.
    private var inlineStart: Bool { directStart != nil && typeSize < .xxLarge }

    // One 70 × 57 pt face, 8 pt of travel and a separate progress track.
    private let nodeSize: CGFloat = 70
    private let stepY: CGFloat = 86

    private func previewWidth(_ size: CGSize) -> CGFloat {
        let cap: CGFloat = typeSize.isAccessibilitySize ? 420 : 341
        return min(cap, max(0, size.width - 32))
    }
    private static let offsets: [CGFloat] = [0, -0.68, -1, -0.68, 0, 0.68, 1, 0.68]

    // Keep the introduction and first chapter in the same green landscape.
    private static let palette: [(top: Color, ledge: Color)] = [
        (DuoColors.feather, DuoColors.treeFrog),
        (DuoColors.macaw, DuoColors.whale),
        (Color(hex: 0xFFBD38), Color(hex: 0xE88B1B)),
        (Color(hex: 0x28D3AB), Color(hex: 0x0CA583)),
        (Color(hex: 0xFF9478), Color(hex: 0xE6675D))
    ]

    private func unitColors(_ number: Int) -> (top: Color, ledge: Color) {
        Self.palette[(max(1, number) - 1) % Self.palette.count]
    }

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.displayScale) private var displayScale
    @Environment(\.layoutDirection) private var layoutDirection
    private func titleInk(on color: Color) -> Color {
        return contrast == .increased || color == Self.palette[2].top ? DuoColors.navy : .white
    }
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedIndex: Int?
    @State private var previewCount = 0
    @AccessibilityFocusState private var previewFocused: Bool
    @State private var lockedShake = 0
    @State private var lockedIndex: Int?
    @State private var showLockedToast = false
    /// 锁定提示文案 —— 挑战节点与普通节点的解锁条件不同。
    @State private var lockedToastText = "先完成前面的课程再解锁哦"
    /// 结算返回时，刚从 current 变 completed 的节点做完成庆祝（金色 bounce + 星粒）。
    @State private var celebrationId: String?
    @State private var arrivalBeat = 0
    @State private var arrival: Task<Void, Never>?
    @State private var offscreenDirection: String?
    @State private var toastTask: Task<Void, Never>?

    private struct UnitSection: Identifiable {
        let id: Int
        let first: PathMapNode
        var theme: Int { max(id, 0) % 5 }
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
                let width = min(600, max(0, geometry.size.width - 48))
                ScrollView {
                    LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                        if typeSize.isAccessibilitySize || shortcuts.count > lessons.count {
                            ForEach(shortcuts.indices, id: \.self) { index in
                                shortcuts[index].padding(.top, 6)
                            }
                        }
                        ForEach(sections) { unit in
                            Section {
                                ForEach(unit.rows, id: \.self) { index in
                                    pathRow(index: index, unit: unit, width: width, current: current)
                                        .id(lessons[index].id)
                                    if index == (current ?? lessons.count - 1), let first = focus.first {
                                        focusStop(first)
                                    }
                                }
                            } header: {
                                unitBannerView(unit, isCurrent: current.map { unit.rows.contains($0) } ?? false)
                            }
                        }
                    }
                    .frame(width: width)
                    .padding(.bottom, inlineStart ? 96 : 32)
                    .frame(maxWidth: .infinity)
                }
                .coordinateSpace(name: "pathViewport")
                .onPreferenceChange(VisibleRowsKey.self) { positions in
                    guard let current else { offscreenDirection = nil; return }
                    if let y = positions[current] {
                        offscreenDirection = y < 128 ? "arrow.up" : y > geometry.size.height - 34 ? "arrow.down" : nil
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
                        .buttonStyle(StudyPressStyle())
                        .accessibilityIdentifier("back-to-current")
                        .accessibilityLabel("回到当前课程")
                        .padding(16)
                        .padding(.bottom, inlineStart ? 76 : 0)
                    }
                }
                .accessibilityHidden(selectedIndex != nil)
                .onAppear {
                    if let current, current > 1 || (current == 1 && geometry.size.height < 410) {
                        scroll(proxy, to: current, animated: false)
                    }
                }
                .onChange(of: current) { old, new in
                    selectedIndex = nil
                    arrival?.cancel()
                    celebrationId = nil
                    if let old, lessons.indices.contains(old), lessons[old].status == .completed, !reduceMotion {
                        celebrationId = lessons[old].id
                        arrival = Task { @MainActor in
                            do { try await Task.sleep(for: .milliseconds(780)) } catch { return }
                            celebrationId = nil
                            if let new { scroll(proxy, to: new); arrivalBeat += 1 }
                        }
                    } else if let new {
                        scroll(proxy, to: new)
                    }
                }
                .onDisappear {
                    arrival?.cancel()
                    greetingID = nil
                    toastTask?.cancel()
                    celebrationId = nil
                    showLockedToast = false
                    selectedIndex = nil
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if selectedIndex == nil, let footer, !inlineStart || current == nil {
                    LearningActionDock { footer(offscreenDirection != nil) }
                }
            }
            .overlay(alignment: .bottom) {
                // Overlay instead of changing the scroll viewport as a row
                // crosses the edge. This keeps the visibility test stable.
                if inlineStart, current != nil, selectedIndex == nil, offscreenDirection != nil, let footer {
                    LearningActionDock { footer(true) }
                        .transition(.opacity)
                }
            }
            .overlayPreferenceValue(PathNodeAnchors.self) { anchors in
                GeometryReader { space in
                    if let index = selectedIndex, lessons.indices.contains(index) {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { dismissPreview() }
                            .accessibilityHidden(true)
                        if let anchor = anchors[index], !space[anchor].isEmpty {
                            anchoredPreview(index: index, bounds: space[anchor], size: space.size)
                        }
                    } else if showLockedToast {
                        let rect = lockedIndex.flatMap { anchors[$0] }.map { space[$0] }
                        lockedToast(rect: rect, size: space.size)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if let id = greetingID, let greeting, selectedIndex == nil, !showLockedToast {
                    PandaGreetingView(greeting: greeting)
                        .learningCard()
                        .padding(16)
                        .allowsHitTesting(false)
                        .task(id: id) {
                            do { try await Task.sleep(for: .seconds(3)) } catch { return }
                            greetingID = nil
                        }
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

    private func dismissPreview() {
        withAnimation(reduceMotion ? nil : Motion.press) { selectedIndex = nil }
    }

    /// Anchor to the actual pressed stone, including its path offset. Flip up
    /// near the tab bar. Keep a centred fallback for large type / split view.
    private func anchoredPreview(index: Int, bounds: CGRect, size: CGSize) -> some View {
        let node = lessons[index]
        let palette = unitColors(node.unitNumber)
        let color = palette.top
        let inset: CGFloat = 13
        let minimum: CGFloat = node.kind == .exam || node.title.count > 10 ? 260 : 204
        let canPoint = typeSize <= .xLarge && bounds.midY > 0 && bounds.midY < size.height
        let below = canPoint && size.height - bounds.maxY >= minimum
        let above = canPoint && !below && bounds.minY >= minimum
        let width = previewWidth(size)
        // Start on a whole point even when centring an odd-width card.
        // Give the trailing gutter the remainder and keep the tip on the node.
        let gutter = (size.width - width) / 2
        let remainder = gutter - gutter.rounded(.down)
        let centerX = size.width / 2 + (layoutDirection == .rightToLeft ? remainder : -remainder)
        let pixel = 1 / displayScale
        let dx = max(0, width / 2 - 30)
        let tip = min(dx, max(-dx, bounds.midX - centerX))
        let pivot = UnitPoint(x: 0.5 + tip / max(1, width), y: below ? 0 : above ? 1 : 0.5)
        // Leave enough contrast for the lettering on the tinted button face.
        let ink = DuoColors.underWhite(palette.ledge, minimum: contrast == .increased ? 7 : 5.5)
        return startPopup(index: index, color: ink, fill: color)
            .modifier(PreviewContentReveal())
            .padding(.horizontal, 15)
            .padding(.top, 16)
            // Trim the bottom edge only, preserving the button's baseline.
            .padding(.bottom, 16 - pixel)
            .frame(width: width)
            .frame(minHeight: 165 - pixel)
            .background(color, in: .rect(cornerRadius: Radius.card, style: .circular))
            .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .circular))
            .background(alignment: below ? .top : .bottom) {
                if above || below {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 8))
                        path.addLine(to: CGPoint(x: 8, y: 0))
                        path.addLine(to: CGPoint(x: 16, y: 8))
                        path.closeSubpath()
                    }
                    .fill(color)
                    .frame(width: 16, height: 8)
                    .scaleEffect(y: below ? 1 : -1)
                    .offset(x: tip, y: below ? -8 : 8)
                }
            }
            .modifier(PreviewExpansion(pivot: pivot, reduced: reduceMotion))
            .transition(reduceMotion ? .opacity : .scale(scale: 0.88, anchor: pivot).combined(with: .opacity))
            .padding(.trailing, 2 * remainder)
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: below ? .top : above ? .bottom : .center)
            .padding(.top, below ? bounds.maxY + inset : 8)
            .padding(.bottom, above ? size.height - bounds.minY + inset + 4 : 12)
            .accessibilityAction(.escape) { dismissPreview() }
    }

    private func startPopup(index: Int, color: Color, fill: Color) -> some View {
        let node = lessons[index]
        let titleInk = titleInk(on: fill)
        let isExam = node.kind == .exam
        let unitNodes = lessons.filter { $0.kind == .lesson && $0.unitNumber == node.unitNumber }
        let lessonNo = (unitNodes.firstIndex(where: { $0.id == node.id }) ?? 0) + 1
        let subtitle = isExam ? "单元挑战 · \(previewCount) 道题" : "第 \(lessonNo) 课，共 \(unitNodes.count) 课"
        let title = node.remainingQuestions != nil ? "继续或重来" :
            (isExam ? (node.status == .completed ? "再战一次" : "开始挑战")
                    : (node.status == .completed ? "再练一次" : "开始"))
        let details = node.savedProgress.map { " · \($0)" } ?? ""
        let reward = node.remainingQuestions == nil && previewCount > 0 ? " · 最多 +\(maxXp(for: node)) XP" : ""

        return VStack(alignment: .leading, spacing: 16) {
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    Text(node.title)
                        .duoFont(.subhead, weight: .heavy)
                        .foregroundStyle(titleInk)
                        .shadow(color: titleInk == .white ? .black.opacity(0.13) : .clear, radius: 0, y: 1)
                    Text(subtitle + details)
                        .duoFont(.body, weight: .semibold)
                    if isExam, node.status != .completed {
                        Text("答对 80% 得金杯，经验翻倍。")
                            .duoFont(.caption)
                    }
                }
                .foregroundStyle(titleInk)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityFocused($previewFocused)
                .accessibilityAction(named: "关闭课程预览") { dismissPreview() }
                .task(id: node.id) { previewFocused = true }
            }
            .id(node.id)
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: typeSize.isAccessibilitySize ? 220 : 116)
            .fixedSize(horizontal: false, vertical: true)
            Button {
                selectedIndex = nil
                HapticEngine.shared.tap()
                onTap(node)
            } label: {
                Text(title + reward)
                    .duoFont(.button, weight: .heavy)
                    .foregroundStyle(color)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background {
                        ZStack {
                            Color.white
                            if contrast != .increased {
                                fill.opacity(scheme == .dark ? 0.08 : 0.10)
                                if !reduceMotion {
                                    CourseButtonHighlight().id(node.id)
                                }
                            }
                        }
                        .clipShape(.rect(cornerRadius: Radius.card, style: .circular))
                    }
            }
            .buttonStyle(PreviewButtonStyle())
            .accessibilityIdentifier(isExam ? "exam-start" : "lesson-start")
        }
    }

    /// Honest XP ceiling for the start bubble: full marks + perfect bonus,
    /// plus the first-3-star bonus while it's still winnable, weekend-aware.
    /// 挑战节点按 ×2 口径展示（与结算一致）。
    private func maxXp(for node: PathMapNode) -> Int {
        Economy.xpForLesson(
            correctCount: previewCount,
            perfect: true,
            firstPerfect: node.stars < 3,
            isWeekend: Economy.isWeekend(),
            isExam: node.kind == .exam
        )
    }

    private func unitBannerView(_ unit: UnitSection, isCurrent: Bool) -> some View {
        let colors = unitColors(unit.id)
        let edge = colors.top == DuoColors.feather ? DuoColors.mapGreenEdge : colors.ledge
        let titleInk = unit.locked ? DuoColors.ink : self.titleInk(on: colors.top)
        let headingInk: Color = if unit.locked {
            DuoColors.inkMuted
        } else if titleInk != .white {
            titleInk
        } else {
            colors.top == DuoColors.feather ? Color(hex: 0xCDF0B4) : .white.opacity(0.70)
        }
        let node = unit.first
        let heading = stageLabel.map { "\($0)，\(node.displayLabel)" } ?? node.displayLabel
        let goal = node.learningGoal
        let guideWidth: CGFloat = 56
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                // Keep the unit visible even when the jump action needs space.
                ViewThatFits(in: .horizontal) {
                    Text(unit.locked ? node.displayLabel : heading).fixedSize(horizontal: true, vertical: false)
                    Text(node.displayLabel).lineLimit(2)
                }
                .font(.system(.subheadline, design: .rounded, weight: .heavy))
                .foregroundStyle(headingInk)
                Text(goal)
                    .duoFont(.subhead, weight: .heavy)
                    .foregroundStyle(titleInk)
                    .lineLimit(2).minimumScaleFactor(0.9)
            }
            .padding(.top, 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(heading)，\(goal)")
            .accessibilityValue("已完成 \(unit.completed) 节，共 \(unit.total) 节")
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)

            if unit.locked, let onJumpTap {
                Button {
                    HapticEngine.shared.tap()
                    onJumpTap(unit.id)
                } label: {
                    Text("跳级")
                        .duoFont(.body, weight: .heavy)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 12)
                        .frame(minWidth: 54, minHeight: 44)
                        .foregroundStyle(DuoColors.linkInk)
                        .background(DuoColors.surface, in: .rect(cornerRadius: Radius.control))
                        .overlay { RoundedRectangle(cornerRadius: Radius.control).strokeBorder(DuoColors.border, lineWidth: 2) }
                }
                .buttonStyle(StudyPressStyle())
                .accessibilityIdentifier("jump-here-u\(unit.id)")
                .accessibilityLabel("跳级测试，跳到\(node.displayLabel)")
            }
            if let onGuideTap {
                Button {
                    HapticEngine.shared.tap()
                    SFXEngine.shared.play(.tap)
                    onGuideTap(unit.id)
                } label: {
                    UnitGuideIcon(ink: unit.locked ? DuoColors.inkMuted : titleInk)
                        .frame(width: 22 - 1 / displayScale, height: 22 - 1 / displayScale)
                        .frame(width: 22, height: 22, alignment: .topLeading)
                        .padding(.leading, 2)
                        .frame(width: guideWidth, height: 52)
                        .contentShape(Rectangle())
                }
                .buttonStyle(StudyPressStyle())
                .accessibilityIdentifier("unit-guide-u\(unit.id)")
                .accessibilityLabel("\(node.displayLabel)指南")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.leading, 16)
        .padding(.trailing, onGuideTap == nil ? 16 : 0)
        .padding(.vertical, 10)
        .background {
            let face = RoundedRectangle(cornerRadius: 14, style: .continuous)
            if !unit.locked { face.fill(edge).offset(y: 4) }
            face.fill(unit.locked ? DuoColors.surfaceAlt : colors.top)
        }
        .overlay(alignment: .trailing) {
            if onGuideTap != nil {
                Rectangle().fill(unit.locked ? DuoColors.border : edge)
                    .frame(width: 2)
                    .padding(.trailing, guideWidth - 2)
                    .allowsHitTesting(false)
            }
        }
        .padding(.top, 12)
        .overlay(alignment: .top) {
            if isCurrent, colors.top == DuoColors.feather, contrast != .increased,
               Calendar.current.component(.month, from: .now) == 12 {
                UnitSnowCap(guideWidth: guideWidth)
                    .padding(.horizontal, -10)
                    .frame(height: 52)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .padding(.bottom, 16)
        .background(DuoColors.bg)
    }

    private func pathRow(index: Int, unit: UnitSection, width: CGFloat, current: Int?) -> some View {
        let row = index - unit.rows.lowerBound
        let isCurrent = current == index
        let offset = Self.offsets[row % Self.offsets.count] * width * 0.13
        let hasShortcut = !typeSize.isAccessibilitySize && shortcuts.count <= lessons.count && shortcuts.indices.contains(index)
        let node = lessons[index]
        let progress = Double(unit.completed) / Double(max(1, unit.total))
        let withPanda = current.map {
            unit.rows.contains($0) && index == min($0 + 1, unit.rows.upperBound - 1)
        } ?? false
        // Only the first diagonal after the active stone is shorter. Keep
        // the regular stride for later rows, large type and practice stops.
        let firstDescent = inlineStart && focus.isEmpty && row > 0 && current == index - 1 && node.status == .locked
        let topInset: CGFloat = firstDescent ? -9.5 : 0
        return ZStack {
            if hasShortcut {
                shortcuts[index]
                    .opacity(selectedIndex != nil && index > 0 ? 0 : showLockedToast && contrast != .increased ? 0.58 : 1)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: selectedIndex)
                    .offset(x: 34 - width / 2)
            }
            if row % 8 == 3 && !withPanda && !isCurrent && width >= 286 && row + 1 == unit.rows.count {
                TrailFlowers()
                    .frame(width: min(78, width * 0.21), height: 56)
                    .saturation(0.3)
                    .opacity(0.7)
                    .offset(x: width * 0.285, y: 0)
            }
            if row % 4 == 0 && !withPanda && !hasShortcut && !isCurrent && width >= 286 {
                let scene = row % 8 == 0 ? unit.theme : (unit.theme + 2) % 5
                let side = min(104, width * 0.24)
                TrailLandmark(scene: scene, active: !unit.locked)
                    .saturation(unit.locked ? 0.1 : 0.55)
                    .opacity(unit.locked ? 0.52 : 0.85)
                    .frame(width: side, height: side * 0.86)
                    .offset(x: (row % 8 == 0 ? -1 : 1) * width * 0.336, y: -2)
            }
            if withPanda || row % 4 == 2 {
                let size = min(116, width * 0.32)
                if withPanda {
                    let nearPractice = index == (current ?? -2) + 1 && !focus.isEmpty
                    let pandaSize = offset == 0 ? min(size, width * 0.29) : size
                    let hop = reduceMotion ? 0 : pandaSize
                    let side: CGFloat = offset > 0 ? -1 : 1
                    ZStack {
                        BambooIsland().saturation(0.38)
                        MascotView(mood: greeting?.mood.pose ?? .wave, size: pandaSize * 0.76, allowsTap: true,
                                   onGreeting: { if greeting != nil { greetingID = UUID() } },
                                   focus: showLockedToast ? (offset > 0 ? 0.75 : -0.75) : nil)
                            .offset(y: -pandaSize * 0.04)
                            .keyframeAnimator(initialValue: CGFloat.zero, trigger: arrivalBeat) { content, lift in
                                content.offset(y: lift * hop)
                            } keyframes: { _ in
                                CubicKeyframe(0.03, duration: 0.12)
                                CubicKeyframe(-0.14, duration: 0.22)
                                SpringKeyframe(0, duration: 0.36, spring: .bouncy)
                            }
                            .accessibilityLabel("熊猫聪聪")
                            .accessibilityValue(greeting?.message ?? "")
                            .accessibilityIdentifier("trail-panda")
                    }
                    .frame(width: pandaSize, height: pandaSize)
                    .offset(x: (isCurrent && inlineStart ? -side : side) * width * (offset == 0 ? 0.335 : 0.29),
                            y: nearPractice || isCurrent ? 0 : 32)
                    .saturation(showLockedToast ? 0.15 : 0.82)
                    .opacity(selectedIndex != nil ? 0 : showLockedToast ? 0.36 : 1)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: selectedIndex)
                    .allowsHitTesting(selectedIndex == nil)
                } else if !hasShortcut && (current.map({ abs(index - $0) > 2 }) ?? true) {
                    BambooIsland()
                        .saturation(0.18)
                        .opacity(0.65)
                        .frame(width: size * 0.56, height: size * 0.56)
                        .offset(x: (offset > 0 ? -1 : 1) * width * 0.26)
                }
            }
            nodeView(node: node, index: index, progress: progress, lastLesson: index == unit.lastLesson)
                .anchorPreference(key: PathNodeAnchors.self, value: .bounds) { [index: $0] }
                .offset(x: offset)
            if isCurrent, inlineStart, offscreenDirection == nil, let directStart {
                directAction(node: node, offset: offset, width: width, start: directStart)
                    .opacity(selectedIndex != nil ? 0 : showLockedToast && contrast != .increased ? 0.48 : 1)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: selectedIndex)
                    .allowsHitTesting(selectedIndex == nil)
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

    /// The star opens a preview. The adjoining button enters the lesson
    /// immediately, including a saved session, without a second tap.
    private func directAction(node: PathMapNode, offset: CGFloat, width: CGFloat,
                              start: @escaping (PathMapNode) -> Void) -> some View {
        let right = offset <= 0
        let direction: CGFloat = right ? 1 : -1
        let available = width / 2 + abs(offset) - 54
        let action = node.remainingQuestions == nil ? "开始学习" : "继续学习"
        let remaining = node.savedProgress
        let buttonWidth = max(64, min(available, remaining == nil ? 84 : 136))
        let ink = scheme == .dark ? DuoColors.successInk : DuoColors.underWhite(unitColors(node.unitNumber).ledge)
        return Button { start(node) } label: {
            HStack(spacing: 6) {
                Text(remaining == nil ? "开始" : "继续")
                    .duoFont(.button, weight: .heavy)
                if let done = node.solvedQuestions, let left = node.remainingQuestions {
                    Text("\(done)/\(done + left)").duoNumeral(.body, weight: .bold)
                }
            }
            .foregroundStyle(ink)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 6)
            .frame(width: buttonWidth, height: 44)
            .background {
                let shape = TrailActionBubble(pointsLeft: right)
                shape.fill(DuoColors.border).offset(y: 3)
                shape.fill(DuoColors.surface)
                shape.stroke(DuoColors.border, lineWidth: 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(StudyPressStyle())
        .accessibilityIdentifier("home-continue")
        .accessibilityLabel(action)
        .accessibilityValue("\(node.title)，" + (remaining ?? "\(node.questionCount) 道题"))
        .accessibilityHint(remaining == nil ? "进入本课" : "直接回到未完成的题目")
        .offset(x: offset + direction * (54 + buttonWidth / 2))
    }

    // MARK: - Node rendering

    private func focusStop(_ first: MistakeEntry) -> some View {
        Button {
            selectedIndex = nil
            HapticEngine.shared.tap()
            SFXEngine.shared.play(.tap)
            onFocus?()
        } label: {
            HStack(spacing: 8) {
                PathEmblem(kind: .practice).frame(width: 18, height: 18)
                    .frame(width: 26, height: 26)
                    .background(Color(hex: 0x78689A), in: Circle())
                Text("错题练习 · \(focus.count) 题").duoFont(.body, weight: .bold)
                Image(systemName: "chevron.right").font(.caption.bold()).accessibilityHidden(true)
            }
            .foregroundStyle(DuoColors.inkMuted)
            .padding(.horizontal, 12)
            .frame(minHeight: 48)
            .background(DuoColors.surfaceAlt, in: .capsule)
        }
        .buttonStyle(StudyPressStyle())
        .accessibilityHint(LessonPreview.title(lessonId: first.lessonId, fallback: first.question.knowledgePoint.isEmpty ? first.lessonTitle ?? "复习错题" : first.question.knowledgePoint))
        .accessibilityValue("不扣红心")
        .accessibilityIdentifier("path-review")
        .padding(.vertical, 12)
    }

    private func togglePreview(_ index: Int) {
        toastTask?.cancel()
        showLockedToast = false
        HapticEngine.shared.tap()
        SFXEngine.shared.play(.tap)
        if selectedIndex != index {
            let node = lessons[index]
            previewCount = node.questionCount > 0 ? node.questionCount :
                ((try? DataLoader.shared.loadLesson(bookId: bookId, lessonId: node.id).questions.count) ?? 0)
        }
        // Resolve the viewport position without interpolating its padding.
        // Only the card itself expands, once its real anchor is available.
        withAnimation(!reduceMotion && selectedIndex == index ? Motion.press : nil) {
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
                let diameter = nodeSize

                Ellipse()
                    .fill(edge)
                    .frame(width: diameter, height: diameter * (57.0 / 70.0))
                    .offset(y: 5)
                    .shadow(color: edge.opacity(locked ? 0 : 0.12), radius: 1, y: 3)
                NodePressSink {
                    ZStack {
                        StoneFace(color: face, edge: edge, locked: locked)
                            .frame(width: diameter, height: diameter * (57.0 / 70.0))
                        PathEmblem(kind: node.status == .locked && node.kind == .lesson ? .lock : kind,
                                   locked: locked, stars: node.stars,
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
            return (DuoColors.lockedNodeTop, DuoColors.lockedNodeLedge)
        }
        if node.kind == .exam && !node.conquered {
            return (DuoColors.beetle, Color(hex: 0xA45FD6))
        }
        if node.status == .completed {
            return (DuoColors.bee, Color(hex: 0xED982B))
        }
        let palette = unitColors(node.unitNumber)
        return (palette.top, palette.top == DuoColors.feather ? DuoColors.mapGreenEdge : palette.ledge)
    }

    // MARK: - Node visuals

    private func progressRing(progress: Double, tint: Color) -> some View {
        Ellipse()
            .fill(DuoColors.bg)
            .frame(width: 84, height: 76)
            .overlay { Ellipse().strokeBorder(DuoColors.border, lineWidth: 6) }
            .overlay {
                Ellipse()
                    .trim(from: 0, to: progress)
                    .stroke(tint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .frame(width: 70, height: 78)
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : Motion.reveal, value: progress)
            }
    }

    // MARK: - Locked toast

    private func lockedToast(rect: CGRect?, size: CGSize) -> some View {
        let box = rect ?? .zero
        let width = previewWidth(size) + 2
        let remainder = (size.width - width).truncatingRemainder(dividingBy: 2)
        let centerX = size.width / 2 + (layoutDirection == .rightToLeft ? remainder : -remainder) / 2
        let room: CGFloat = typeSize.isAccessibilitySize ? 200 : 108
        let below = rect != nil && size.height - box.maxY >= room
        let above = rect != nil && !below && box.minY >= room
        let limit = max(0, width / 2 - 28)
        let tip = min(limit, max(-limit, box.midX - centerX))
        let fill = scheme == .dark ? DuoColors.surface : DuoColors.bgSoft
        return Text(lockedToastText)
            .duoFont(.subhead, weight: .bold)
            .foregroundStyle(DuoColors.inkMuted)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(width: width)
            .frame(minHeight: 60)
            .background(fill, in: .rect(cornerRadius: Radius.card))
            .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(DuoColors.border, lineWidth: 2) }
            .background(alignment: below ? .top : .bottom) {
                if above || below {
                    RoundedRectangle(cornerRadius: 2).fill(fill)
                        .overlay { RoundedRectangle(cornerRadius: 2).strokeBorder(DuoColors.border, lineWidth: 2) }
                        .frame(width: 16, height: 16)
                        .rotationEffect(.degrees(45))
                        .offset(x: tip, y: below ? -7 : 7)
                }
            }
            .transition(reduceMotion ? .opacity : .scale(scale: 0.92).combined(with: .opacity))
            .padding(.trailing, remainder)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: below ? .top : above ? .bottom : .center)
            .padding(.top, below ? max(0, box.maxY + 21) : 0)
            .padding(.bottom, above ? max(0, size.height - box.minY + 21) : 0)
            .allowsHitTesting(false)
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

private struct PathNodeAnchors: PreferenceKey {
    static let defaultValue: [Int: Anchor<CGRect>] = [:]
    static func reduce(value: inout [Int: Anchor<CGRect>], nextValue: () -> [Int: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, latest in latest }
    }
}

/// Only the rows materialized by the lazy stack report their positions.
private struct VisibleRowsKey: PreferenceKey {
    static let defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct TrailActionBubble: Shape {
    let pointsLeft: Bool

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, y = rect.midY, r: CGFloat = 14
        var path = Path()
        path.move(to: CGPoint(x: 0, y: y - 8))
        path.addLine(to: CGPoint(x: -7, y: y - 1))
        path.addQuadCurve(to: CGPoint(x: -7, y: y + 1), control: CGPoint(x: -8, y: y))
        path.addLine(to: CGPoint(x: 0, y: y + 8))
        path.addArc(tangent1End: CGPoint(x: 0, y: h), tangent2End: CGPoint(x: w, y: h), radius: r)
        path.addArc(tangent1End: CGPoint(x: w, y: h), tangent2End: CGPoint(x: w, y: 0), radius: r)
        path.addArc(tangent1End: CGPoint(x: w, y: 0), tangent2End: .zero, radius: r)
        path.addArc(tangent1End: .zero, tangent2End: CGPoint(x: 0, y: h), radius: r)
        path.closeSubpath()
        if pointsLeft { return path }
        return path.applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: w, ty: 0))
    }
}

/// The existing 12 pt gutter above the pinned header contains the crest.
/// Only the two outside corners dip past the banner's text insets.
private struct UnitSnowCap: View {
    let guideWidth: CGFloat

    var body: some View {
        Canvas { ctx, size in
            let width = size.width - 20
            let ridge = width - guideWidth
            guard ridge > 130 else { return }
            ctx.translateBy(x: 10, y: 12)
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

            var snow = Path()
            snow.move(to: point(-9, 17))
            snow.addCurve(to: point(36, -10), control1: point(-12, -5), control2: point(8, -12))
            snow.addQuadCurve(to: point(ridge * 0.40, -10), control: point(ridge * 0.25, -13))
            snow.addCurve(to: point(ridge * 0.66, -10), control1: point(ridge * 0.54, -14),
                          control2: point(ridge * 0.52, -5))
            snow.addCurve(to: point(ridge - 1, 0), control1: point(ridge * 0.8, -13),
                          control2: point(ridge - 3, -16))
            snow.addQuadCurve(to: point(ridge - 23, 2), control: point(ridge - 8, 11))
            snow.addQuadCurve(to: point(ridge - 78, -4), control: point(ridge - 50, 17))
            snow.addCurve(to: point(24, -4), control1: point(ridge * 0.57, -4),
                          control2: point(ridge * 0.25, -3))
            snow.addCurve(to: point(0, 14), control1: point(22, 4), control2: point(14, 23))
            snow.addCurve(to: point(-9, 17), control1: point(-1, 28), control2: point(-9, 27))
            snow.closeSubpath()

            // A separate cap keeps the guide button's seam visible.
            snow.move(to: point(ridge + 1, -2))
            snow.addCurve(to: point(width + 7, 13), control1: point(ridge + 7, -16),
                          control2: point(width + 10, -12))
            snow.addCurve(to: point(width, 10), control1: point(width + 7, 23), control2: point(width, 22))
            snow.addQuadCurve(to: point(width - 33, -3), control: point(width - 24, 11))
            snow.addQuadCurve(to: point(ridge + 1, -2), control: point(ridge + 9, 2))
            snow.closeSubpath()

            var shadow = ctx
            shadow.clip(to: Path(roundedRect: CGRect(x: 0, y: 0, width: width, height: 72),
                                 cornerRadius: 14, style: .continuous))
            // Only the overhanging sections cast a shadow on the face.
            var dips = Path()
            // Ease out before the heading instead of ending in a straight cut.
            dips.move(to: point(-10, 0))
            dips.addLine(to: point(24, 0))
            dips.addCurve(to: point(0, 25), control1: point(22, 12), control2: point(14, 26))
            dips.addLine(to: point(-10, 25))
            dips.closeSubpath()
            dips.addRect(CGRect(x: ridge - 78, y: 0, width: 150, height: 35))
            shadow.clip(to: dips)
            shadow.fill(snow.offsetBy(dx: 0, dy: 13), with: .color(Color(hex: 0x4FB702)))
            // A continuous blue rim meets the unit edge without light seams.
            let rim = Color(hex: 0xACE2F9)
            ctx.fill(Path(CGRect(x: 19, y: -5, width: ridge - 96, height: 5)), with: .color(rim))
            ctx.fill(snow.offsetBy(dx: 0, dy: 4), with: .color(rim))
            ctx.fill(snow, with: .color(Color(hex: 0xCFF0FF)))
        }
    }
}

/// Cutouts expose the actual unit colour, including locked and high-contrast states.
private struct UnitGuideIcon: View {
    let ink: Color

    var body: some View {
        Canvas { ctx, size in
            ctx.scaleBy(x: size.width / 22, y: size.height / 22)
            let page = Path(roundedRect: CGRect(x: 2.5, y: 0, width: 19.5, height: 22), cornerRadius: 3)
            ctx.fill(page, with: .color(ink))
            let rings: [CGFloat] = [4.5, 11, 17.5]
            ctx.blendMode = .destinationOut
            for y in rings {
                ctx.fill(Path(ellipseIn: CGRect(x: -0.5, y: y - 3, width: 6, height: 6)), with: .color(.white))
            }
            for i in 0..<3 {
                let line = CGRect(x: 8, y: 3.5 + CGFloat(i) * 5, width: i == 2 ? 8 : 10.5, height: 2.25)
                ctx.fill(Path(roundedRect: line, cornerRadius: 1.125), with: .color(.white))
            }
            ctx.blendMode = .normal
            for y in rings {
                let ring = CGRect(x: 0, y: y - 1.25, width: 4, height: 2.5)
                ctx.fill(Path(roundedRect: ring, cornerRadius: 1.25), with: .color(ink))
            }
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
            if locked {
                Ellipse().fill(color)
            } else {
                Ellipse().fill(LinearGradient(colors: [color, color, edge.opacity(0.64)], startPoint: .top, endPoint: .bottom))
                Ellipse().fill(LinearGradient(colors: [.white.opacity(0.32), .clear], startPoint: .top, endPoint: .center))
                Ellipse().strokeBorder(.white.opacity(0.34), lineWidth: 2)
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
}

/// All lesson emblems share the same 100-unit drawing surface.
private struct PathEmblem: View {
    enum Kind { case star, practice, chest, finish, exam, lock }
    let kind: Kind
    var locked = false
    var stars = 0
    var checked = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let night = scheme == .dark
        let strong = contrast == .increased
        Canvas { ctx, size in
            ctx.scaleBy(x: size.width / 100, y: size.height / 100)
            let base = locked ? (strong ? DuoColors.inkMuted : Color(hex: night ? 0xA0BBC7 : 0xAFAFAF)) : .white
            let shadow = locked ? Color(hex: night ? 0x1C333F : 0xA5A5A5) : Color.black.opacity(0.17)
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
            case .lock:
                line(rounded(34, 19, 32, 40, 16), base, 10)
                ctx.fill(rounded(22, 40, 56, 43, 10), with: .color(base))
            case .star:
                if stars == 0 {
                    // Preserve the optical centre on the elliptical surface.
                    ctx.translateBy(x: 0, y: 47.5)
                    ctx.scaleBy(x: 1, y: 0.98)
                    ctx.translateBy(x: 0, y: -47.5)
                    star(50, 55.5, 32, shadow)
                    star(50, 50.5, 32, base)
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

private struct PathNodeButtonStyle: StudyControlStyle {
    func face(configuration: ButtonStyleConfiguration) -> some View {
        configuration.label
            .environment(\.pathNodePressed, configuration.isPressed)
    }
}

/// 包住节点「顶面」的容器：按压时向下沉到底座上。
private struct NodePressSink<Content: View>: View {
    @Environment(\.pathNodePressed) private var pressed
    @ViewBuilder var content: Content

    var body: some View {
        // The face starts at -3 and meets the base at +5. The button's hit
        // circle stays on the outer stack even when a scroll cancels a press.
        content.modifier(ControlFacePress(depth: 8, pressed: pressed))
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
            let session = progressStore.activeSession(for: row.id)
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
                remainingQuestions: session?.queueIds.count,
                solvedQuestions: session?.solvedIds.count,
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
                let examSession = progressStore.activeSession(for: exam.lessonId)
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
                    remainingQuestions: examSession?.queueIds.count,
                    solvedQuestions: examSession?.solvedIds.count,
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
    var remainingQuestions: Int? = nil
    var solvedQuestions: Int? = nil
    var unitLabel: String? = nil
    var displayLabel: String { unitLabel ?? "第 \(unitNumber) 单元" }

    /// The saved session may use a different set of questions from the
    /// book outline. Use the saved counts for both parts of the fraction.
    var savedProgress: String? {
        guard let remainingQuestions else { return nil }
        guard let solvedQuestions else { return "剩 \(remainingQuestions) 题" }
        return "已完成 \(solvedQuestions)/\(solvedQuestions + remainingQuestions)"
    }
}

/// Original miniature landscapes. Only the active landmark has a moving
/// part. The blades rotate around their hub, leaving the tower stationary.
private struct TrailLandmark: View {
    let scene: Int
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var spinning = false

    var body: some View {
        GeometryReader { area in
            let factor = area.size.width / 120
            Canvas { ctx, _ in
                ctx.scaleBy(x: factor, y: factor)
                func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ ink: UInt32) {
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h)), with: .color(Color(hex: ink)))
                }
                func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ ink: UInt32) {
                    ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r), with: .color(Color(hex: ink)))
                }
                func poly(_ points: [(CGFloat, CGFloat)], _ ink: UInt32) {
                    var path = Path()
                    path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
                    path.closeSubpath()
                    ctx.fill(path, with: .color(Color(hex: ink)))
                }
                func tree(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat) {
                    rect(x-2, y-12, 4, 15, 2, 0xA87249)
                    let blossom = scene == 4, gold = scene == 2
                    oval(x-w/2, y-w-10, w, w+4, blossom ? 0xE76C96 : gold ? 0xE98931 : 0x27AB83)
                    oval(x-w/2, y-w-10, w*0.86, w, blossom ? 0xFF9FBA : gold ? 0xFFBF36 : 0x4DD577)
                    oval(x-w*0.3, y-w-6, w/3, w/4, blossom ? 0xFFD8DF : gold ? 0xFFE986 : 0xACEE79)
                }
                let beach = scene == 1
                oval(6, 70, 109, 30, beach ? 0xAAE9FC : 0xAAE6BF)
                oval(6, 65, 109, 30, beach ? 0x37ACDF : 0x30AF7A)
                oval(6, 61, 109, 29, beach ? 0x68DBFF : 0x8FE359)
                oval(12, 61, 94, 20, beach ? 0xFFE592 : 0xB1EF67)
                if beach {
                    poly([(41,75),(50,22),(68,22),(77,75)],0xF8F9F3)
                    poly([(46,46),(48,33),(70,33),(72,46)],0xFF6254)
                    poly([(42,68),(44,56),(74,56),(76,68)],0xFF6254)
                    rect(45,18,28,12,3,0x33517D)
                    rect(50,19,17,8,2,0xFFDF5F)
                    poly([(40,18),(59,4),(78,18)],0xFF6254)
                    rect(53,62,12,13,4,0x375481)
                    rect(78,84,15,3,2,0xFFFFFF)
                    rect(21,80,14,3,2,0xFFFFFF)
                    tree(91,72,17)
                } else if scene == 3 {
                    poly([(14,69),(44,19),(72,69)],0x80BAE6)
                    poly([(32,39),(44,19),(56,39),(46,35),(40,41)],0xE3F7FE)
                    poly([(34,72),(71,7),(107,72)],0x558FD8)
                    poly([(71,7),(107,72),(79,72)],0x4470BC)
                    poly([(56,33),(71,7),(86,34),(77,29),(72,36),(65,30)],0xF3FAFF)
                    tree(89,77,24)
                    tree(38,74,16)
                } else {
                    tree(26,70,scene == 4 ? 36 : 22)
                    tree(94,70,scene == 4 ? 44 : 29)
                    if scene == 4 {
                        rect(44, 64, 31, 6, 2, 0xBD734C)
                        rect(47, 56, 25, 6, 2, 0xDF9361)
                        for x: CGFloat in [48,68] { rect(x,68,4,9,1,0x8F5435) }
                        oval(36,78,7,4,0xFF97B1)
                    } else {
                        poly([(38,74),(44,37),(72,37),(80,74)],0xFFF4CB)
                        poly([(72,37),(80,74),(90,69),(80,39)],0xFFCC75)
                        poly([(32,41),(56,17),(72,20),(89,41)],0xE65445)
                        poly([(32,41),(56,17),(78,41)],0xFF795A)
                        rect(52,57,13,17,5,0x9A583D)
                        if scene == 2 {
                            rect(49,39,15,12,3,0x40B8EC)
                            rect(55,39,3,12,1,0xFFFFFF)
                        }
                    }
                    tree(89,80,14)
                    for x: CGFloat in [21,31,81] {
                        oval(x, 73+x.truncatingRemainder(dividingBy: 9), 7, 6, 0xFFFFFF)
                        oval(x+2, 74+x.truncatingRemainder(dividingBy: 9), 3, 3, 0xFFB735)
                    }
                }
            }
            if scene == 0 {
                ZStack {
                    ForEach(0..<4, id: \.self) { i in
                        ZStack {
                            Capsule().fill(Color(hex: 0x996440)).frame(width: 3 * factor, height: 32 * factor)
                                .offset(y: -15 * factor)
                            RoundedRectangle(cornerRadius: 2 * factor).fill(Color(hex: 0xFFFDF4))
                                .overlay { RoundedRectangle(cornerRadius: 2 * factor).strokeBorder(Color(hex: 0xEAB468), lineWidth: 1.6 * factor) }
                                .frame(width: 10 * factor, height: 20 * factor)
                                .offset(x: 4 * factor, y: -21 * factor)
                        }.rotationEffect(.degrees(Double(i) * 90))
                    }
                    Circle().fill(Color(hex: 0xFFB922)).frame(width: 11 * factor, height: 11 * factor)
                        .overlay { Circle().strokeBorder(Color(hex: 0xB86B31), lineWidth: 2 * factor) }
                }
                .rotationEffect(.degrees(32 + (spinning && active && !reduced ? 360 : 0)))
                .position(x: 56 * factor, y: 36 * factor)
                .task(id: active && !reduced) {
                    guard active && !reduced else { spinning = false; return }
                    withAnimation(.linear(duration: 11).repeatForever(autoreverses: false)) { spinning = true }
                }
            }
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}

private struct PreviewButtonStyle: StudyControlStyle {
    func face(configuration: ButtonStyleConfiguration) -> some View {
        configuration.label.modifier(ControlPress(
            outline: RoundedRectangle(cornerRadius: Radius.card, style: .circular),
            rim: .white.opacity(0.4), depth: 8, pressed: configuration.isPressed
        ))
    }
}

private struct PreviewExpansion: ViewModifier {
    let pivot: UnitPoint
    let reduced: Bool
    @State private var expanded = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(expanded || reduced ? 1 : 0.30, anchor: pivot)
            .onAppear {
                withAnimation(reduced ? nil : .timingCurve(0.14, 0.68, 0.30, 1, duration: 0.20)) {
                    expanded = true
                }
            }
    }
}

/// Keep the card opaque while its contents resolve after the initial expansion.
private struct PreviewContentReveal: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .opacity(reduceMotion || visible ? 1 : 0)
            .onAppear {
                if !reduceMotion {
                    withAnimation(.easeOut(duration: 0.065)) { visible = true }
                } else {
                    visible = true
                }
            }
    }
}

/// One reflection behind the label, beginning as the card approaches full width.
private struct CourseButtonHighlight: View {
    @State private var finished = false

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            // Half of the projected group width plus its travel across the
            // button height. Both ends clear the clip, even for wrapped text.
            let inset = 58 + height * 0.32
            HStack(spacing: 14) {
                Rectangle().frame(width: 62)
                Rectangle().frame(width: 21)
            }
            .frame(height: height * 1.2 + 64)
            .foregroundStyle(.white)
            .rotationEffect(.degrees(32))
            .position(x: finished ? width + inset : -inset, y: height / 2)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.timingCurve(0.33, 0.38, 0.67, 0.80, duration: 0.783).delay(0.08)) {
                finished = true
            }
        }
    }
}
