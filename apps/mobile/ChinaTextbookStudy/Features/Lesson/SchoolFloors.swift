import SwiftUI

/// Lay floors out in physical order while retaining their original choice keys.
struct SchoolFloors: View {
    let question: Question
    let answer: String
    let checked: Bool
    let onChange: (String) -> Void
    @Environment(\.compactMathTools) private var compact
    @Environment(\.accessibilityReduceMotion) private var reduced

    static func matches(_ question: Question) -> Bool {
        question.type == .choice && question.options.count == 4 &&
        Set(question.options) == Set(["第1层", "第2层", "第3层", "第4层"])
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach((1...4).reversed(), id: \.self) { floor in
                if let i = question.options.firstIndex(of: "第\(floor)层") {
                    row(floor: floor, index: i)
                }
            }
        }
        .padding(.top, 88).padding(.bottom, 28)
        .background { Campus() }
        .clipShape(.rect(cornerRadius: 26))
        .frame(maxWidth: 500)
    }

    private func row(floor: Int, index: Int) -> some View {
        let letter = String(UnicodeScalar(65 + index)!)
        let selected = answer == letter
        let right = checked && Grade.correctChoiceLetter(question: question) == letter
        let active = selected || right
        // White labels need a dark face even in night mode.
        let color = right ? Color(hex: 0x10703B) : checked ? Color(hex: 0xAB252E) : Color(hex: 0x096992)
        return Button {
            guard !checked else { return }
            withAnimation(reduced ? nil : Motion.press) { onChange(letter) }
            HapticEngine.shared.tap()
            SFXEngine.shared.play(.tap)
            AudioPlayer.shared.playOption(question, index: index)
        } label: {
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { pane in
                    let door = floor == 1 && pane == 1
                    RoundedRectangle(cornerRadius: 5)
                        .fill(active ? Color(hex: 0xFFCD36) : Color(hex: 0x71D6FA))
                        .overlay {
                            HStack(spacing: 0) {
                                Color.white.opacity(0.22)
                                Color.white.frame(width: 3)
                                Color.clear
                            }.clipShape(.rect(cornerRadius: 5))
                        }
                        .overlay(alignment: .top) { Capsule().fill(.white.opacity(0.78)).frame(height: 3).padding(4) }
                        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.white, lineWidth: 2.5) }
                        .shadow(color: .black.opacity(0.12), radius: 0, y: 2)
                        .frame(height: door ? 39 : 29)
                        .offset(y: door ? 5 : 0)
                }
                HStack(spacing: 2) {
                    Image(systemName: right ? "checkmark" : "xmark")
                        .font(.caption.bold()).frame(width: 14)
                        .opacity(checked && active ? 1 : 0)
                        .accessibilityHidden(true)
                    Text("第\(floor)层").duoFont(.subhead, weight: .heavy)
                }
                .foregroundStyle(active ? .white : Color(hex: 0x934C19))
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 4)
                .frame(minWidth: 68, minHeight: 35)
                .background(active ? color : .white, in: .rect(cornerRadius: 11))
                .shadow(color: .black.opacity(0.13), radius: 0, y: 3)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: compact ? 46 : 55)
            .background(active ? color.opacity(0.89) : Color(hex: 0xFFDA88))
            .overlay(alignment: .bottom) {
                Capsule().fill(active ? color : Color(hex: 0xF3A853)).frame(height: 6).padding(.horizontal, -4)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(StudyPressStyle())
        .padding(.horizontal, 56)
        .disabled(checked)
        .accessibilityIdentifier("answer-option-\(letter)")
        .accessibilityLabel(question.options[index])
        .accessibilityValue(right ? "正确答案" : selected && checked ? "答错了" : selected ? "已选择" : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct Campus: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height, cx = w / 2
            func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ tint: UInt32, _ r: CGFloat = 8) {
                let rect = CGRect(x: x, y: y, width: width, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: r), with: .color(Color(hex: tint)))
            }
            func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ tint: UInt32) {
                box(x - r, y - r, r * 2, r * 2, tint, r)
            }
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [Color(hex: 0xB7EBFF), Color(hex: 0xF1FCFF)]),
                startPoint: .zero, endPoint: .init(x: 0, y: h)))
            disc(46, 45, 30, 0xFFF2AC)
            disc(46, 45, 23, 0xFFCB30)
            for (x, y) in [(CGFloat(11), CGFloat(64)), (w - 75, 36)] {
                disc(x + 24, y, 13, 0xFFFFFF)
                disc(x + 40, y - 6, 18, 0xFFFFFF)
                box(x, y - 4, 76, 18, 0xFFFFFF, 9)
            }
            box(-10, h - 51, w + 20, 56, 0xA4E77C, 26)
            box(-10, h - 25, w + 20, 38, 0x76D461, 20)
            for x in [CGFloat(27), w - 27] {
                let y = h - (x < cx ? 152 : 182)
                box(x - 5, y + 45, 10, h - y - 80, 0xA87142)
                box(x - 22, y, 44, 92, 0x36BA7D, 22)
                box(x - 20, y, 34, 80, 0x62D98C, 17)
                box(x - 12, y + 13, 8, 22, 0xA3F3A3, 4)
                for dx in [-15, 0, 16] {
                    disc(x + CGFloat(dx), h - 34, dx == 0 ? 20 : 13, 0x48BB68)
                    disc(x + CGFloat(dx), h - (dx == 0 ? 42 : 32), 4, 0xFFF394)
                }
            }
            box(48, h - 28, w - 96, 9, 0x559E64)
            box(42, 71, w - 84, 21, 0xCF4653)
            box(42, 67, w - 84, 18, 0xFF6860)
            box(51, 70, w - 102, 4, 0xFF9880)
            disc(cx, 56, 29, 0xE7484F)
            disc(cx, 54, 28, 0xFF6860)
            disc(cx, 54, 21, 0xFFFDF5)
            box(cx - 2, 40, 4, 16, 0x364966, 2)
            box(cx - 2, 52, 14, 4, 0x364966, 2)
            disc(cx, 54, 3, 0x364966)
        }
        .accessibilityHidden(true)
    }
}
