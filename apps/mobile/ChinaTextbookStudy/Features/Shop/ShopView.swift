import SwiftUI

/// The gem shop — functional power-ups plus the cosmetic collection.
struct ShopView: View {
    @ObservedObject var progressStore: ProgressStore
    @State private var notice: ShopNotice?

    private struct ShopNotice: Identifiable {
        let id = UUID()
        let message: String
        let success: Bool
    }

    private enum Category: String, CaseIterable {
        case supplies = "补给", skins = "装扮", themes = "主题", backdrops = "背景"

        var title: String {
            switch self {
            case .supplies: "红心与连胜"
            case .skins: "聪聪装扮"
            case .themes: "界面主题"
            case .backdrops: "课程背景"
            }
        }
    }

    /// 未拥有的装扮点开先看大图确认（ios-economy-15）——不再一击误买。
    @State private var previewItem: CosmeticItem?
    @State private var category = Category.skins
    @State private var pendingShelf: Category?
    @State private var shelfHeight: CGFloat = 0
    @Namespace private var categorySelector

    private struct Shelves: PreferenceKey {
        static var defaultValue: [Category: CGRect] = [:]
        static func reduce(value: inout [Category: CGRect], nextValue: () -> [Category: CGRect]) {
            value.merge(nextValue(), uniquingKeysWith: { _, new in new })
        }
    }

