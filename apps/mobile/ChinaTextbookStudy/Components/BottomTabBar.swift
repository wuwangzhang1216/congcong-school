import SwiftUI

struct NavigationBadge: View {
    let text: String

    var body: some View {
        Text(text).duoNumeral(.micro).foregroundStyle(.white)
            .padding(.horizontal, text.isEmpty ? 0 : 6)
            .frame(minWidth: text.isEmpty ? 12 : 20, minHeight: text.isEmpty ? 12 : 20)
            .background(Color(hex: 0xD32846), in: .capsule)
            .overlay(Capsule().strokeBorder(DuoColors.bg, lineWidth: 2))
    }
}

struct BottomTabBar: View {
    @Namespace private var tabMarker
    @Binding var activeTab: AppTab
    @ObservedObject var progressStore: ProgressStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        // Six equal touch targets span the bar, including the spaces between glyphs.
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                tabItem(tab)
            }
        }
        .padding(.horizontal, 2.5)
        .padding(.top, 8 - 1 / displayScale)
        .padding(.bottom, 1 + 1 / displayScale)
        .animation(reduceMotion ? nil : .spring(response: 0.29, dampingFraction: 0.85), value: activeTab)
        .background(DuoColors.bg.ignoresSafeArea(.container, edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle().fill(DuoColors.tabDivider).frame(height: 2)
        }
    }

    @ViewBuilder
    private func tabItem(_ tab: AppTab) -> some View {
        let isActive = activeTab == tab
        let badge = tab.badge(in: progressStore)
        let shouldBounce = isActive && !reduceMotion
        Button {
            HapticEngine.shared.tap()
            SFXEngine.shared.play(.tap)
            activeTab = tab
        } label: {
            RouteTabGlyph(tab: tab)
                .frame(width: 34, height: 34)
                .keyframeAnimator(initialValue: CGFloat.zero, trigger: isActive) { icon, lift in
                    let rise = shouldBounce ? lift : 0
                    icon.scaleEffect(1 + rise * 0.06, anchor: .bottom)
                        .offset(y: -4 * rise)
                } keyframes: { _ in
                    CubicKeyframe(-0.30, duration: 0.055)
                    CubicKeyframe(1, duration: 0.12)
                    SpringKeyframe(0, duration: 0.25, spring: .snappy)
                }
                .frame(width: 44, height: 44)
                .background {
                    if isActive { selection }
                }
                .overlay {
                    if badge != nil {
                        Circle().fill(Color(hex: 0xFF4B4B))
                            .frame(width: 8, height: 8)
                            .padding(2)
                            .background(isActive ? DuoColors.selectedFill : DuoColors.bg, in: .circle)
                            .offset(x: 12 - 1 / displayScale, y: 12)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.top, 8)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(StudyPressStyle())
        .accessibilityLabel(tab.label)
        .accessibilityShowsLargeContentViewer { Text(tab.label) }
        .accessibilityValue(tab.badgeDescription(in: progressStore))
        .accessibilityIdentifier("tab-\(tab.rawValue)")
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
    }

    private var selection: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(DuoColors.selectedFill)
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(colorScheme == .dark ? DuoColors.selectedBorder : Color(hex: 0x84D7FF), lineWidth: 2)
            }
            .frame(width: 44, height: 44)
            .matchedGeometryEffect(id: "active", in: tabMarker)
    }
}

enum AppTab: String, CaseIterable {
    case learn, quests, league, review, shop, profile

    @MainActor func badge(in store: ProgressStore) -> String? {
        let count: Int
        switch self {
        case .league: return store.pendingLeagueResult == nil ? nil : ""
        case .review: count = store.dueMistakes.count
        case .quests: count = store.claimableQuestCount
        case .profile: count = store.claimableAchievementCount
        default: return nil
        }
        return count == 0 ? nil : (count > 99 ? "99+" : "\(count)")
    }

    @MainActor func badgeDescription(in store: ProgressStore) -> String {
        guard let text = badge(in: store) else { return "" }
        switch self {
        case .review: return "\(text) 道错题待复习"
        case .quests: return "\(text) 个任务奖励可领取"
        case .profile: return "\(text) 个成就奖励可领取"
        default: return "有新内容"
        }
    }

    var label: String {
        switch self {
        case .learn:   return "学习"
        case .quests:  return "任务"
        case .league:  return "排行榜"
        case .review:  return "错题本"
        case .shop:    return "商店"
        case .profile: return "个人主页"
        }
    }

    var icon: StudyIcon.Kind {
        switch self {
        case .learn: return .home
        case .quests: return .chest
        case .league: return .trophy
        case .review: return .book
        case .shop: return .shop
        case .profile: return .profile
        }
    }
}
