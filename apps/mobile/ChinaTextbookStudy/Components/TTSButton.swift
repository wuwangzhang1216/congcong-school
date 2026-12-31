import SwiftUI

/// A single toolbar control for narration. SettingsStore stops audio when muted.
struct MuteToggle: View {
    @ObservedObject private var settings = SettingsStore.shared

    var body: some View {
        Button {
            settings.toggleMute()
        } label: {
            Image(systemName: settings.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: 20, weight: .semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(StudyPressStyle())
        .accessibilityLabel(settings.isMuted ? "开启朗读" : "关闭朗读")
        .accessibilityIdentifier("mute-toggle")
    }
}

/// A deliberate tap on a reading control must give feedback even when muted.
/// Never change the global sound setting without an explicit choice.
struct ReaderPlayButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder var label: Label
    @ObservedObject private var settings = SettingsStore.shared
    @State private var confirmSound = false

    var body: some View {
        Button {
            if settings.isMuted {
                confirmSound = true
            } else {
                action()
            }
        } label: { label }
        .confirmNarration($confirmSound, play: action)
    }
}

private extension View {
    func confirmNarration(_ presented: Binding<Bool>, play: @escaping () -> Void, cancel: @escaping () -> Void = {}) -> some View {
        alert("语音朗读已关闭", isPresented: presented) {
            Button("开启朗读并播放") {
                StudyActionFeedback.perform {
                    SettingsStore.shared.isMuted = false
                    play()
                }
            }
            Button("取消", role: .cancel, action: cancel)
        } message: {
            Text("开启后即可听到朗读。音效设置保持不变。")
        }
    }
}

/// A single reading control for an explanation. Menu items follow the order
/// of the text, including the original indices of any missing recordings.
struct NarrationClip {
    let label: String
    let path: String?
}

struct SectionNarrationMenu: View {
    let title: String
    let id: String
    let clips: [NarrationClip]

    @ObservedObject private var player = AudioPlayer.shared
    @ObservedObject private var settings = SettingsStore.shared
    @State private var run: Int?
    @State private var pending: [String] = []
    @State private var confirmSound = false

    private var isPlaying: Bool {
        player.isPlaying && run == player.currentRunId
    }

    var body: some View {
        let available = clips.compactMap { clip -> (label: String, path: String)? in
            guard let path = clip.path, !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  player.canPlay(path) else { return nil }
            return (clip.label, path)
        }
        HStack(spacing: 0) {
            if isPlaying {
                Button(action: stop) { actionTitle("停止") }
                    .accessibilityLabel("停止朗读")
                    .accessibilityIdentifier(id + "-stop")
            } else if available.count > 1 {
                Menu {
                    Button(available.count == clips.count ? "连续朗读" : "朗读已有片段") {
                        StudyActionFeedback.perform { request(available.map(\.path)) }
                    }
                    Section("选择段落") {
                        ForEach(available.indices, id: \.self) { index in
                            Button(available[index].label) {
                                StudyActionFeedback.perform { request([available[index].path]) }
                            }
                        }
                    }
                } label: {
                    actionTitle(run != nil && run == player.failedSpeechRun ? "重试朗读" : title)
                }
                .accessibilityLabel(title)
                .accessibilityHint("连续朗读或选择段落")
                .accessibilityIdentifier(id)
            } else if let only = available.first {
                Button { request([only.path]) } label: { actionTitle(clips.count == 1 ? title : "听" + only.label) }
                    .accessibilityHint(only.label)
                    .accessibilityIdentifier(id)
            } else if !clips.isEmpty {
                Text("录音不可用").duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                    .accessibilityHint("可在课本页补音频")
            }
        }
        .buttonStyle(StudyPressStyle())
        .duoFont(.button, weight: .bold)
        .tint(DuoColors.linkInk)
        .confirmNarration($confirmSound) {
            start(pending)
            pending = []
        } cancel: {
            pending = []
        }
        .onDisappear(perform: stop)
    }

    private func actionTitle(_ text: String) -> some View {
        Text(text).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    }

    private func request(_ paths: [String]) {
        if settings.isMuted {
            pending = paths
            confirmSound = true
        } else {
            start(paths)
        }
    }

    private func start(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        player.play(paths: paths)
        run = player.currentRunId
    }

    private func stop() {
        if isPlaying { player.stop() }
        run = nil
    }
}