    private func shelf(_ section: Category) -> some View {
        GeometryReader { area in
            Color.clear.preference(key: Shelves.self, value: [section: area.frame(in: .named("shelves"))])
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var widthClass

    private let refillCost = Economy.heartRefillCost
    private let freezeCost = Economy.freezeCost

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    if category == .supplies {
                        powerUps
                        if progressStore.hearts >= ProgressStore.maxHearts && progressStore.streakFreezes >= Economy.maxFreezes {
                            Button("去试穿装扮") {
                                HapticEngine.shared.tap()
                                category = .skins
                            }
                            .buttonStyle(ChunkyButtonStyle(.secondary))
                            .accessibilityIdentifier("shop-try-outfits")
                        }
                    } else {
                        cosmeticSection(.skins, items: Cosmetics.mascotSkins)
                        cosmeticSection(.themes, items: Cosmetics.uiThemes.map(\.item))
                        cosmeticSection(.backdrops, items: Cosmetics.lessonBackdrops.map(\.item))
                    }
                }
                .id("shop-top")
                .frame(maxWidth: 860)
                .padding(LearningLayout.pagePadding)
                .frame(maxWidth: .infinity)
            }
            .background {
                GeometryReader { area in
                    Color.clear.onChange(of: area.size.height, initial: true) { _, height in shelfHeight = height }
                }
            }
            .coordinateSpace(name: "shelves")
            .onPreferenceChange(Shelves.self) { frames in
                // Switching from supplies rebuilds the collection. Its scroll
                // targets become available with the first set of shelf frames.
                guard category != .supplies, let top = frames[.skins]?.minY else { return }
                if let pendingShelf, frames[pendingShelf] != nil {
                    self.pendingShelf = nil
                    proxy.scrollTo(pendingShelf, anchor: .top)
                    return
                }
                // At the end of the list the last shelf may be shorter than
                // the viewport. Keep the highlighted button aligned with it.
                let end = frames[.backdrops]?.maxY ?? .infinity
                let visible = Category.allCases.last { (frames[$0]?.minY ?? .infinity) <= 98 }
                if end <= shelfHeight - LearningLayout.pagePadding + 2 && top < 0 {
                    category = .backdrops
                } else {
                    category = visible ?? .skins
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack(spacing: Space.s) {
                    ForEach(Category.allCases, id: \.self) { section in
                        Button {
                            HapticEngine.shared.tap()
                            SFXEngine.shared.play(.tap)
                            let wasSupplies = category == .supplies
                            category = section
                            if section == .supplies {
                                pendingShelf = nil
                                proxy.scrollTo("shop-top", anchor: .top)
                            } else if wasSupplies {
                                pendingShelf = section
                            } else {
                                withAnimation(reduceMotion ? nil : Motion.reveal) {
                                    proxy.scrollTo(section, anchor: .top)
                                }
                            }
                        } label: {
                            Text(section.rawValue)
                                .duoFont(.body, weight: .bold)
                                .foregroundStyle(category == section ? DuoColors.linkInk : DuoColors.inkMuted)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .padding(.vertical, 3)
                                .overlay(alignment: .bottom) {
                                    if category == section {
                                        Capsule().fill(DuoColors.secondary)
                                            .frame(height: 4)
                                            .matchedGeometryEffect(id: "shop-selection", in: categorySelector)
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(StudyPressStyle())
                        .accessibilityAddTraits(category == section ? .isSelected : [])
                        .accessibilityLabel("跳到\(section.title)")
                    }
                }
                .animation(reduceMotion ? nil : Motion.reveal, value: category)
                .frame(maxWidth: 860)
                .padding(.horizontal, LearningLayout.pagePadding)
                .frame(maxWidth: .infinity)
                .background(alignment: .bottom) { Rectangle().fill(DuoColors.border).frame(height: 2) }
                .background(DuoColors.bg)
            }
        }
        .background(DuoColors.canvas.ignoresSafeArea())
        .onAppear { progressStore.tickHeartRecharge() }
        .overlay(alignment: .bottom) {
            if let notice {
                Label(notice.message, systemImage: notice.success ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .duoFont(.body, weight: .bold)
                    .foregroundStyle(notice.success ? DuoColors.successInk : DuoColors.errorInk)
                    .padding(Space.l)
                    .background(notice.success ? DuoColors.correctFill : DuoColors.wrongFill,
                                in: .rect(cornerRadius: Radius.card))
                    .padding(Space.m)
                    .allowsHitTesting(false)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 12)))
            }
        }
        .task(id: notice?.id) {
            guard let notice else { return }
            AccessibilityNotification.Announcement(notice.message).post()
            do {
                try await Task.sleep(for: .seconds(2))
                withAnimation(reduceMotion ? nil : Motion.reveal) { self.notice = nil }
            } catch { /* A newer notice has replaced this one. */ }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 5) {
                    StudyIcon(.gem, size: 23)
                    Text("\(progressStore.gems)").duoNumeral(.body)
                        .contentTransition(.numericText())
                        .foregroundStyle(DuoColors.linkInk)
                }
                .animation(reduceMotion ? nil : Motion.reveal, value: progressStore.gems)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("剩余 \(progressStore.gems) 颗宝石")
                .accessibilityIdentifier("shop-balance")
            }
        }
        .navigationTitle("商店")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $previewItem) { item in
            CosmeticPreviewSheet(
                initial: item, store: progressStore,
                preview: { cosmeticPreview($0, large: true) },
                onConfirm: { choice in
                    if progressStore.isOwned(choice.id) {
                        previewItem = nil
                        if !progressStore.isEquipped(choice.id) {
                            tapCosmetic(choice, owned: true, equipped: false)
                        }
                    } else { confirmPurchase(choice) }
                }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Power-ups

    private var powerUps: some View {
        let heartsFull = progressStore.hearts >= ProgressStore.maxHearts
        let shieldsFull = progressStore.streakFreezes >= Economy.maxFreezes
        return VStack(alignment: .leading, spacing: Space.m) {
            sectionHeader(Category.supplies.title)
            LazyVGrid(columns: typeSize.isAccessibilitySize
                      ? [GridItem(.flexible())]
                      : [GridItem(.adaptive(minimum: 310), spacing: Space.m)], spacing: Space.m) {
                functionalRow(
                    icon: .heart, title: "补满红心",
                    subtitle: "\(progressStore.hearts) / \(ProgressStore.maxHearts) 颗",
                    cost: refillCost, full: heartsFull
                ) {
                    if progressStore.buyHeartRefill(cost: refillCost) {
                        SFXEngine.shared.play(.purchase)
                        win("红心已补满！")
                    } else { fail("红心已满或宝石不足，未扣费") }
                }

                functionalRow(
                    icon: .shield, title: "连胜护盾",
                    subtitle: "\(progressStore.streakFreezes) / \(Economy.maxFreezes) 个 · 漏学自动使用",
                    cost: freezeCost, full: shieldsFull
                ) {
                    if progressStore.buyStreakFreeze(cost: freezeCost) {
                        SFXEngine.shared.play(.purchase)
                        win("已购买连胜护盾！")
                    } else { fail("护盾已满或宝石不足，未扣费") }
                }
            }
        }
    }

    @State private var confirmingPowerUp: String?

    private func functionalRow(icon: StudyIcon.Kind, title: String, subtitle: String,
                               cost: Int, full: Bool, action: @escaping () -> Void) -> some View {
        let canPurchase = !full && progressStore.gems >= cost
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s))
            : AnyLayout(HStackLayout(spacing: Space.m))
        return Button { confirmingPowerUp = title } label: {
            layout {
                HStack(spacing: Space.m) {
                    StudyIcon(icon, size: 46)
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(title).duoFont(.subhead).foregroundStyle(DuoColors.ink)
                        Text(subtitle).duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if full {
                    Label("已满", systemImage: "checkmark")
                        .duoFont(.caption, weight: .bold).foregroundStyle(DuoColors.successInk)
                } else if canPurchase {
                    price(cost, enabled: true)
                } else {
                    Text("还差 \(cost - progressStore.gems) 宝石")
                        .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                }
            }
            .padding(Space.m)
            .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
            .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(
                canPurchase ? DuoColors.selectedBorder : DuoColors.border, lineWidth: 2) }
        }
        .buttonStyle(ChunkyChipStyle(ledgeColor: canPurchase ? DuoColors.selectedBorder : .clear, isCapsule: false))
        .fixedSize(horizontal: false, vertical: true)
        .disabled(!canPurchase)
        .accessibilityLabel("\(title)，\(subtitle)，\(full ? "已满" : "需要 \(cost) 宝石")")
        .confirmationDialog("用 \(cost) 宝石购买「\(title)」？", isPresented: Binding(
            get: { confirmingPowerUp == title },
            set: { if !$0, confirmingPowerUp == title { confirmingPowerUp = nil } }
        ), titleVisibility: .visible) {
            Button("确认购买") { StudyActionFeedback.perform(action) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("购买后还剩 \(max(0, progressStore.gems - cost)) 宝石。")
        }
    }

    private func price(_ cost: Int, enabled: Bool) -> some View {
        HStack(spacing: 4) {
            StudyIcon(.gem, size: 17)
            Text("\(cost)").duoNumeral(.body)
        }
        .foregroundStyle(enabled ? DuoColors.linkInk : DuoColors.inkMuted)
    }

    // MARK: - Cosmetics

    private func cosmeticSection(_ section: Category, items: [CosmeticItem]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionHeader(section.title)
                Spacer()
                Text("已拥有 \(items.filter { progressStore.isOwned($0.id) }.count)/\(items.count)")
                    .duoNumeral(.caption).foregroundStyle(DuoColors.inkMuted).fixedSize()
            }
            LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 102), spacing: 12)], spacing: 12) {
                    ForEach(items) { item in
                        cosmeticTile(item)
                    }
            }
        }
        .background { shelf(section) }
        .id(section)
    }

    private func cosmeticTile(_ item: CosmeticItem) -> some View {
        let owned = progressStore.isOwned(item.id)
        let equipped = progressStore.isEquipped(item.id)
        let affordable = progressStore.gems >= item.cost
        return Button {
            tapCosmetic(item, owned: owned, equipped: equipped)
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: Radius.control)
                        .fill(LinearGradient(colors: [item.rarity.color.opacity(0.06), item.rarity.color.opacity(0.26)],
                                             startPoint: .top, endPoint: .bottom))
                    if item.type == .mascotSkin {
                        Ellipse().fill(item.rarity.color.opacity(0.24))
                            .frame(width: outfitSize * 0.72, height: 8).offset(y: outfitSize * 0.44)
                    }
                    cosmeticPreview(item)
                }
                .frame(maxWidth: .infinity)
                .frame(height: item.type == .mascotSkin ? outfitSize + 12 : 92)
                .padding(.horizontal, 6)
                Text(item.name).duoFont(.body, weight: .bold).foregroundStyle(DuoColors.ink)
                    .multilineTextAlignment(.center)

                Group {
                    if equipped {
                        Text("使用中").duoFont(.body, weight: .bold).foregroundStyle(DuoColors.successInk)
                    } else if owned {
                        Text("使用").duoFont(.body, weight: .bold).foregroundStyle(DuoColors.linkInk)
                    } else {
                        price(item.cost, enabled: affordable)
                    }
                }
                .frame(minHeight: 30)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card)
                    .strokeBorder(equipped ? DuoColors.primary : DuoColors.border, lineWidth: equipped ? 2.5 : 2)
            }
        }
        .buttonStyle(ChunkyChipStyle(ledgeColor: equipped ? DuoColors.primaryDark : DuoColors.border,
                                     isCapsule: false))
        .fixedSize(horizontal: false, vertical: true)
        .animation(reduceMotion ? nil : Motion.reveal, value: equipped)
        .accessibilityAddTraits(equipped ? .isSelected : [])
        .accessibilityIdentifier("cosmetic-\(item.id)")
        .accessibilityLabel("\(item.name)，\(equipped ? "使用中" : owned ? "已拥有，点击使用" : "\(item.cost) 宝石，点击预览")")
    }

    /// 已拥有 → 一击装备；未拥有 → 先弹预览确认 sheet（ios-economy-15）。
    private func tapCosmetic(_ item: CosmeticItem, owned: Bool, equipped: Bool) {
        if equipped {
            HapticEngine.shared.tap()
            SFXEngine.shared.play(.tap)
            previewItem = item
            return
        }
        if owned {
            HapticEngine.shared.tap(); SFXEngine.shared.play(.tap)
            progressStore.equipCosmetic(item)
            win("正在使用「\(item.name)」")
        } else {
            HapticEngine.shared.tap()
            previewItem = item
        }
    }

    /// 预览中确认购买并使用。
    private func confirmPurchase(_ item: CosmeticItem) {
        previewItem = nil
        guard progressStore.gems >= item.cost else {
            fail("宝石不够，继续学习赚取更多吧")
            return
        }
        if progressStore.buyCosmetic(item) {
            progressStore.equipCosmetic(item)
            HapticEngine.shared.success(); SFXEngine.shared.play(.purchase)
            win("已解锁「\(item.name)」！")
        } else { fail() }
    }

    // MARK: - Helpers

    private func sectionHeader(_ text: String) -> some View {
        LearningSectionTitle(title: text)
    }

    private func win(_ msg: String) {
        withAnimation(reduceMotion ? nil : Motion.reveal) {
            notice = ShopNotice(message: msg, success: true)
        }
    }

    private func fail(_ msg: String = "宝石不够") {
        HapticEngine.shared.wrong()
        withAnimation(reduceMotion ? nil : Motion.reveal) {
            notice = ShopNotice(message: msg, success: false)
        }
    }

    private var outfitSize: CGFloat {
        widthClass == .regular || typeSize.isAccessibilitySize ? 100 : 84
    }

    /// Live preview of what the item actually does — the mascot wearing the
    /// skin, the theme's own colors, the backdrop's own gradient.
    /// `large` = the confirm sheet's hero rendition of the same preview.
    @ViewBuilder
    private func cosmeticPreview(_ item: CosmeticItem, large: Bool = false) -> some View {
        switch item.type {
        case .mascotSkin:
            if large {
                OutfitPreview(item: item)
            } else {
                MascotView(size: outfitSize, skin: item.id)
            }

        case .uiTheme:
            if let data = Cosmetics.uiThemes.first(where: { $0.item.id == item.id })?.data {
                if large {
                    LessonStyleSample(primary: data.primary, accent: data.accent, dark: data.isDark)
                        .background(data.bg, in: .rect(cornerRadius: Radius.card))
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10).fill(data.bg)
                        VStack(spacing: 5) {
                            Capsule().fill(data.primary).frame(width: 46, height: 13)
                            HStack(spacing: 5) {
                                Circle().fill(data.accent).frame(width: 13, height: 13)
                                Capsule().fill(data.primary.opacity(0.35)).frame(width: 28, height: 8)
                            }
                        }
                    }
                    .frame(width: 74, height: 60)
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.black.opacity(0.10), lineWidth: 1) }
                }
            }

        case .lessonBackdrop:
            if let data = Cosmetics.lessonBackdrops.first(where: { $0.item.id == item.id })?.data {
                ZStack {
                    if data.stops.isEmpty {
                        RoundedRectangle(cornerRadius: large ? Radius.card : 10).fill(data.bg)
                    } else {
                        RoundedRectangle(cornerRadius: large ? Radius.card : 10)
                            .fill(LinearGradient(colors: data.stops, startPoint: .top, endPoint: .bottom))
                    }
                    if large {
                        LessonStyleSample(primary: DuoColors.primary, accent: DuoColors.secondary, dark: data.needsOverlay)
                    } else {
                        Image(systemName: "text.alignleft")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(data.needsOverlay ? .white.opacity(0.85) : DuoColors.eel.opacity(0.45))
                    }
                }
                .frame(width: large ? nil : 74, height: large ? nil : 60)
                .overlay { RoundedRectangle(cornerRadius: large ? Radius.card : 10).strokeBorder(.black.opacity(0.10), lineWidth: 1) }
            }
        }
    }

}

