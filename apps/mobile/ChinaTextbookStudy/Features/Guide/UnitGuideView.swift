import SwiftUI

/// 单元指南（Wave E2 / ios-path-5 收尾）：聚合该单元各课的 knowledge
/// 做左右滑卡片 —— 公式卡 + 常见坑 + 小妙招 + TTS 朗读。
/// 路径单元 banner 的指南图标按钮打开这里。
struct UnitGuideView: View {
    let bookId: String
    let unitNumber: Int

    private struct GuideCard: Identifiable {
        let id: String              // lessonId
        let lessonTitle: String
        let knowledge: KnowledgeSummary
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var cards: [GuideCard] = []
    @State private var unitTitle = ""
    @State private var unitLabel: String?
    @State private var loaded = false
    @State private var pageIdx = 0

    var body: some View {
        Group {
            if !loaded {
                ProgressView().tint(DuoColors.primary)
            } else if cards.isEmpty {
                emptyState
            } else {
                content
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DuoColors.bg.ignoresSafeArea())
        .navigationTitle("\(unitLabel ?? "第 \(unitNumber) 单元")指南")
        .navigationBarTitleDisplayMode(.inline)
        .task { load() }
        .toolbar {
            if cards.indices.contains(pageIdx) {
                ToolbarItem(placement: .topBarTrailing) {
                    let card = cards[pageIdx]
                    SectionNarrationMenu(title: "朗读", id: "guide-audio", clips: card.knowledge.guideClips)
                        .id(card.id)
                }
            }
        }
    }

    // MARK: - Content

    private var content: some View {
        TabView(selection: $pageIdx) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { i, card in
                cardView(card, index: i)
                    .tag(i)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .onChange(of: pageIdx) { _, _ in
            HapticEngine.shared.tap()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LearningActionDock {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: Space.s))
                    : AnyLayout(HStackLayout(spacing: Space.m))
                layout {
                    if pageIdx > 0 {
                        Button("上一课") {
                            withAnimation(reduceMotion ? nil : Motion.reveal) { pageIdx = max(0, pageIdx - 1) }
                        }
                        .buttonStyle(ChunkyButtonStyle(.ghost))
                        .accessibilityIdentifier("guide-previous")
                    }
                    Button(pageIdx + 1 == cards.count ? "完成" : "下一课") {
                        if pageIdx + 1 == cards.count { dismiss() }
                        else { withAnimation(reduceMotion ? nil : Motion.reveal) { pageIdx += 1 } }
                    }
                    .buttonStyle(ChunkyButtonStyle(.primary)).accessibilityIdentifier("guide-next")
                }
            }
        }
    }

    @ViewBuilder
    private func cardView(_ card: GuideCard, index: Int) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(spacing: 8) {
                    if !typeSize.isAccessibilitySize {
                        MascotView(mood: .think, size: 112)
                            .accessibilityHidden(true)
                    }
                    let number = cards.count > 1 ? "\(index + 1) / \(cards.count)" : ""
                    let context = [unitTitle, number].filter { !$0.isEmpty }.joined(separator: " · ")
                    if !context.isEmpty {
                        Text(context)
                            .duoFont(.caption, weight: .bold)
                            .foregroundStyle(DuoColors.inkMuted)
                    }
                    Text(card.knowledge.point.isEmpty ? card.lessonTitle : card.knowledge.point)
                        .duoFont(.heading, weight: .heavy)
                        .foregroundStyle(DuoColors.ink)
                        .accessibilityAddTraits(.isHeader)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
                Rectangle().fill(DuoColors.border).frame(height: 2)

                if !card.knowledge.coreConcept.isEmpty {
                    section(title: GuideLabel.concept) {
                        Text(MathText.render(card.knowledge.coreConcept))
                            .duoFont(.body)
                            .foregroundStyle(DuoColors.ink)
                            .lineSpacing(5)
                    }
                }

                if !card.knowledge.keyFormula.isEmpty {
                    section(title: GuideLabel.rule) {
                        Text(MathText.render(card.knowledge.keyFormula))
                            .duoFont(.heading, weight: .heavy)
                            .foregroundStyle(DuoColors.ink)
                            .lineSpacing(6)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DuoColors.selectedFill, in: .rect(cornerRadius: Radius.card))
                }

                if !card.knowledge.commonMistakes.isEmpty {
                    section(title: GuideLabel.mistakes) {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(card.knowledge.commonMistakes.enumerated()), id: \.offset) { i, mistake in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    if card.knowledge.commonMistakes.count > 1 {
                                        Text("\(i + 1).").duoNumeral(.body).foregroundStyle(DuoColors.errorInk)
                                            .accessibilityHidden(true)
                                    }
                                    Text(MathText.render(mistake))
                                        .duoFont(.body)
                                        .foregroundStyle(DuoColors.ink)
                                        .lineSpacing(4)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                    }
                }

                if !card.knowledge.tips.isEmpty {
                    section(title: GuideLabel.tip) {
                        Text(MathText.render(card.knowledge.tips))
                            .duoFont(.body)
                            .foregroundStyle(DuoColors.ink)
                            .lineSpacing(5)
                    }
                }
            }
            .padding(.horizontal, 2)
            .frame(maxWidth: LearningLayout.contentWidth - 40)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("guide-card-\(card.id)")
    }

    @ViewBuilder
    private func section<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .duoFont(.body, weight: .heavy)
                .foregroundStyle(DuoColors.linkInk)
                .accessibilityAddTraits(.isHeader)
            content()
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            MascotView(mood: .think, size: 100)
            Text("这个单元还没有指南")
                .duoFont(.subhead)
                .foregroundStyle(DuoColors.ink)
            Text("可以先回到路线，开始练习。")
                .duoFont(.body)
                .foregroundStyle(DuoColors.inkMuted)
        }
        .padding(24)
    }

    // MARK: - Data

    private func load() {
        defer { loaded = true }
        guard let outline = try? DataLoader.shared.loadOutline(bookId: bookId),
              let unit = outline.units.first(where: { $0.unitNumber == unitNumber })
        else { return }
        unitTitle = unit.title
        unitLabel = unit.label
        cards = outline
            .pathLessonMetas(bookId: bookId)
            .filter { $0.unitNumber == unitNumber }
            .compactMap { meta in
                guard let lesson = try? DataLoader.shared.loadLesson(bookId: bookId, lessonId: meta.id),
                      let knowledge = lesson.knowledge
                else { return nil }
                return GuideCard(id: meta.id, lessonTitle: meta.title, knowledge: knowledge)
            }
    }
}

/// Keep the menu and the section headings in the same vocabulary.
private enum GuideLabel {
    static let concept = "学什么"
    static let rule = "记一记"
    static let mistakes = "易错点"
    static let tip = "小提示"
}

extension KnowledgeSummary {
    var guideClips: [NarrationClip] {
        guard let audio else { return [] }
        var clips: [NarrationClip] = []
        func add(_ title: String, _ text: String, _ path: String?) {
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let path, !path.isEmpty else { return }
            clips.append(NarrationClip(label: title, path: path))
        }
        add("课题", point, audio.point)
        add(GuideLabel.concept, coreConcept, audio.coreConcept)
        add(GuideLabel.rule, keyFormula, audio.keyFormula)
        if let recorded = audio.commonMistakes {
            for (i, text) in commonMistakes.enumerated() where recorded.indices.contains(i) {
                let label = commonMistakes.count == 1 ? GuideLabel.mistakes : "\(GuideLabel.mistakes) \(i + 1)"
                add(label, text, recorded[i])
            }
        }
        add(GuideLabel.tip, tips, audio.tips)
        return clips
    }
}
