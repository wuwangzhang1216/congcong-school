import SwiftUI
import WidgetKit

/// Shared by the Home Screen and the settings preview. The badge sits above
/// the ears and leaves the lower part of the tile free for the expression.
struct StreakPortrait: View {
    let moment: PandaWidgetMoment
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var rendering
    private var completed: Bool { moment.portraitState == .completed }

    var body: some View {
        GeometryReader { proxy in
            let edge = min(proxy.size.width, proxy.size.height)
            let unit = edge / 170
            let mood = moment.greeting.mood
            ZStack(alignment: .top) {
                sky
                panda(mood)
                    .scaledToFill()
                    .frame(width: edge * 0.97, height: edge * 0.97)
                    .clipShape(PandaOutline(mood: mood))
                    .offset(x: unit, y: unit * 42)
                HStack(spacing: 4 * unit) {
                    count(unit)
                    Spacer(minLength: 0)
                    if completed {
                        check(unit)
                    }
                }
                .padding(.top, 10 * unit)
                .padding(.horizontal, 13 * unit)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
            .clipped()
        }
    }

    @ViewBuilder private func panda(_ mood: PandaMood) -> some View {
        let image = Image(mood.imageName).resizable()
        if #available(iOS 18, *) {
            image.widgetAccentedRenderingMode(.fullColor)
        } else {
            image
        }
    }