/// A local sample lets children judge the colours against text and a marked
/// answer without equipping the item or changing any progress.
private struct LessonStyleSample: View {
    let primary: Color
    let accent: Color
    let dark: Bool

    var body: some View {
        VStack(spacing: 14) {
            StyledProgressBar(progress: 0.62, height: 12, fillColor: primary, trackColor: .gray.opacity(0.23))
            HStack(spacing: 12) {
                MascotView(mood: .think, size: 58)
                Text("2 + 3 = ?").duoNumeral(.heading)
                    .foregroundStyle(dark ? .white : DuoColors.eel)
            }
            HStack(spacing: 10) {
                ForEach(4...6, id: \.self) { n in
                    Text("\(n)").duoNumeral(.subhead)
                        .foregroundStyle(DuoColors.navy)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(.white, in: .rect(cornerRadius: 10))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10)
                                .fill(n == 5 ? accent.opacity(0.18) : .clear)
                                .strokeBorder(n == 5 ? accent : Color.gray.opacity(0.3), lineWidth: 2)
                        }
                }
            }
            Text("检查答案").duoFont(.button).foregroundStyle(Color.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(DuoColors.underWhite(primary, minimum: 3.25), in: .rect(cornerRadius: 12))
        }
        .padding(Space.l)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("课程示例预览")
        .allowsHitTesting(false)
    }
}

