import SwiftUI

/// A transfer check is separate from the scheduled review and its rewards.
struct VariantPractice: View {
    let question: Question
    let english: Bool
    @State private var feedback = AnswerReaction()
    @State private var answer = ""
    @State private var verdict: Bool?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            LearningActivityHeader(
                progress: verdict == nil ? 0 : 1, position: "1/1", showsMute: true, onClose: { dismiss() }
            )
            .frame(maxWidth: LearningLayout.contentWidth)
            PracticeTurn(id: question.id, verdict: verdict) {
                PracticeQuestionView(
                    question: question, context: "举一反三 · 不扣心",
                    mathDesk: question.type == .calculation, answer: answer,
                    phase: verdict == nil ? .answering : .checked, isCorrect: verdict,
                    onChange: { if verdict == nil { answer = $0 } })
            } feedback: { verdict in
                LearningFeedbackPanel(
                    correct: verdict, title: verdict ? feedback.title : "看看这一步",
                    answer: question.feedbackAnswer, explanation: question.explanation,
                    audio: question.audio?.explanation, buttonTitle: "返回错题本", reactionKey: 1,
                    onContinue: { dismiss() })
            } check: {
                LearningActionDock {
                    Button {
                        guard verdict == nil, question.canSubmit(answer) else { return }
                        AudioPlayer.shared.stop()
                        let correct = Grade.gradeAnswer(question: question, userAnswer: answer)
                        withAnimation(reduceMotion ? nil : Motion.showVerdict) { verdict = correct }
                        feedback.grade(correct, english: english)
                        feedback.play()
                    } label: {
                        AnswerCheckLabel(question: question, ready: question.canSubmit(answer))
                    }
                    .buttonStyle(ChunkyButtonStyle(.primary)).disabled(!question.canSubmit(answer))
                    .accessibilityIdentifier("检查答案")
                }
            }
        }
        .answerMascotPlacement(turn: 0, checked: verdict != nil, feedback: feedback)
        .onAppear { if SettingsStore.shared.autoNarrate { AudioPlayer.shared.narrate(question) } }
        .onDisappear { AudioPlayer.shared.stop() }
    }
}

struct SkillReport: View {
    @ObservedObject var store: ProgressStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    private var recent: [String: SkillSample] {
        StudyPlan.totals(
            store.progress.skillHistory ?? [:], from: SRS.dateString(daysFromNow: -6), to: SRS.todayString())
    }

    var body: some View {
        let scores = recent
        let prior = StudyPlan.totals(
            store.progress.skillHistory ?? [:],
            from: SRS.dateString(daysFromNow: -13), to: SRS.dateString(daysFromNow: -7))
        let rows = scores.keys.sorted {
            let l = StudyPlan.rate(scores[$0] ?? .init())
            let r = StudyPlan.rate(scores[$1] ?? .init())
            return l == r ? $0 < $1 : l < r
        }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("最近 7 天 · 首次答对情况").duoFont(.heading).accessibilityAddTraits(.isHeader)
                    let layout = typeSize >= .xxxLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                    layout {
                        summary("最近 7 天", scores)
                        summary("之前 7 天", prior)
                    }
                    if let entry = store.dueMistakes.first {
                        Label("今天建议复习「\(StudyPlan.skill(entry.question))」", systemImage: "lightbulb.fill")
                            .duoFont(.subhead).foregroundStyle(DuoColors.linkInk)
                    }
                    if rows.isEmpty {
                        Text("完成一节新课后，这里会显示各知识点的首次答对情况。").duoFont(.body)
                    }
                    ForEach(rows, id: \.self) { name in
                        if let score = scores[name] {
                            VStack(alignment: .leading, spacing: 9) {
                                Text(name).duoFont(.subhead)
                                StyledProgressBar(progress: StudyPlan.rate(score), height: 12,
                                                  fillColor: DuoColors.secondary)
                                    .accessibilityHidden(true)
                                Text("首答正确 \(score.right) / \(score.seen) 题").duoFont(.caption)
                                if let previous = prior[name], previous.seen >= 3, score.seen >= 3 {
                                    let delta = Int(
                                        ((StudyPlan.rate(score) - StudyPlan.rate(previous)) * 100).rounded())
                                    Text(
                                        delta == 0 ? "与前 7 天持平" : "比前 7 天\(delta > 0 ? "提高" : "下降") \(abs(delta)) 个百分点"
                                    )
                                    .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                                } else if score.seen < 3 {
                                    Text("练习还少，先多观察几次").duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                                }
                            }.learningCard()
                        }
                    }
                    Text("仅统计本机新版完成的小课和单元挑战。订正与变式练习不重复计算。")
                        .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                }.foregroundStyle(DuoColors.ink).learningContent()
            }.navigationTitle("学习趋势").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("完成") { StudyActionFeedback.perform { dismiss() } }.tint(DuoColors.linkInk) }
        }
    }

    private func summary(_ title: String, _ stats: [String: SkillSample]) -> some View {
        let seen = stats.values.reduce(0) { $0 + $1.seen }
        let right = stats.values.reduce(0) { $0 + $1.right }
        return VStack(alignment: .leading, spacing: 6) {
            Text(title).duoFont(.caption)
            Text(seen == 0 ? "暂无数据" : "\(right) / \(seen)").duoFont(.heading).foregroundStyle(DuoColors.linkInk)
        }.frame(maxWidth: .infinity, alignment: .leading).learningCard()
    }
}
