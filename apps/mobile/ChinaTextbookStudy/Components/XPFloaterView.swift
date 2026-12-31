import SwiftUI

/// Lift the award within the header. It stays readable until the next turn.
struct XPFloaterView: View {
    let amount: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        Text("+\(amount) XP")
            .duoNumeral(.caption)
            .foregroundStyle(DuoColors.linkInk)
            .offset(y: reduceMotion || shown ? 0 : 3)
            .opacity(reduceMotion || shown ? 1 : 0)
            .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: AnswerBeat.peak)) { shown = true } }
            .accessibilityLabel("获得 \(amount) 经验")
            .accessibilityIdentifier("lesson-xp-award")
    }
}