// MARK: - 装扮预览确认 sheet（ios-economy-15）

/// 大图预览 + 价格 + 明确的「购买并使用」——孩子不会再因为点了一下小格子
/// 就意外花掉宝石。
private struct CosmeticPreviewSheet<Preview: View>: View {
    let initial: CosmeticItem
    @ObservedObject var store: ProgressStore
    @ViewBuilder let preview: (CosmeticItem) -> Preview
    let onConfirm: (CosmeticItem) -> Void
    @State private var trying: CosmeticItem?
    private var item: CosmeticItem { trying ?? initial }
    private var gems: Int { store.gems }
    private var owned: Bool { store.isOwned(item.id) }
    private var equipped: Bool { store.isEquipped(item.id) }
    private var options: [CosmeticItem] { Cosmetics.items(of: initial.type) }
    private var position: Int { options.firstIndex { $0.id == item.id } ?? 0 }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func choose(_ offset: Int) {
        let items = options
        guard !items.isEmpty else { return }
        HapticEngine.shared.tap()
        SFXEngine.shared.play(.tap)
        trying = items[(position + offset + items.count) % items.count]
    }

    private func browse(_ offset: Int) -> some View {
        Button {
            choose(offset)
        } label: {
            Image(systemName: offset < 0 ? "chevron.left" : "chevron.right")
                .font(.system(size: 17, weight: .heavy)).foregroundStyle(DuoColors.linkInk)
                .frame(width: 46, height: 46)
                .background(DuoColors.selectedFill, in: Circle())
        }
        .buttonStyle(ChunkyChipStyle(ledgeColor: DuoColors.selectedBorder))
        .accessibilityLabel(offset < 0 ? "上一个预览" : "下一个预览")
        .accessibilityIdentifier(offset < 0 ? "outfit-prev" : "outfit-next")
    }

