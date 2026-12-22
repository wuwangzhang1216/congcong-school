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

        var icon: StudyIcon.Kind {
            switch self {
            case .supplies: .heart
            case .skins: .profile
            case .themes: .star
            case .backdrops: .book
            }
        }
    }
    /// 未拥有的装扮点开先看大图确认（ios-economy-15）——不再一击误买。
    @State private var previewItem: CosmeticItem?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var widthClass

    private let refillCost = Economy.heartRefillCost
    private let freezeCost = Economy.freezeCost

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    balanceHeader
                    powerUps.id(Category.supplies)
                    cosmeticSection(.skins, items: Cosmetics.mascotSkins)
                    cosmeticSection(.themes, items: Cosmetics.uiThemes.map(\.item))
                    cosmeticSection(.backdrops, items: Cosmetics.lessonBackdrops.map(\.item))
                }
                .frame(maxWidth: 860)
                .padding(LearningLayout.pagePadding)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack(spacing: Space.s) {
                    ForEach(Category.allCases, id: \.self) { section in
                        Button {
                            withAnimation(reduceMotion ? nil : Motion.reveal) {
                                proxy.scrollTo(section, anchor: .top)
                            }
                        } label: {
                            VStack(spacing: Space.xs) {
                                StudyIcon(section.icon, size: 28)
                                Text(section.rawValue).duoFont(.caption).foregroundStyle(DuoColors.ink)
                            }
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("跳到\(section.title)")
                    }
                }
                .frame(maxWidth: 860)
                .padding(.horizontal, LearningLayout.pagePadding)
                .padding(.vertical, Space.xs)
                .frame(maxWidth: .infinity)
                .background(DuoColors.bg)
                .overlay(alignment: .bottom) { Rectangle().fill(DuoColors.border).frame(height: 1) }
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
                    .transition(.opacity)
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
        .navigationTitle("商店")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $previewItem) { item in
            CosmeticPreviewSheet(
                item: item,
                gems: progressStore.gems,
                preview: { cosmeticPreview(item, large: true) },
                onConfirm: { confirmPurchase(item) }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Balance

    private var balanceHeader: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Space.s))
            : AnyLayout(HStackLayout(spacing: Space.m))
        return layout {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("我的宝石").duoFont(.body, weight: .bold)
                HStack(spacing: Space.s) {
                    StudyIcon(.gem, size: 34)
                    Text("\(progressStore.gems)")
                        .duoNumeral(.display)
                        .contentTransition(.numericText())
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                Text("做任务赚宝石，给聪聪换装。")
                    .duoFont(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            ZStack(alignment: .bottomLeading) {
                MascotView(mood: .proud, size: 116)
                    .padding(.leading, Space.s)
                StudyIcon(.chest, size: 54).offset(x: -7, y: 7)
                StudyIcon(.star, size: 25).rotationEffect(.degrees(18)).offset(x: -4, y: -70)
                StudyIcon(.star, size: 17).rotationEffect(.degrees(-18)).offset(x: 98, y: -90)
            }
            .accessibilityHidden(true)
        }
        .frame(maxWidth: 490)
        .frame(maxWidth: .infinity)
        .padding(.top, 35)
        .padding(.bottom, 22)
        .padding(.horizontal, Space.l)
        .background {
            ZStack {
                LinearGradient(colors: [Color(hex: 0x443786), Color(hex: 0x6553C6)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                GeometryReader { area in
                    if area.size.width > 600 {
                        let margin = (area.size.width - 490) / 4
                        ForEach([margin, area.size.width - margin], id: \.self) { x in
                            StudyIcon(.gem, size: 54)
                                .rotationEffect(.degrees(-18))
                                .opacity(0.26).position(x: x, y: 111)
                            StudyIcon(.star, size: 20)
                                .rotationEffect(.degrees(15))
                                .opacity(0.55).position(x: x+13, y: 65)
                        }
                    }
                }
                .allowsHitTesting(false)
                MarketAwning()
            }
            .clipShape(.rect(cornerRadius: Radius.large))
        }
    }

    // MARK: - Power-ups

    private var powerUps: some View {
        let heartsFull = progressStore.hearts >= ProgressStore.maxHearts
        let shieldsFull = progressStore.streakFreezes >= Economy.maxFreezes
        return VStack(alignment: .leading, spacing: Space.m) {
            sectionHeader(Category.supplies.title)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 440 : 310),
                                         spacing: Space.m)], spacing: Space.m) {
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
                    costPill(cost, enabled: true)
                } else {
                    Text("还差 \(cost - progressStore.gems) 宝石")
                        .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                }
            }
            .padding(Space.m)
            .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
            .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(DuoColors.border, lineWidth: 2) }
        }
        .buttonStyle(ChunkyChipStyle(isCapsule: false))
        .fixedSize(horizontal: false, vertical: true)
        .disabled(!canPurchase)
        .accessibilityLabel("\(title)，\(subtitle)，\(full ? "已满" : "需要 \(cost) 宝石")")
        .confirmationDialog("用 \(cost) 宝石购买「\(title)」？", isPresented: Binding(
            get: { confirmingPowerUp == title },
            set: { if !$0, confirmingPowerUp == title { confirmingPowerUp = nil } }
        ), titleVisibility: .visible) {
            Button("确认购买", action: action)
            Button("取消", role: .cancel) {}
        } message: {
            Text("购买后还剩 \(max(0, progressStore.gems - cost)) 宝石。")
        }
    }

    private func costPill(_ cost: Int, enabled: Bool) -> some View {
        HStack(spacing: 4) {
            StudyIcon(.gem, size: 17)
            Text("\(cost)").duoNumeral(.caption)
        }
        .foregroundStyle(enabled ? DuoColors.linkInk : DuoColors.inkMuted)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background((enabled ? DuoColors.linkInk : DuoColors.inkMuted).opacity(0.16), in: .capsule)
    }

    // MARK: - Cosmetics

    private func cosmeticSection(_ section: Category, items: [CosmeticItem]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(section.title)
            LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 102), spacing: 12)], spacing: 12) {
                    ForEach(items) { item in
                        cosmeticTile(item)
                    }
            }
        }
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
                .overlay(alignment: .topTrailing) {
                    if equipped {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 20))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, DuoColors.actionFace)
                            .padding(6)
                    } else if owned {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(item.rarity.color)
                            .padding(6)
                    }
                }

                Text(item.name).duoFont(.caption, weight: .bold).foregroundStyle(DuoColors.ink)
                    .multilineTextAlignment(.center)

                Group {
                    if equipped {
                        Text("使用中").duoFont(.caption).foregroundStyle(DuoColors.successInk)
                    } else if owned {
                        Text("点击使用").duoFont(.caption).foregroundStyle(DuoColors.linkInk)
                    } else {
                        costPill(item.cost, enabled: affordable)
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
        .accessibilityAddTraits(equipped ? .isSelected : [])
        .accessibilityIdentifier("cosmetic-\(item.id)")
        .accessibilityLabel("\(item.name)，\(equipped ? "使用中" : owned ? "已拥有，点击使用" : "\(item.cost) 宝石，点击预览")")
    }

    /// 已拥有 → 一击装备；未拥有 → 先弹预览确认 sheet（ios-economy-15）。
    private func tapCosmetic(_ item: CosmeticItem, owned: Bool, equipped: Bool) {
        if equipped { return }
        if owned {
            HapticEngine.shared.tap(); SFXEngine.shared.play(.tap)
            progressStore.equipCosmetic(item)
            win("正在使用「\(item.name)」")
        } else {
            HapticEngine.shared.tap()
            previewItem = item
        }
    }

    /// 预览 sheet 里点了「确认购买」。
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
        let scale: CGFloat = large ? 2 : 1
        switch item.type {
        case .mascotSkin:
            if large {
                OutfitPreview(item: item)
            } else {
                MascotView(size: outfitSize, skin: item.id)
            }

        case .uiTheme:
            if let data = Cosmetics.uiThemes.first(where: { $0.item.id == item.id })?.data {
                ZStack {
                    RoundedRectangle(cornerRadius: 10 * scale).fill(data.bg)
                    VStack(spacing: 5 * scale) {
                        Capsule().fill(data.primary).frame(width: 46 * scale, height: 13 * scale)
                        HStack(spacing: 5 * scale) {
                            Circle().fill(data.accent).frame(width: 13 * scale, height: 13 * scale)
                            Capsule().fill(data.primary.opacity(0.35)).frame(width: 28 * scale, height: 8 * scale)
                        }
                    }
                }
                .frame(width: 74 * scale, height: 60 * scale)
                .overlay { RoundedRectangle(cornerRadius: 10 * scale).strokeBorder(.black.opacity(0.10), lineWidth: 1) }
            }

        case .lessonBackdrop:
            if let data = Cosmetics.lessonBackdrops.first(where: { $0.item.id == item.id })?.data {
                ZStack {
                    if data.stops.isEmpty {
                        RoundedRectangle(cornerRadius: 10 * scale).fill(data.bg)
                    } else {
                        RoundedRectangle(cornerRadius: 10 * scale)
                            .fill(LinearGradient(colors: data.stops, startPoint: .top, endPoint: .bottom))
                    }
                    Image(systemName: "text.alignleft")
                        .font(.system(size: 17 * scale, weight: .bold))
                        .foregroundStyle(data.needsOverlay ? .white.opacity(0.85) : DuoColors.eel.opacity(0.45))
                }
                .frame(width: 74 * scale, height: 60 * scale)
                .overlay { RoundedRectangle(cornerRadius: 10 * scale).strokeBorder(.black.opacity(0.10), lineWidth: 1) }
            }
        }
    }

}

