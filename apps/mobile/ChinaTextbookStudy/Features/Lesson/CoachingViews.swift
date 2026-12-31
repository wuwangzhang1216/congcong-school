import SwiftUI

struct HintPage: View {
    let question: Question
    @State private var step = 0
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AccessibilityFocusState private var readingHint: Bool
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var player = AudioPlayer.shared
    var body: some View {
        let steps = StudyCoach.steps(question)
        let text = steps[step]
        let playing = player.spokenQuestion == text
        VStack(spacing: 12) {
            ScrollView {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        MascotView(mood: step == 0 ? .think : .wave, size: 68, narrates: true)
                            .accessibilityHidden(true)
                        Text(steps.count == 1 ? "提示" : step == 0 ? "找线索" : "想方法")
                            .duoFont(.heading).foregroundStyle(DuoColors.ink)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityValue(steps.count > 1 ? "第 \(step + 1) 步，共 \(steps.count) 步" : "")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Text(MathText.render(text)).duoFont(.subhead, weight: .medium).foregroundStyle(DuoColors.ink)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .background(DuoColors.selectedFill, in: .rect(cornerRadius: 18))
                        .overlay(alignment: .topLeading) {
                            Rectangle().fill(DuoColors.selectedFill)
                                .frame(width: 14, height: 14)
                                .rotationEffect(.degrees(45)).offset(x: 27, y: -6)
                        }
                        .accessibilityIdentifier("hint-body")
                        .accessibilityFocused($readingHint)
                        .id(step)
                        .transition(reduced ? .identity : .opacity)
                        .onAppear { readingHint = true }
                    HStack {
                        Button {
                            if playing { player.stop() } else { player.narrate(text: text, path: nil, preview: true) }
                        } label: {
                            Text(playing ? "停止" : "听提示")
                                .frame(minHeight: 44)
                                .padding(.horizontal, 12)
                                .contentShape(Rectangle())
                        }.accessibilityIdentifier("read-hint")
                        Spacer()
                        if steps.count > 1 {
                            Button(step == 0 ? "下一步" : "上一步") {
                                player.stop()
                                HapticEngine.shared.tap()
                                SFXEngine.shared.play(.place)
                                withAnimation(reduced ? nil : Motion.reveal) { step = 1 - step }
                            }.frame(minHeight: 44).accessibilityIdentifier("next-hint")
                        }
                    }
                    .buttonStyle(StudyPressStyle())
                    .duoFont(.subhead, weight: .bold)
                    .foregroundStyle(DuoColors.linkInk)
                    if player.failedPrompt == text {
                        Text("提示录音暂时不可用，可以直接看文字。")
                            .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                    }
                }
            }.scrollBounceBehavior(.basedOnSize)
            Button("我来试试") { dismiss() }.buttonStyle(ChunkyButtonStyle(.primary)).accessibilityIdentifier(
                "dismiss-hint")
        }
        .learningContent()
        .padding(.top, 8)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(DuoColors.bg)
        .onDisappear { player.stop() }
    }
}

/// Offer another attempt without showing which answer was correct.
struct GuidedRetry: View {
    let text: String
    @Environment(\.dynamicTypeSize) private var typeSize
    let reveal: () -> Void
    let retry: () -> Void
    @ObservedObject private var player = AudioPlayer.shared

    @Environment(\.colorSchemeContrast) private var contrast

    private var tools: some View {
        HStack(spacing: 8) {
            Button {
                player.stop()
                HapticEngine.shared.tap()
                reveal()
            } label: {
                Text("查看解析")
                    .duoFont(.body, weight: .bold)
                    .foregroundStyle(DuoColors.retryInk)
                    .frame(minWidth: 52, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(StudyPressStyle())
            .accessibilityIdentifier("reveal-solution")
            .accessibilityHint("会显示正确答案和解题方法")
            Button {
                if player.spokenQuestion == text {
                    player.stop()
                } else {
                    player.narrate(text: text, path: nil, preview: true)
                }
            } label: {
                Text(player.spokenQuestion == text ? "停止" : "听提示")
                    .duoFont(.body, weight: .bold)
                    .foregroundStyle(DuoColors.retryInk)
                    .frame(minWidth: 52, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(StudyPressStyle())
            .accessibilityLabel(player.spokenQuestion == text ? "停止朗读" : "听提示")
        }
    }

    var body: some View {
        FeedbackDock(color: DuoColors.retryFill) {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    let layout = typeSize > .xLarge
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                        : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        Text("再试不扣心")
                            .duoFont(.heading, weight: .heavy)
                            .accessibilityAddTraits(.isHeader)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        tools
                    }
                    .foregroundStyle(contrast == .increased ? DuoColors.retryInk : DuoColors.retryAccent)
                    if player.failedPrompt == text {
                        Text("录音暂时不可用，请看上方提示。")
                            .duoFont(.caption).foregroundStyle(DuoColors.retryInk)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: typeSize.isAccessibilitySize ? 198 : 166)
            .fixedSize(horizontal: false, vertical: true)
        } action: {
            Button("再试一次", action: retry)
                .buttonStyle(ChunkyButtonStyle(.retry))
                .accessibilityLabel("再试一次 · 不再扣心")
                .accessibilityIdentifier("guided-retry")
        }
        .transition(.identity)
        .task {
            await player.narrateFeedback(text, path: nil, after: .milliseconds(380))
        }
    }
}

struct QuantityRail: View {
    let question: Question
    let answer: String
    let checked: Bool
    let onChange: (String) -> Void
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        let sorted = question.options.indices.sorted {
            question.options[$0].compare(question.options[$1], options: .numeric) == .orderedAscending
        }
        let layout =
            size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 6))
        layout {
            ForEach(sorted, id: \.self) { i in
                let key = String(UnicodeScalar(i + 65)!)
                let right = Grade.correctChoiceLetter(question: question) == key
                let selected = key == answer
                let state: OptionCardState =
                    checked ? (right ? .correct : selected ? .wrong : .disabled) : selected ? .selected : .default
                Button {
                    HapticEngine.shared.tap()
                    SFXEngine.shared.play(.place, pitchStep: sorted.firstIndex(of: i) ?? 0)
                    onChange(key)
                } label: {
                    VStack(spacing: 8) {
                        Image(systemName: checked && right ? "checkmark.circle.fill" :
                                checked && selected ? "xmark.circle.fill" :
                                selected ? "arrowtriangle.down.fill" : "circle")
                            .frame(height: 22)
                            .foregroundStyle(checked && right ? DuoColors.successInk :
                                              checked && selected ? DuoColors.errorInk :
                                              selected ? DuoColors.linkInk : DuoColors.inkMuted)
                            .accessibilityHidden(true)
                        Text(question.options[i]).duoFont(.heading).frame(maxWidth: .infinity)
                    }.optionCard(state: state)
                }.buttonStyle(OptionCardButtonStyle(state: state))
                    .disabled(checked)
                    .accessibilityIdentifier("quantity-" + key)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityValue(checked && right ? "正确答案" : checked && selected ? "答错了" : selected ? "已选择" : "")
            }
        }
    }
}
