import SwiftUI

/// One concrete action before practice. Longer explanations are optional;
/// the unit guide keeps the complete original text, mistakes and recordings.
struct IntroCardView: View {
    let lesson: Lesson
    let knowledge: KnowledgeSummary
    let onStart: () -> Void
    let onExit: () -> Void

    @ObservedObject private var settings = SettingsStore.shared
    @ObservedObject private var player = AudioPlayer.shared
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @AccessibilityFocusState private var focusTitle: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var heroReady = false
    @State private var showDetails = false
    @State private var leaving = false
    @State private var promptRunID: Int?

    private var hint: LessonPreview.Hint {
        LessonPreview.hint(for: lesson, knowledge: knowledge)
    }

    private var details: [LessonPreview.Hint] {
        let prompt = hint.text
        return [
            LessonPreview.Hint(knowledge.coreConcept, audio: knowledge.audio?.coreConcept),
            LessonPreview.Hint(knowledge.keyFormula, audio: knowledge.audio?.keyFormula),
            LessonPreview.Hint(knowledge.tips, audio: knowledge.audio?.tips)
        ].filter {
            let text = $0.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return !text.isEmpty && text != prompt && LessonPreview.isLearnerFacing(text)
        }
    }

    var body: some View {
        let prompt = hint
        let extra = details
        VStack(spacing: 0) {
            header
                .frame(maxWidth: LearningLayout.contentWidth)
            LearningCelebrationBody {
                VStack(spacing: 20) {
                    introduction
                    Text(LessonPreview.title(lessonId: lesson.id, fallback: lesson.title))
                        .duoFont(.title, weight: .heavy)
                        .foregroundStyle(DuoColors.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($focusTitle)
                    Text(MathText.render(prompt.text))
                        .duoFont(.subhead, weight: .medium)
                        .foregroundStyle(DuoColors.ink)
                        .lineSpacing(6)
                        .frame(maxWidth: 360)
                    narration(prompt)
                    if let promptRunID, player.failedSpeechRun == promptRunID {
                        Text("暂时读不出提示，可以再点一次“听提示”。")
                            .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                    }
                    if !extra.isEmpty { explanations(extra) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.center)
            }
            LearningActionDock {
                Button("开始做题") { leave(start: true) }
                    .buttonStyle(ChunkyButtonStyle(.primary))
                    .accessibilityIdentifier("intro-start")
            }
        }
        .background(DuoColors.bg.ignoresSafeArea())
        .onAppear {
            heroReady = true
            focusTitle = true
            guard settings.autoNarrate, !settings.isMuted, !voiceOver else { return }
            read(prompt)
        }
        .onDisappear {
            // The next question may already be speaking during the cross-fade.
            if !leaving && promptRunID == player.currentRunId && player.isPlaying {
                player.stop()
            }
        }
    }

    private var introduction: some View {
        let small = typeSize.isAccessibilitySize
        let ready = reduced || heroReady
        return HStack(alignment: .bottom, spacing: -14) {
            MascotView(mood: .wave, size: small ? 84 : 154, narrates: true)
                .scaleEffect(ready ? 1 : 0.89, anchor: .bottom)
                .rotationEffect(.degrees(ready ? 0 : -5), anchor: .bottom)
                .animation(reduced ? nil : Motion.reveal, value: ready)
            if let first = lesson.questions.first, CampusScene(question: first) == .desks {
                DeskDrawing(marked: false)
                    .frame(width: small ? 72 : 112, height: small ? 56 : 87)
                    .padding(.bottom, 3)
                    .offset(x: ready ? 0 : 13)
                    .animation(reduced ? nil : Motion.reveal.delay(0.06), value: ready)
            }
        }
        .overlay(alignment: .topTrailing) {
            Image(systemName: "sparkles")
                .font(.system(size: small ? 18 : 26, weight: .bold))
                .foregroundStyle(DuoColors.bee)
                .offset(x: -4, y: 5)
                .scaleEffect(ready ? 1 : 0.2)
                .animation(reduced ? nil : Motion.bounce.delay(0.16), value: ready)
        }
        .accessibilityHidden(true)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button { leave(start: false) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 20, weight: .black))
                    .foregroundStyle(DuoColors.inkMuted)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(StudyPressStyle())
            .accessibilityLabel("退出课程")
            .accessibilityIdentifier("intro-exit")
            Text(LessonPreview.unitName(number: lesson.unitNumber, label: lesson.unitLabel, title: lesson.unitTitle))
                .duoFont(.body, weight: .bold)
                .foregroundStyle(DuoColors.ink)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            MuteToggle()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private func read(_ prompt: LessonPreview.Hint) {
        player.narrate(text: prompt.text, path: prompt.audio)
        promptRunID = player.currentRunId
    }

    private func narration(_ prompt: LessonPreview.Hint) -> some View {
        let playing = promptRunID == player.currentRunId && player.isPlaying
        return ReaderPlayButton {
            if playing { player.stop() }
            else { read(prompt) }
        } label: {
            Label(playing ? "停止朗读" : "听提示", systemImage: playing ? "stop.fill" : "play.fill")
                .duoFont(.button)
                .foregroundStyle(DuoColors.linkInk)
                .padding(.horizontal, 20)
                .frame(minHeight: 48)
                .background(DuoColors.selectedFill, in: Capsule())
        }
        .buttonStyle(StudyPressStyle())
        .accessibilityIdentifier("intro-narrate")
    }

    private func explanations(_ entries: [LessonPreview.Hint]) -> some View {
        let actions = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(spacing: 4))
            : AnyLayout(HStackLayout(spacing: 24))
        return VStack(spacing: 12) {
            actions {
                Button {
                    withAnimation(reduced ? nil : Motion.reveal) { showDetails.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Text(showDetails ? "收起讲解" : "查看讲解")
                        Image(systemName: "chevron.down")
                            .rotationEffect(.degrees(showDetails ? 180 : 0))
                    }
                    .duoFont(.body, weight: .bold)
                    .foregroundStyle(DuoColors.linkInk)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(StudyPressStyle())
                .accessibilityIdentifier("intro-details")
                if showDetails {
                    SectionNarrationMenu(title: "听讲解", id: "intro-details-audio",
                        clips: entries.enumerated().map { index, entry in
                            NarrationClip(label: "第 \(index + 1) 段", path: entry.audio)
                        })
                }
            }
            if showDetails {
                ForEach(entries.indices, id: \.self) { i in
                    Text(MathText.render(entries[i].text))
                        .duoFont(.body).foregroundStyle(DuoColors.ink)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .lineSpacing(4)
                }
            }
        }
    }

    private func leave(start: Bool) {
        guard !leaving else { return }
        leaving = true
        player.stop()
        if start {
            HapticEngine.shared.success()
            SFXEngine.shared.play(.unlock)
            onStart()
        } else {
            HapticEngine.shared.tap()
            onExit()
        }
    }
}
