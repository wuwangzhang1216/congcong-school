import SwiftUI

/// Achievement wall (Wave D, ios-retention-10) — tiered families with a claim
/// flow: each family shows its current badge tier + progress toward the next,
/// and an unlocked-but-unclaimed tier surfaces a bright「领取 +N💎」button.
struct AchievementsView: View {
    @ObservedObject var progressStore: ProgressStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var snapshot: AchievementProgressSnapshot { progressStore.achievementSnapshot }
    /// Permanent ledger ∪ live snapshot — an earned badge never re-locks.
    private var unlockedIds: Set<String> { progressStore.unlockedAchievementIds }

    /// Family id → gems just claimed; drives the transient "+N 💎" flash.
    @State private var recentClaims: [String: Int] = [:]

    /// 成就领取时刻的分享卡（Wave E2）：领取后弹小卡片，可分享可关闭。
    @State private var shareMoment: ShareMoment?
    @State private var onlyClaimable = false
    @State private var received = false

    private var visibleFamilies: [Achievements.Family] {
        let all = Achievements.families
        let available = progressStore.claimableAchievementIds
        guard !available.isEmpty else { return all }
        let ready = all.filter { family in family.tiers.contains { available.contains($0.id) } }
        if onlyClaimable { return ready }
        return ready + all.filter { family in !ready.contains { $0.id == family.id } }
    }

    private func emblem(for family: Achievements.Family) -> StudyIcon.Kind {
        switch family.id {
        case "lessons": .book
        case "xp": .bolt
        case "streak": .flame
        case "perfect": .star
        case "cosmetic": .shop
        case "gems": .gem
        default: .shield
        }
    }