/// Match the shop tab's striped roof. Each valance has a lit top, a
/// curved hem and a hard shadow. More stripes fit across a larger window.
private struct MarketAwning: View {
    var body: some View {
        Canvas { ctx, size in
            let count = max(5, Int(size.width / 80) * 2 + 1)
            let width = size.width / CGFloat(count)
            for index in 0..<count {
                let x = CGFloat(index) * width
                let pink = index.isMultiple(of: 2)
                let top = Color(hex: pink ? 0xFF92AC : 0xFFFFEB)
                let edge = Color(hex: pink ? 0xFF4E7D : 0xFFDD93)
                let bottom = Color(hex: pink ? 0xC53768 : 0xE8AA65)
                let stripe = Path(roundedRect: CGRect(x: x, y: -20, width: width + 0.5, height: 49),
                                  cornerRadius: 13)
                ctx.fill(stripe.offsetBy(dx: 0, dy: 9), with: .color(.black.opacity(0.15)))
                ctx.fill(stripe.offsetBy(dx: 0, dy: 4), with: .color(bottom))
                ctx.fill(stripe, with: .linearGradient(Gradient(colors: [top, edge]),
                                                       startPoint: .zero, endPoint: CGPoint(x: 0, y: 28)))
                ctx.fill(Path(CGRect(x: x, y: 13, width: width, height: 2)), with: .color(.white.opacity(0.28)))
            }
            let counter = Path(CGRect(x: 0, y: size.height - 14, width: size.width, height: 14))
            ctx.fill(counter, with: .color(Color(hex: 0xB9603F)))
            ctx.fill(Path(CGRect(x: 0, y: size.height - 16, width: size.width, height: 11)), with: .color(Color(hex: 0xED9862)))
            ctx.fill(Path(CGRect(x: 0, y: size.height - 20, width: size.width, height: 8)), with: .color(Color(hex: 0xFFD68B)))
        }
        .accessibilityHidden(true)
    }
}