    @Environment(\.dismiss) private var dismiss

    private var affordable: Bool { gems >= item.cost }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack(spacing: 10) {
                    browse(-1)
                    VStack(spacing: 4) {
                        Text(item.name).duoFont(.heading).foregroundStyle(DuoColors.ink)
                            .accessibilityIdentifier("outfit-name")
                        Text("\(item.rarity.label) · \(position + 1) / \(options.count)")
                            .duoNumeral(.caption).foregroundStyle(DuoColors.inkMuted)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    browse(1)
                }
                .frame(maxWidth: 380)
                .padding(.top, 12)
                preview(item)
                    .frame(maxWidth: item.type == .mascotSkin ? 380 : 300)
                    .contentShape(Rectangle())
                    .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { gesture in
                        let delta = gesture.translation
                        guard abs(delta.width) > 50, abs(delta.width) > 1.8 * abs(delta.height) else { return }
                        choose(delta.width < 0 ? 1 : -1)
                    })
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: item.id)

                VStack(spacing: 6) {
                    Text(item.description).duoFont(.body).foregroundStyle(DuoColors.ink)
                        .multilineTextAlignment(.center)
                    if !owned && !affordable {
                        Text("完成每日任务可以获得宝石")
                            .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                    }
                }

            }.learningContent()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LearningActionDock {
                VStack(spacing: 10) {
                    if !owned {
                        HStack(spacing: 6) {
                            StudyIcon(.gem, size: 20)
                            Text(affordable
                                 ? "现有 \(gems) 宝石 · 买后剩 \(gems - item.cost)"
                                 : "现有 \(gems) 宝石 · 还差 \(item.cost - gems)")
                                .duoFont(.caption, weight: .bold)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .foregroundStyle(affordable ? DuoColors.linkInk : DuoColors.ink)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("cosmetic-balance")
                    }
                    Button {
                        onConfirm(item)
                    } label: {
                        if owned {
                            Text(equipped ? "使用中" : "立即使用")
                        } else {
                            HStack(spacing: 6) {
                                StudyIcon(.gem, size: 24)
                                Text("购买并使用  \(item.cost)")
                            }
                        }
                    }
                    .buttonStyle(ChunkyButtonStyle(!equipped && (owned || affordable) ? .primary : .disabled))
                    .disabled(equipped || (!owned && !affordable))
                    .accessibilityIdentifier(owned ? "cosmetic-confirm-owned" : "cosmetic-confirm-buy")

                    Button("关闭") { dismiss() }
                        .buttonStyle(ChunkyButtonStyle(equipped ? .primary : .ghost))
                        .accessibilityIdentifier("cosmetic-cancel-buy")
                }
            }
        }
        .background(DuoColors.bg.ignoresSafeArea())
    }
}