    private struct ShareMoment: Identifiable {
        let id: String          // achievement id
        let name: String
        let reward: Int
        let image: UIImage
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                summary
                LazyVGrid(columns: typeSize.isAccessibilitySize
                          ? [GridItem(.flexible())]
                          : [GridItem(.adaptive(minimum: 318), spacing: Space.l)], spacing: Space.l) {
                    ForEach(visibleFamilies) { family in
                        familyCard(family)
                    }
                }
            }
            .frame(maxWidth: 940)
            .padding(LearningLayout.pagePadding)
            .frame(maxWidth: .infinity)
        }
        .background(DuoColors.bg.ignoresSafeArea())
        .navigationTitle("成就墙")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $shareMoment) { moment in
            shareMomentSheet(moment)
                .onDisappear { received = false }
        }
    }

    /// 领取成就后的分享小卡：预览 + ShareLink + 关闭。
    private func shareMomentSheet(_ moment: ShareMoment) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                HStack(spacing: 6) {
                    ForEach(-1...1, id: \.self) { position in
                        let centre = position == 0
                        StudyIcon(centre ? .gem : .star, size: centre ? 66 : 26)
                            .rotationEffect(.degrees(Double(position) * 18))
                            .scaleEffect(received || reduceMotion ? 1 : 0.52)
                            .offset(y: received || reduceMotion ? 0 : 12)
                            .animation(reduceMotion ? nil : Motion.bounce.delay(centre ? 0 : 0.12),
                                       value: received)
                    }
                }
                .accessibilityHidden(true)
                .onAppear { received = true }
                Label("已领取「\(moment.name)」", systemImage: "checkmark.circle.fill")
                    .duoFont(.heading).foregroundStyle(DuoColors.successInk)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Text("+\(moment.reward) 宝石").duoNumeral(.heading, weight: .heavy)
                    Text("现有 \(progressStore.gems)").duoNumeral(.body)
                        .foregroundStyle(DuoColors.inkMuted)
                }.foregroundStyle(DuoColors.ink).accessibilityElement(children: .combine)
                    .accessibilityIdentifier("achievement-receipt")
                Image(uiImage: moment.image).resizable().scaledToFit().frame(maxHeight: 300)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.card))
            }.learningContent()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LearningActionDock {
                VStack(spacing: 10) {
                    ShareCardLink(image: moment.image, filename: "成就-\(moment.name).png", previewTitle: "成就「\(moment.name)」", label: "分享成就卡")
                    Button("回到成就墙") { shareMoment = nil }.buttonStyle(ChunkyButtonStyle(.ghost))
                        .accessibilityIdentifier("achievement-share-dismiss")
                }
            }
        }
        .background(DuoColors.bg)
        .presentationDetents([.large]).presentationDragIndicator(.visible)
    }

    // MARK: - Summary

    private var summary: some View {
        let unlocked = unlockedIds.count
        let total = Achievements.all.count
        let available = progressStore.claimableAchievementIds
        let gems = Achievements.all.filter { available.contains($0.id) }.reduce(0) { $0 + $1.reward }
        return VStack(spacing: 14) {
            HStack(spacing: 18) {
                StudyMedal(color: DuoColors.bee, size: 76, icon: .trophy)
                    .rotationEffect(.degrees(-7))
                VStack(alignment: .leading, spacing: 8) {
                    Text("已解锁 \(unlocked) / \(total)").duoFont(.heading, weight: .heavy).foregroundStyle(DuoColors.ink)
                        .accessibilityAddTraits(.isHeader)
                    StyledProgressBar(progress: Double(unlocked) / Double(max(total, 1)), height: 15,
                                      fillColor: DuoColors.bee, trackColor: DuoColors.surface)
                        .accessibilityLabel("成就解锁进度")
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            .background(
                LinearGradient(colors: [DuoColors.bee.opacity(0.23), DuoColors.fox.opacity(0.08)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: .rect(cornerRadius: Radius.large)
            )
            if !available.isEmpty {
                Button {
                    HapticEngine.shared.tap()
                    SFXEngine.shared.play(.tap)
                    withAnimation(reduceMotion ? nil : Motion.reveal) { onlyClaimable.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Text(onlyClaimable ? "查看全部成就" : "只看待领取 · \(available.count)")
                            .duoFont(.body, weight: .bold)
                        Spacer()
                        StudyIcon(.gem, size: 21)
                        Text("\(gems)").duoNumeral(.body)
                    }
                    .frame(minHeight: 44).padding(.horizontal, 12).padding(.vertical, 3)
                    .foregroundStyle(DuoColors.linkInk)
                    .background(DuoColors.surface, in: .rect(cornerRadius: Radius.control))
                    .overlay { RoundedRectangle(cornerRadius: Radius.control).strokeBorder(
                        onlyClaimable ? DuoColors.selectedBorder : DuoColors.border, lineWidth: 2) }
                }
                .buttonStyle(ChunkyChipStyle(ledgeColor: DuoColors.border, isCapsule: false))
                .accessibilityLabel(onlyClaimable ? "查看全部成就" : "只看待领取的成就")
                .accessibilityValue("\(available.count) 项待领，共 \(gems) 颗宝石")
                .accessibilityIdentifier("achievement-filter")
                .accessibilityAddTraits(onlyClaimable ? .isSelected : [])
            }
        }
        .onChange(of: available.isEmpty) { _, empty in if empty { onlyClaimable = false } }
    }

    // MARK: - Family card

    @ViewBuilder
    private func familyCard(_ family: Achievements.Family) -> some View {
        let highest = family.highestUnlocked(unlockedIds: unlockedIds)
        let next = family.nextTier(unlockedIds: unlockedIds)
        let available = progressStore.claimableAchievementIds
        let pending = family.tiers.filter { available.contains($0.id) }
        // Show the same tier that tapping the claim button will award.
        let claimable = pending.first
        let display = claimable ?? highest ?? family.tiers[0]
        let tint = Color(hex: UInt32(display.colorHex))
        let earned = highest != nil

        VStack(alignment: .leading, spacing: 14) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(spacing: 16))
            layout {
                StudyMedal(color: tint, size: 68, icon: emblem(for: family), earned: earned)
                    .scaleEffect(!reduceMotion && recentClaims[family.id] != nil ? 1.12 : 1)
                    .animation(reduceMotion ? nil : Motion.bounce, value: recentClaims[family.id] != nil)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(display.name)

                VStack(alignment: .leading, spacing: 6) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            Text(family.name).duoFont(.subhead, weight: .heavy).foregroundStyle(DuoColors.ink).fixedSize()
                            Spacer()
                            tierPips(family)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(family.name).duoFont(.subhead).foregroundStyle(DuoColors.ink)
                            tierPips(family)
                        }
                    }
                    if let claimable {
                        Text(claimable.description)
                            .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        if pending.count > 1 {
                            Text("\(pending.count) 项待领")
                                .duoFont(.body, weight: .bold)
                                .foregroundStyle(DuoColors.successInk)
                        }
                    } else if let next {
                        Text(next.description)
                            .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel("解锁\(next.name)，\(next.description)")
                    } else {
                        Text("已解锁「\(display.name)」")
                            .duoFont(.body, weight: .bold)
                            .foregroundStyle(DuoColors.successInk)
                    }

                    if let next, next.goal > 1, claimable == nil {
                        let progress = min(next.progress(snapshot), next.goal)
                        HStack(spacing: 10) {
                            StyledProgressBar(
                                progress: Double(progress) / Double(next.goal),
                                height: 12,
                                fillColor: tint
                            )
                            Text("\(progress) / \(next.goal)")
                                .duoNumeral(.caption).foregroundStyle(DuoColors.ink)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("解锁进度")
                        .accessibilityValue("\(progress) / \(next.goal)")
                    }
                }
            }

            if let gems = recentClaims[family.id] {
                HStack(spacing: 6) {
                    StudyIcon(.gem, size: 20)
                    Text("+\(gems) 已入账！").duoFont(.caption)
                }
                .foregroundStyle(DuoColors.successInk)
                .frame(maxWidth: .infinity, minHeight: 55, alignment: .center)
                .background(DuoColors.correctFill, in: .rect(cornerRadius: Radius.card))
                .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
            } else if let claimable {
                Button {
                    claim(claimable, in: family)
                } label: {
                    HStack(spacing: 6) {
                        StudyIcon(.gem, size: 22)
                        Text("领取「\(claimable.name)」 +\(claimable.reward)")
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(ChunkyButtonStyle(.primary))
                .accessibilityLabel("领取\(claimable.name)，\(claimable.reward) 颗宝石")
                .accessibilityIdentifier("ach-claim-\(claimable.id)")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: Radius.large).fill(DuoColors.surface)
                .overlay {
                    if claimable != nil {
                        RoundedRectangle(cornerRadius: Radius.large)
                            .fill(LinearGradient(colors: [tint.opacity(0.1), .clear],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
                }
        }
        .overlay {
            RoundedRectangle(cornerRadius: Radius.large)
                .strokeBorder(claimable != nil ? tint : DuoColors.border, lineWidth: 2)
        }
    }

    /// One pip per tier — filled in the family tint once that tier is earned.
    private func tierPips(_ family: Achievements.Family) -> some View {
        HStack(spacing: 4) {
            ForEach(family.tiers, id: \.id) { tier in
                let earned = unlockedIds.contains(tier.id)
                StudyIcon(.star, size: 18)
                    .saturation(earned ? 1 : 0)
                    .opacity(earned ? 1 : 0.58)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("已解锁 \(family.tiers.filter { unlockedIds.contains($0.id) }.count) 星，共 \(family.tiers.count) 星")
    }

    // MARK: - Claiming

    private func claim(_ tier: Achievement, in family: Achievements.Family) {
        let gems = progressStore.claimAchievement(tier.id)
        guard gems > 0 else {
            HapticEngine.shared.wrong()
            return
        }
        HapticEngine.shared.success()
        SFXEngine.shared.play(.unlock)
        withAnimation(reduceMotion ? nil : Motion.bounce) { recentClaims[family.id] = gems }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                _ = recentClaims.removeValue(forKey: family.id)
            }
        }
        // 成就领取时刻的分享卡（Wave E2）。
        if let image = ShareCard.renderBadge(ShareCard.BadgeData(
            icon: emblem(for: family),
            tint: Color(hex: UInt32(tier.colorHex)),
            headline: "成就解锁！",
            title: tier.name,
            subtitle: tier.description
        )) {
            shareMoment = ShareMoment(id: tier.id, name: tier.name, reward: gems, image: image)
        }
    }
}