// MARK: - 装扮预览确认 sheet（ios-economy-15）

/// 大图预览 + 价格 + 明确的「确认购买」——孩子不会再因为点了一下小格子
/// 就意外花掉宝石。
private struct CosmeticPreviewSheet<Preview: View>: View {
    let item: CosmeticItem
    let gems: Int
    @ViewBuilder let preview: () -> Preview
    let onConfirm: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var affordable: Bool { gems >= item.cost }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Capsule()
                    .fill(Color.clear)
                    .frame(height: 4)
                    .padding(.top, 8)

                if item.type == .mascotSkin {
                    preview()
                } else {
                    preview()
                        .frame(maxWidth: 280, minHeight: 180)
                        .background(item.rarity.color.opacity(0.14), in: .rect(cornerRadius: Radius.large))
                }

                VStack(spacing: 6) {
                    Text(item.name)
                        .duoFont(.heading)
                        .foregroundStyle(DuoColors.ink)
                    HStack(spacing: 5) {
                        StudyIcon(.gem, size: 24)
                        Text("\(item.cost)").duoNumeral(.subhead)
                    }
                    .foregroundStyle(affordable ? DuoColors.linkInk : DuoColors.inkMuted)
                    Text(item.description).duoFont(.body).foregroundStyle(DuoColors.ink)
                    Text(affordable
                         ? "购买后自动使用，还剩 \(gems - item.cost) 宝石。"
                         : "还差 \(item.cost - gems) 宝石，完成学习任务就能获得。")
                        .duoFont(.caption)
                        .foregroundStyle(DuoColors.inkMuted)
                        .multilineTextAlignment(.center)
                }

            }.learningContent()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LearningActionDock {
                VStack(spacing: 10) {
                    Button {
                        onConfirm()
                    } label: {
                        HStack(spacing: 6) {
                            StudyIcon(.gem, size: 24)
                            Text("确认购买  \(item.cost)")
                        }
                    }
                    .buttonStyle(ChunkyButtonStyle(affordable ? .primary : .disabled))
                    .disabled(!affordable)
                    .accessibilityIdentifier("cosmetic-confirm-buy")

                    Button("再想想") { dismiss() }
                        .buttonStyle(ChunkyButtonStyle(.ghost))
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

    private var tint: Color {
        item.rarity == .common ? DuoColors.macaw : item.rarity.color
    }

    var body: some View {
        VStack(spacing: Space.m) {
            ZStack {
                Circle()
                    .fill(.white.opacity(0.28))
                    .frame(width: 200)
                Ellipse()
                    .fill(tint.opacity(0.22))
                    .frame(width: 132, height: 16).offset(y: 98)
                StudyIcon(.star, size: 33)
                    .rotationEffect(.degrees(-18)).offset(x: -104, y: -58)
                StudyIcon(.star, size: 23)
                    .rotationEffect(.degrees(20)).offset(x: 102, y: 45)
                MascotView(mood: performance.mood, size: 205, reactTo: performance.reaction,
                           reactKey: replay, skin: item.id)
                    .transition(.opacity)
            }
            .frame(maxWidth: .infinity, minHeight: 252)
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