    private var sky: some View {
        let values: (UInt32, UInt32)
        switch (moment.portraitState, scheme == .dark) {
        case (.newDay, false): values = (0x2DDFFD, 0x1173F5)
        case (.newDay, true): values = (0x16BEDF, 0x124AC3)
        case (.pending, false): values = (0xFFD951, 0xFF8524)
        case (.pending, true): values = (0xFFB835, 0xC85313)
        case (.urgent, false): values = (0xFF8B78, 0xDA3070)
        case (.urgent, true): values = (0xFB6660, 0x931955)
        case (.completed, false): values = (0x9CE936, 0x0DB766)
        case (.completed, true): values = (0x65C633, 0x007D69)
        }
        return LinearGradient(colors: [tint(values.0), tint(values.1)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private func count(_ u: CGFloat) -> some View {
        HStack(spacing: u) {
            ZStack {
                PortraitFlame()
                    .fill(LinearGradient(colors: [tint(0xFFC528), tint(0xFF5417)],
                                         startPoint: .top, endPoint: .bottom))
                PortraitFlame(core: true).fill(tint(0xFFF057))
            }
            .frame(width: 24 * u, height: 24 * u)

            Text(verbatim: String(moment.state.streak))
                .font(.system(size: 22 * u, weight: .black, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.54)
                .contentTransition(.numericText())
        }
        .foregroundStyle(rendering == .fullColor ? Color.white : Color.primary)
        .padding(.leading, 5 * u)
        .padding(.trailing, 10 * u)
        .frame(height: 30 * u)
        .background(Capsule().fill(rendering == .fullColor ? tint(0x102D47).opacity(0.93) : Color.primary.opacity(0.16)))
        .frame(maxWidth: 101 * u, alignment: .leading)
    }

    private func check(_ u: CGFloat) -> some View {
        ZStack {
            Circle().fill(.white)
            Circle().fill(LinearGradient(colors: [tint(0x73DB16), tint(0x37B000)],
                                         startPoint: .top, endPoint: .bottom))
                .padding(2.7 * u)
            Image(systemName: "checkmark")
                .font(.system(size: 16 * u, weight: .black, design: .rounded))
                .foregroundStyle(rendering == .fullColor ? Color.white : Color.primary)
        }
        .frame(width: 30 * u, height: 30 * u)
    }

    private func tint(_ rgb: UInt32) -> Color {
        Color(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255,
              blue: Double(rgb & 255) / 255)
    }
}

/// Same silhouette and yellow core as the in-app streak counter.
private struct PortraitFlame: Shape {
    var core = false
    func path(in rect: CGRect) -> Path {
        var p = Path()
        if core {
            p.move(to: CGPoint(x: 30, y: 25))
            p.addCurve(to: CGPoint(x: 30, y: 25), control1: CGPoint(x: 76, y: 64), control2: CGPoint(x: -5, y: 70))
        } else {
            p.move(to: CGPoint(x: 26, y: 2))
            p.addQuadCurve(to: CGPoint(x: 44, y: 22), control: CGPoint(x: 43, y: 10))
            p.addLine(to: CGPoint(x: 51, y: 15))
            p.addCurve(to: CGPoint(x: 33, y: 60), control1: CGPoint(x: 67, y: 44), control2: CGPoint(x: 51, y: 60))
            p.addCurve(to: CGPoint(x: 26, y: 2), control1: CGPoint(x: 0, y: 59), control2: CGPoint(x: 3, y: 34))
        }
        return p.applying(.init(scaleX: rect.width / 64, y: rect.height / 64))
    }
}

/// The eight square mood assets share a 384-unit outline. Clip only in this
/// widget so the settings icons and other widget families retain their blue sky.
private struct PandaOutline: Shape {
    let mood: PandaMood
    func path(in rect: CGRect) -> Path {
        var p = Path()
        func curve(_ x1: CGFloat,_ y1: CGFloat,_ x2: CGFloat,_ y2: CGFloat,_ x: CGFloat,_ y: CGFloat) {
            p.addCurve(to: .init(x: x, y: y), control1: .init(x: x1, y: y1), control2: .init(x: x2, y: y2))
        }
        p.move(to: .init(x: 56, y: 128))
        curve(16, 65, 102, -14, 155, 57)
        curve(160, 63, 161, 65, 164, 65)
        switch mood {
        case .happy, .longing:
            curve(169, 64, 177, 64, 183, 65)
            curve(166, 46, 174, 29, 194, 10)
            curve(199, 21, 209, 41, 202, 63)
            if mood == .happy {
                curve(218, 32, 248, 13, 286, 26)
                curve(268, 46, 262, 60, 230, 70)
            } else {
                curve(219, 43, 253, 50, 266, 88)
            }
        case .proud:
            curve(175, 64, 178, 64, 184, 65)
            curve(163, 49, 166, 26, 176, 8)
            curve(194, 21, 198, 36, 201, 58)
            curve(210, 34, 224, 26, 245, 18)
            curve(246, 38, 239, 57, 220, 70)
        case .excited, .pout:
            curve(173, 64, 178, 64, 184, 65)
            curve(165, 53, 155, 28, 167, 5)
            curve(194, 15, 208, 36, 205, 60)
            curve(212, 35, 229, 18, mood == .excited ? 274 : 261, 10)
            curve(259, 49, 246, 59, 226, 70)
        case .sad:
            curve(179, 39, 199, 38, 203, 62)
            curve(216, 42, 254, 56, 263, 87)
        case .tired:
            curve(178, 58, 192, 56, 197, 51)
            curve(211, 45, 215, 60, 225, 70)
        case .sleeping:
            curve(218, 65, 200, 53, 224, 70)
        }
        if mood == .longing || mood == .sad {
            p.addLine(to: CGPoint(x: 267, y: 90))
        } else {
            curve(232, 72, 250, 78, 267, 90)
        }
        curve(290, 53, 351, 61, 365, 111)
        curve(378, 150, 351, 184, 326, 191)
        curve(335, 239, 321, 276, 296, 296)
        curve(335, 302, 352, 342, 344, 384)
        p.addLine(to: .init(x: 35, y: 384))
        curve(24, 345, 40, 316, 66, 298)
        curve(61, 283, 61, 276, 64, 270)
        curve(22, 229, 22, 179, 56, 128)
        p.closeSubpath()
        return p.applying(.init(scaleX: rect.width / 384, y: rect.height / 384))
    }
}
