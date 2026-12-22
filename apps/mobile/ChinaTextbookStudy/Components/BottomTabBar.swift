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
    @Binding var activeTab: AppTab
    @ObservedObject var progressStore: ProgressStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                tabItem(tab)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(DuoColors.bg.ignoresSafeArea(.container, edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle().fill(DuoColors.border).frame(height: 1)
        }
    }

    @ViewBuilder
    private func tabItem(_ tab: AppTab) -> some View {
        let isActive = activeTab == tab
        let badge = tab.badge(in: progressStore)
        Button {
            HapticEngine.shared.tap()
            activeTab = tab
        } label: {
            VStack(spacing: 4) {
                StudyIcon(tab.icon, size: 34)
                    .scaleEffect(isActive && !reduceMotion ? 1.09 : 1)
                    .animation(reduceMotion ? nil : Motion.bounce, value: isActive)
                    .frame(width: 54, height: 42)
                    .background(isActive ? DuoColors.selectedFill : .clear, in: .rect(cornerRadius: 13))
                    .overlay {
                        if isActive {
                            RoundedRectangle(cornerRadius: 13).strokeBorder(DuoColors.selectedBorder, lineWidth: 2)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if let badge { NavigationBadge(text: badge).offset(x: 4, y: -3) }
                    }
                Text(tab.label).duoFont(.micro, weight: .bold)
                    .foregroundStyle(isActive ? DuoColors.linkInk : DuoColors.inkMuted)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.label)
        .accessibilityValue(tab.badgeDescription(in: progressStore))
        .accessibilityIdentifier("tab-\(tab.rawValue)")
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
    }
}

enum AppTab: String, CaseIterable {
    case learn, league, review, shop, profile

    @MainActor func badge(in store: ProgressStore) -> String? {
        let count: Int
        switch self {
        case .league: return store.pendingLeagueResult == nil ? nil : ""
        case .review: count = store.dueMistakes.count
        case .profile: count = store.claimableQuestCount + store.claimableAchievementCount
        default: return nil
        }
        return count == 0 ? nil : (count > 99 ? "99+" : "\(count)")
    }

    @MainActor func badgeDescription(in store: ProgressStore) -> String {
        guard let text = badge(in: store) else { return "" }
        switch self {
        case .review: return "\(text) 道错题待复习"
        case .profile: return "\(text) 个奖励可领取"
        default: return "有新内容"
        }
    }

    var label: String {
        switch self {
        case .learn:   return "学习"
        case .league:  return "排行"
        case .review:  return "错题本"
        case .shop:    return "商店"
        case .profile: return "我的"
        }
    }

    var icon: StudyIcon.Kind {
        switch self {
        case .learn: return .home
        case .league: return .trophy
        case .review: return .book
        case .shop: return .shop
        case .profile: return .profile
        }
    }
}
