import SwiftUI
import UIKit

/// The preference is local to this installation, like UIKit's alternate icon.
/// Infer it once before the first automatic change, including on upgrades.
@MainActor
final class PandaIconController: ObservableObject {
    static let shared: PandaIconController = {
        let defaults = StudyAutomation.preferences
        return PandaIconController(
            defaults: defaults,
            readIcon: { UIApplication.shared.alternateIconName },
            canChange: {
                StudyAutomation.canChangeIcon && UIApplication.shared.applicationState == .active && UIApplication.shared.supportsAlternateIcons
            },
            setIcon: { try await UIApplication.shared.setAlternateIconName($0) }
        )
    }()

    private static let key = "cstf.icon.automatic"
    private let defaults: UserDefaults
    private let readIcon: () -> String?
    private let canChange: () -> Bool
    private let setIcon: (String?) async throws -> Void
    @Published private(set) var automatic: Bool
    @Published private(set) var current: String?
    @Published private(set) var applying = false

    init(defaults: UserDefaults, readIcon: @escaping () -> String?, canChange: @escaping () -> Bool,
         setIcon: @escaping (String?) async throws -> Void) {
        self.defaults = defaults
        self.readIcon = readIcon
        self.canChange = canChange
        self.setIcon = setIcon
        let name = readIcon()
        current = name
        automatic = defaults.object(forKey: Self.key) as? Bool ?? (name == nil)
        defaults.set(automatic, forKey: Self.key)
    }

    func refresh() {
        let actual = readIcon()
        if actual != current { current = actual }
    }

    func sync(_ mood: PandaMood) async {
        guard automatic, !applying else { return }
        refresh()
        guard current != mood.alternateIconName else { return }
        _ = await apply(mood, automatic: true)
    }

    func apply(_ mood: PandaMood, automatic requested: Bool) async -> Bool {
        guard !applying else { return false }
        refresh()
        let target = mood.alternateIconName
        if target != current {
            guard canChange() else { return false }
            applying = true
            defer { applying = false }
            do {
                try await setIcon(target)
                refresh()
                guard current == target else { return false }
            } catch {
                refresh()
                return false
            }
        }
        if requested != automatic {
            automatic = requested
            defaults.set(requested, forKey: Self.key)
        }
        return true
    }
}

struct PandaIconSetting: View {
    @ObservedObject var progressStore: ProgressStore
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var icons = PandaIconController.shared
    @State private var presented = false

    var body: some View {
        let mood = PandaMood.allCases.first { $0.alternateIconName == icons.current } ?? .happy
        Button { presented = true } label: {
            HStack(spacing: 12) {
                PandaPortrait(mood: mood, size: 46).accessibilityHidden(true)
                Text("桌面图标").duoFont(.body, weight: .bold)
                    .foregroundStyle(DuoColors.ink)
                Spacer(minLength: 0)
                Text(icons.automatic ? "自动" : mood.title).duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                Image(systemName: "chevron.right").foregroundStyle(DuoColors.inkMuted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(StudyPressStyle())
        .learningCard()
        .accessibilityIdentifier("settings-panda-icon")
        .sheet(isPresented: $presented) {
            PandaIconPicker(progressStore: progressStore, icons: icons, selection: mood, follow: icons.automatic)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { icons.refresh() }
        }
    }
}

private struct PandaIconPicker: View {
    @ObservedObject var progressStore: ProgressStore
    @ObservedObject var icons: PandaIconController
    @State var selection: PandaMood
    @State var follow: Bool
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let greeting = progressStore.pandaGreeting
        let supported = UIApplication.shared.supportsAlternateIcons
        let desired = follow ? greeting.mood : selection
        let active = follow == icons.automatic && desired.alternateIconName == icons.current
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Button {
                        follow = true
                        HapticEngine.shared.tap()
                    } label: {
                        HStack(spacing: 12) {
                            PandaPortrait(mood: greeting.mood, size: 60).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("自动跟随学习状态").duoFont(.subhead, weight: .heavy)
                                    .foregroundStyle(follow ? DuoColors.linkInk : DuoColors.ink)
                                Text("今天的聪聪 · \(greeting.mood.title)")
                                    .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: follow ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(follow ? DuoColors.linkInk : DuoColors.inkMuted)
                                .accessibilityHidden(true)
                        }
                        .padding(14)
                        .background(follow ? DuoColors.selectedFill : DuoColors.surface, in: .rect(cornerRadius: Radius.control))
                        .overlay {
                            RoundedRectangle(cornerRadius: Radius.control)
                                .strokeBorder(follow ? DuoColors.selectedBorder : DuoColors.border, lineWidth: 2)
                        }
                    }
                    .buttonStyle(StudyPressStyle())
                    .disabled(icons.applying)
                    .accessibilityAddTraits(follow ? .isSelected : [])
                    .accessibilityIdentifier("auto-panda-icon")
                    Text("固定表情").duoFont(.subhead, weight: .heavy)
                        .foregroundStyle(DuoColors.ink).accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 120 : 72),
                                                 spacing: 10)], spacing: 14) {
                        ForEach(PandaMood.allCases, id: \.self) { mood in
                            option(mood)
                        }
                    }
                    Text(!supported ? "当前设备不支持更换图标。" : follow
                         ? "打开 App 或学完回到首页时，聪聪会根据学习记录换表情。更换时，iOS 会显示提示。"
                         : "图标会保持这个表情，直到你重新选择。")
                        .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: 410)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom) {
                Button(follow ? (active ? "已开启自动切换" : "自动切换")
                       : (active ? "已固定「\(desired.title)」" : "固定「\(desired.title)」")) {
                    apply(desired)
                }
                    .buttonStyle(ChunkyButtonStyle())
                    .disabled(!supported || active || icons.applying)
                    .accessibilityIdentifier("apply-panda-icon")
                    .frame(maxWidth: 410)
                    .padding(20)
                    .background(DuoColors.bg)
            }
            .background(DuoColors.bg.ignoresSafeArea())
            .navigationTitle("桌面图标")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { StudyActionFeedback.perform { dismiss() } } }
            }
            .alert("暂时无法更换图标", isPresented: $failed) {
                Button("知道了", role: .cancel) {}
            } message: { Text("当前图标已保留，请稍后再试。") }
        }
    }

    private func option(_ mood: PandaMood) -> some View {
        let selected = !follow && selection == mood
        let used = !icons.automatic && mood.alternateIconName == icons.current
        return Button {
            follow = false
            selection = mood
            HapticEngine.shared.tap()
        } label: {
            VStack(spacing: 8) {
                PandaPortrait(mood: mood, size: 60)
                    .overlay(alignment: .topTrailing) {
                        if used {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 21, weight: .bold))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color(hex: 0x096992))
                                .background(.white, in: Circle())
                                .offset(x: 4, y: -4)
                        }
                    }
                Text(mood.title).duoFont(.body, weight: .bold)
                    .foregroundStyle(selected ? DuoColors.linkInk : DuoColors.ink)
            }
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(selected ? DuoColors.selectedFill : DuoColors.surface, in: .rect(cornerRadius: Radius.control))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.control)
                    .strokeBorder(selected ? DuoColors.selectedBorder : DuoColors.border, lineWidth: 2)
            }
        }
        .buttonStyle(StudyPressStyle())
        .disabled(icons.applying)
        .accessibilityLabel(mood.title + (used ? "，使用中" : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("panda-icon-" + mood.rawValue)
    }

    private func apply(_ desired: PandaMood) {
        Task { @MainActor in
            if await icons.apply(desired, automatic: follow) {
                HapticEngine.shared.success()
            } else {
                failed = true
            }
        }
    }
}