/// The pose picker only changes the local fitting-room preview. The equipped
/// outfit remains untouched until the store confirms the purchase.
private struct OutfitPreview: View {
    let item: CosmeticItem
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: MascotPose = .wave
    @State private var replay = 0

    private var performance: (mood: MascotMood, reaction: MascotReaction?) {
        switch selection {
        case .wave: (.wave, nil)
        case .think: (.think, nil)
        case .cheer: (.cheer, .correct)
        case .oops: (.embarrassed, .wrong)
        }
    }
    @Environment(\.dynamicTypeSize) private var typeSize

    @Environment(\.horizontalSizeClass) private var previewWidth
    private var tint: Color {
        item.rarity == .common ? DuoColors.macaw : item.rarity.color
    }

    var body: some View {
        let scale: CGFloat = previewWidth == .compact ? 0.95 : 1
        VStack(spacing: Space.m) {
            ZStack {
                Circle()
                    .fill(.white.opacity(0.28))
                    .frame(width: 200 * scale)
                Ellipse()
                    .fill(tint.opacity(0.22))
                    .frame(width: 132 * scale, height: 16).offset(y: 98 * scale)
                StudyIcon(.star, size: 33)
                    .rotationEffect(.degrees(-18)).offset(x: -104, y: -58)
                StudyIcon(.star, size: 23)
                    .rotationEffect(.degrees(20)).offset(x: 102, y: 45)
                MascotView(mood: performance.mood, size: 205 * scale, reactTo: performance.reaction,
                           reactKey: replay, skin: item.id)
                    .id(item.id)
                    .transition(reduceMotion ? .identity : .asymmetric(
                        insertion: .scale(scale: 0.86, anchor: .bottom).combined(with: .opacity),
                        removal: .opacity))
            }
            .frame(maxWidth: .infinity, minHeight: 252 * scale)
            .background(LinearGradient(colors: [tint.opacity(0.08), tint.opacity(0.30)],
                                       startPoint: .top, endPoint: .bottom),
                        in: .rect(cornerRadius: Radius.large))
            .accessibilityHidden(true)

            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: Space.s))
                : AnyLayout(HStackLayout(spacing: Space.s))
            layout {
                ForEach(MascotPose.allCases, id: \.self) { pose in
                    poseButton(pose)
                }
            }
        }
        .frame(maxWidth: 380)
    }

    private func poseButton(_ pose: MascotPose) -> some View {
        let selected = pose == selection
        let title = switch pose {
        case .wave: "挥手"
        case .think: "思考"
        case .cheer: "答对"
        case .oops: "答错"
        }
        return Button {
            HapticEngine.shared.tap()
            selection = pose
            replay &+= 1
        } label: {
            VStack(spacing: 3) {
                Image(pose.artwork(skin: item.id))
                    .resizable().scaledToFit()
                    .frame(width: 32, height: 36)
                    .scaleEffect(selected && !reduceMotion ? 1.12 : 1)
                    .animation(reduceMotion ? nil : Motion.reveal, value: selected)
                    .accessibilityHidden(true)
                Text(title).duoFont(.caption, weight: .bold)
                    .foregroundStyle(selected ? DuoColors.linkInk : DuoColors.ink)
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(selected ? DuoColors.selectedFill : DuoColors.surface,
                        in: .rect(cornerRadius: Radius.card))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card)
                    .strokeBorder(selected ? DuoColors.selectedBorder : DuoColors.border, lineWidth: 2)
            }
        }
        .buttonStyle(ChunkyChipStyle(ledgeColor: selected ? DuoColors.selectedBorder : DuoColors.border,
                                     isCapsule: false))
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityLabel("预览\(title)姿势")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("outfit-\(pose.rawValue)")
    }
}
