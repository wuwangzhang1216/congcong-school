import SwiftUI

/// Show the three slots immediately. Each earned star lands on its own beat,
/// with the centre star slightly higher. Leaving cancels the remaining audio.
struct StarRevealView: View {
    let earnedStars: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = 0

    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<3, id: \.self) { index in
                let size: CGFloat = index == 1 ? 72 : 60
                let visible = index < (reduceMotion ? earnedStars : revealed)
                ZStack {
                    StudyIcon(.star, size: size)
                        .saturation(0)
                        .opacity(visible ? 0 : 0.22)
                    StudyIcon(.star, size: size)
                        .opacity(visible ? 1 : 0)
                        .scaleEffect(visible || reduceMotion ? 1 : 0.4)
                        .rotationEffect(.degrees(visible || reduceMotion ? 0 : -50))
                }
                .rotationEffect(.degrees(Double(index - 1) * 10))
                .offset(y: index == 1 ? -6 : 3)
            }
        }
        .task(id: earnedStars) {
            let total = min(3, max(0, earnedStars))
            guard !reduceMotion else { revealed = total; return }
            guard revealed < total else { return }
            do {
                try await Task.sleep(for: .milliseconds(175))
                for index in revealed..<total {
                    if index > 0 { try await Task.sleep(for: .milliseconds(155)) }
                    SFXEngine.shared.play(.star)
                    withAnimation(Motion.bounce) {
                        revealed = index + 1
                    }
                }
            } catch { return }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("获得 \(earnedStars) 颗星")
    }
}
