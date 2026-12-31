import SwiftUI

/// Adjacent controls stay fixed while a streak turns the bar gold.
struct StyledProgressBar: View {
    /// 0.0 ... 1.0
    let progress: Double
    var height: CGFloat = 16
    var fillColor: Color = DuoColors.primary
    var trackColor: Color = DuoColors.bgSofter
    var answerBeat: AnswerBeat? = nil
    var comboLevel: Int = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let clamped = CGFloat(min(1, max(0, progress)))
            let fillWidth = geo.size.width * clamped
            let beat = reduceMotion ? AnswerBeat.settled : answerBeat ?? .settled

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackColor)
                    .frame(height: height)

                Capsule()
                    .fill(comboLevel >= 3 ? DuoColors.bee : (fillColor == DuoColors.feather ? DuoColors.actionGreen : fillColor))
                    .frame(width: fillWidth, height: height)
                    .overlay(alignment: .top) {
                        Capsule()
                            .fill(.white.opacity(0.30))
                            .frame(height: height * 0.27)
                            .padding(.horizontal, 4)
                            .padding(.top, 2)
                    }
                    .overlay {
                        if answerBeat != nil && !reduceMotion {
                            GeometryReader { fill in
                                // Follow the animated fill, even on the first
                                // answer when the bar starts at zero width.
                                let band = max(24, fill.size.width * 0.45)
                                LinearGradient(
                                    colors: [.white.opacity(0), .white.opacity(0.64), .white.opacity(0)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                .frame(width: band)
                                .offset(x: (fill.size.width + band) * beat.travel - band)
                                .opacity(Double(beat.strength))
                            }
                            .allowsHitTesting(false)
                        }
                    }
                    .clipShape(Capsule())
            }
            .scaleEffect(x: 1, y: 1 + beat.emphasis(combo: comboLevel))
        }
        .frame(height: height)
        .animation(reduceMotion ? nil : answerBeat == nil ? Motion.reveal : Motion.showVerdict, value: progress)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("课程进度")
        .accessibilityValue("\(Int((min(1, max(0, progress)) * 100).rounded()))%")
    }
}
