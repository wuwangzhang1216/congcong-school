import SwiftUI

/// Small, optically aligned illustrations. Each uses a 64 pt canvas, a cool
/// underside and a highlight on the upper left. Text alternatives live on
/// the control or metric that owns the illustration.
struct StudyIcon: View {
    enum Kind {
        case home, trophy, book, shop, profile, flame, gem, heart, bolt, star, shield, chest
    }

    let kind: Kind
    let size: CGFloat

    init(_ kind: Kind, size: CGFloat = 32) {
        self.kind = kind
        self.size = size
    }

    var body: some View {
        Canvas { context, dimensions in
            context.scaleBy(x: dimensions.width / 64, y: dimensions.height / 64)
            draw(in: context)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func draw(in ctx: GraphicsContext) {
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
            Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r)
        }
        func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h))
        }
        func polygon(_ p: [(CGFloat, CGFloat)]) -> Path {
            var path = Path()
            path.addLines(p.map { CGPoint(x: $0.0, y: $0.1) })
            path.closeSubpath()
            return path
        }
        func fill(_ shape: Path, _ color: UInt32, alpha: Double = 1) {
            ctx.fill(shape, with: .color(Color(hex: color, opacity: alpha)))
        }
        func line(_ shape: Path, _ color: UInt32, _ width: CGFloat) {
            ctx.stroke(shape, with: .color(Color(hex: color)),
                       style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
        func bevel(_ shape: Path, _ top: UInt32, _ face: UInt32, _ base: UInt32, depth: CGFloat = 3) {
            let rect = shape.boundingRect
            fill(shape.offsetBy(dx: 0, dy: depth), base)
            ctx.fill(shape, with: .linearGradient(Gradient(colors: [Color(hex: top), Color(hex: face)]),
                                                   startPoint: CGPoint(x: rect.midX, y: rect.minY),
                                                   endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
        }
        func star(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> Path {
            var points = [(CGFloat, CGFloat)]()
            for i in 0..<10 {
                let angle = CGFloat(i) * .pi / 5
                let r = i.isMultiple(of: 2) ? radius : radius * 0.54
                points.append((x + r * sin(angle), y - r * cos(angle)))
            }
            return polygon(points)
        }
        let ivory: UInt32 = 0xFFFBDB
        let ink: UInt32 = 0x233650
        switch kind {
        case .home:
            bevel(box(10, 22, 44, 34, 8), 0xFFEE99, 0xFFBA36, 0xE48A25)
            fill(box(24, 34, 16, 23, 7), 0xAB5936)
            fill(box(25, 38, 15, 19, 6), 0xD87740)
            fill(oval(34, 46, 4, 4), ivory)
            var roof = Path()
            roof.addLines([CGPoint(x: 7, y: 29), CGPoint(x: 32, y: 10), CGPoint(x: 57, y: 29)])
            line(roof.offsetBy(dx: 0, dy: 4), 0x118842, 12)
            line(roof, 0x4ED54C, 12)
            line(roof.offsetBy(dx: 0, dy: -3), 0x9AF663, 4)
            fill(oval(28, 22, 8, 8), ivory)
        case .trophy:
            line(box(6, 13, 52, 21, 10), 0xF29B13, 7)
            bevel(box(26, 35, 12, 17, 4), 0xEA8709, 0xFFDD38, 0xE99711)
            bevel(box(14, 5, 36, 37, 17), 0xFFE75A, 0xFFB111, 0xEE8D00)
            bevel(box(12, 5, 40, 10, 5), 0xFFF17C, 0xFFCD1D, 0xF6A90B, depth: 2)
            fill(star(32, 26, 11), 0xE78D0A)
            fill(star(32, 24, 11), ivory)
            bevel(box(16, 48, 32, 10, 4), 0x875344, 0x693749, 0x48283C)
            fill(box(25, 50, 14, 6, 2), 0xFFC533)
            fill(box(16, 7, 13, 3, 2), 0xFFFFFF)
        case .book:
            bevel(box(8, 5, 48, 52, 9), 0xFF9A62, 0xFF5651, 0xC73945)
            fill(box(13, 44, 44, 10, 5), 0xFFF7DC)
            fill(box(15, 48, 42, 2, 1), 0xF6C48F)
            fill(box(14, 9, 4, 31, 2), 0xFFC487)
            fill(box(24, 14, 24, 13, 4), ivory)
            fill(box(29, 19, 14, 3, 2), 0xF28456)
            fill(polygon([(38, 45), (48, 45), (48, 62), (43, 58), (38, 62)]), 0x22B6E8)
        case .shop:
            bevel(box(8, 20, 48, 36, 7), 0x9C71FF, 0x735AE8, 0x5145B1)
            fill(box(16, 34, 12, 13, 3), 0xBFF5FA)
            fill(box(35, 34, 13, 22, 4), 0x433999)
            fill(oval(38, 44, 4, 4), 0xFFE320)
            for i in 0..<5 {
                let x = 2 + CGFloat(i)*12
                let top = 10 + CGFloat(i)*8.8
                let awning = polygon([(top, 7), (top + 9, 7), (x + 12, 23), (x, 23)])
                let light = i % 2 == 1
                fill(awning, light ? ivory : 0xFF6D93)
                bevel(box(x, 17, 12, 10, 5), light ? ivory : 0xFF769E,
                      light ? 0xFFDC95 : 0xFF4970, light ? 0xE8AC67 : 0xBC336C)
            }
            fill(box(10, 5, 44, 5, 3), 0xFFA1B7)
        case .profile:
            bevel(oval(3, 2, 58, 57), 0x75EBFF, 0x1BA9F1, 0x1285CD)
            fill(oval(11, 11, 17, 18), ink)
            fill(oval(36, 11, 17, 18), ink)
            bevel(oval(8, 15, 48, 38), 0xFFFFFF, 0xF3FAFF, 0xBADDEE, depth: 2)
            for x: CGFloat in [15, 35] {
                fill(oval(x, 25, 14, 17), ink)
                fill(oval(x + 5, 28, 5, 5), 0xFFFFFF)
            }
            fill(oval(29, 36, 6, 4), ink)
            fill(oval(28, 42, 8, 5), 0xF8878D)
        case .gem:
            let stone = polygon([(4, 23), (16, 8), (48, 8), (60, 23), (32, 55)])
            line(stone.offsetBy(dx: 0, dy: 3), 0x0879C7, 5)
            line(stone, 0x19B8F4, 5)
            fill(stone, 0x1AC3FF)
            fill(polygon([(4, 23), (60, 23), (32, 55)]), 0x098EE3)
            fill(polygon([(18, 23), (46, 23), (32, 55)]), 0x33CCFF)
            fill(polygon([(4, 23), (16, 8), (32, 8), (19, 23)]), 0x87F7FF)
            fill(polygon([(32, 8), (46, 23), (18, 23)]), 0xC3FEFF)
            fill(polygon([(32, 8), (48, 8), (60, 23), (46, 23)]), 0x49DDFF)
        case .heart:
            var heart = Path()
            heart.move(to: CGPoint(x: 32, y: 55))
            heart.addCurve(to: CGPoint(x: 32, y: 14), control1: CGPoint(x: -21, y: 24), control2: CGPoint(x: 14, y: -8))
            heart.addCurve(to: CGPoint(x: 32, y: 55), control1: CGPoint(x: 50, y: -8), control2: CGPoint(x: 85, y: 24))
            bevel(heart, 0xFF697F, 0xFF304D, 0xCD2340, depth: 4)
            fill(oval(12, 14, 12, 7), 0xFFB7BE)
        case .flame:
            var p = Path()
            p.move(to: CGPoint(x: 26, y: 2))
            p.addQuadCurve(to: CGPoint(x: 44, y: 22), control: CGPoint(x: 43, y: 10))
            p.addLine(to: CGPoint(x: 51, y: 15))
            p.addCurve(to: CGPoint(x: 33, y: 59), control1: CGPoint(x: 67, y: 44), control2: CGPoint(x: 51, y: 59))
            p.addCurve(to: CGPoint(x: 26, y: 2), control1: CGPoint(x: 0, y: 59), control2: CGPoint(x: 3, y: 34))
            bevel(p, 0xFFB31C, 0xFF591B, 0xE84C17)
            var core = Path()
            core.move(to: CGPoint(x: 30, y: 25))
            core.addCurve(to: CGPoint(x: 30, y: 25), control1: CGPoint(x: 76, y: 64), control2: CGPoint(x: -5, y: 70))
            fill(core, 0xFFEB49)
        case .bolt, .star:
            let p = kind == .star ? star(32, 32, 29) :
                polygon([(37, 4), (10, 35), (28, 35), (24, 57), (55, 23), (35, 23)])
            line(p.offsetBy(dx: 0, dy: 3), 0xEC930A, 6)
            line(p, 0xFFCA0D, 6)
            bevel(p, 0xFFEE56, 0xFFBA0A, 0xFFB80F, depth: 1)
            fill(oval(26, 17, 7, 6), ivory)
        case .shield:
            let shield = polygon([(32, 4), (56, 11), (53, 39), (45, 50), (32, 58), (19, 50), (11, 39), (8, 11)])
            line(shield, 0x1382D5, 6)
            bevel(shield, 0xA3F4FF, 0x1CAFFA, 0x0C75C6)
            fill(polygon([(32, 8), (51, 14), (48, 38), (41, 47), (32, 52)]), 0x248BEE)
            fill(star(32, 29, 15), ivory)
        case .chest:
            bevel(box(4, 10, 56, 45, 11), 0xFFBD35, 0xEC6425, 0xBB4A15)
            fill(box(12, 11, 7, 43, 2), 0xFFE67F)
            fill(box(45, 11, 7, 43, 2), 0xFFE67F)
            bevel(box(3, 26, 58, 6, 3), 0xFFEA73, 0xFFC531, 0xBB5013)
            bevel(box(23, 22, 18, 19, 6), 0xFFF385, 0xFFCB17, 0xCB6911)
            fill(oval(29, 27, 6, 9), 0x9E521B)
        }
    }
}

/// Enamel medal used by the achievement wall and the weekly standings.
struct StudyMedal: View {
    let color: Color
    let size: CGFloat
    var icon: StudyIcon.Kind? = nil
    var rank: Int? = nil
    var earned = true

    var body: some View {
        ZStack(alignment: .top) {
            Canvas { ctx, frame in
                ctx.scaleBy(x: frame.width / 80, y: frame.height / 88)
                let edge = DuoColors.darken(color, by: 0.28)
                for side in [-1.0, 1.0] {
                    var ribbon = Path()
                    ribbon.addLines([(6,43), (26,49), (29,85), (17,77), (5,83)].map { x, y in
                        CGPoint(x: 40 + side * CGFloat(x), y: CGFloat(y))
                    })
                    ribbon.closeSubpath()
                    ctx.fill(ribbon, with: .linearGradient(Gradient(colors: [edge, color]),
                              startPoint: CGPoint(x: 40, y: 51), endPoint: CGPoint(x: 40, y: 83)))
                }
                func disk(_ r: CGFloat, _ y: CGFloat) -> Path {
                    Path(ellipseIn: CGRect(x: 40-r, y: y-r, width: 2*r, height: 2*r))
                }
                ctx.fill(disk(36,40), with: .color(edge))
                ctx.fill(disk(36,36), with: .linearGradient(Gradient(colors: [color,edge]),
                         startPoint: CGPoint(x: 30, y: 30), endPoint: CGPoint(x: 80, y: 96)))
                ctx.fill(disk(30,36), with: .color(.white.opacity(0.7)))
                ctx.stroke(disk(30,36), with: .color(.white.opacity(0.85)), lineWidth: 2)
                var glint = Path()
                glint.addArc(center: CGPoint(x: 40,y: 36), radius: 33, startAngle: .degrees(203), endAngle: .degrees(269), clockwise: false)
                ctx.stroke(glint, with: .color(.white.opacity(0.6)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
            if let icon {
                StudyIcon(icon, size: size * 0.59).frame(height: size * 0.9)
            } else if let rank {
                Text(String(rank)).font(.system(size: size * 0.52, weight: .black, design: .rounded))
                    .foregroundStyle(Color(hex: 0x293F5D)).frame(height: size * 0.9)
            }
        }
        .frame(width: size, height: size * 1.1)
        .saturation(earned ? 1 : 0.18).opacity(earned ? 1 : 0.66)
        .accessibilityHidden(true)
    }
}

/// The tab bar has its own flat silhouettes. Keep the visual center stable
/// when switching tabs and let the button supply the name and unread state.
struct RouteTabGlyph: View {
    let tab: AppTab

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 34, y: size.height / 34)
            // Align the roof peak and chest rails to the pixel grid.
            switch tab {
            case .learn: context.translateBy(x: 0, y: -1.0 / 3.0)
            case .quests: context.translateBy(x: -1.0 / 3.0, y: 1.0 / 3.0)
            default: break
            }
            draw(in: context)
        }
        .accessibilityHidden(true)
    }

    private func draw(in ctx: GraphicsContext) {
        func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> Path {
            Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: radius)
        }
        func oval(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: x, y: y, width: width, height: height))
        }
        func fill(_ path: Path, _ hex: UInt32) {
            ctx.fill(path, with: .color(Color(hex: hex)))
        }
        func line(_ points: [CGPoint], _ hex: UInt32, _ width: CGFloat) {
            var p = Path()
            p.addLines(points)
            ctx.stroke(p, with: .color(Color(hex: hex)),
                       style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }

        switch tab {
        case .learn:
            let house = Path { p in
                p.move(to: CGPoint(x: 17, y: 5))
                p.addLine(to: CGPoint(x: 29, y: 13))
                p.addLine(to: CGPoint(x: 26.6, y: 25.7))
                p.addQuadCurve(to: CGPoint(x: 22, y: 29.8), control: CGPoint(x: 26, y: 29.8))
                p.addLine(to: CGPoint(x: 12, y: 29.8))
                p.addQuadCurve(to: CGPoint(x: 7.4, y: 25.7), control: CGPoint(x: 8, y: 29.8))
                p.addLine(to: CGPoint(x: 5, y: 13))
                p.closeSubpath()
            }
            fill(house, 0xFFC500)
            line([.init(x: 3.5, y: 14.4), .init(x: 17, y: 5.1), .init(x: 30.5, y: 14.4)], 0xFF3141, 5)
            fill(oval(13, 12.8, 8, 8), 0xB75119)
            fill(box(13.5, 23.6, 7, 2.8, 1.4), 0xE98300)

        case .quests:
            let gold: UInt32 = 0xFFC500
            let wood: UInt32 = 0xB75119
            fill(box(4.5, 6.5, 25, 21.5, 3), wood)
            fill(box(4, 15.2, 26, 4.5, 1), gold)
            for x: CGFloat in [4, 25] {
                fill(box(x, 5, 5, 24, 1.4), gold)
            }
            fill(box(11.5, 11.8, 11, 11.4, 3), gold)
            fill(oval(14.5, 14.2, 5, 5), wood)
            fill(box(15.6, 17, 2.8, 3.8, 0.8), wood)

        case .league:
            let bowl = Path { p in
                p.move(to: CGPoint(x: 7, y: 8))
                p.addCurve(to: CGPoint(x: 16.5, y: 6), control1: CGPoint(x: 7, y: 1.5),
                           control2: CGPoint(x: 13, y: 6))
                p.addCurve(to: CGPoint(x: 26, y: 8), control1: CGPoint(x: 20, y: 6),
                           control2: CGPoint(x: 26, y: 1.5))
                p.addCurve(to: CGPoint(x: 16.5, y: 25), control1: CGPoint(x: 26, y: 19),
                           control2: CGPoint(x: 21.5, y: 25))
                p.addCurve(to: CGPoint(x: 7, y: 8), control1: CGPoint(x: 11.5, y: 25),
                           control2: CGPoint(x: 7, y: 19))
            }
            fill(box(13.6, 22, 5.8, 6, 1), 0xBC6F28)
            fill(box(9.6, 26.6, 13.8, 3.4, 1.7), 0x8D4A01)
            fill(oval(3.4, 10.9, 26.8, 11.9), 0xBC6F28)
            fill(bowl, 0xBC6F28)

            // Knock out the gap so the current selection color shows through.
            let tip = CGPoint(x: 26, y: 21.3)
            let arrow = Path { p in
                p.addLines([.init(x: 21.8, y: 26.2), tip, .init(x: 30.2, y: 26.2)])
                p.closeSubpath()
                p.move(to: tip)
                p.addLine(to: CGPoint(x: 26, y: 29.3))
            }
            var cutout = ctx
            cutout.blendMode = .destinationOut
            cutout.stroke(arrow, with: .color(.white), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            fill(arrow, 0x58A700)
            ctx.stroke(arrow, with: .color(Color(hex: 0x58A700)),
                       style: StrokeStyle(lineWidth: 3.6, lineCap: .round, lineJoin: .round))

        case .review:
            fill(box(3.5, 4, 27, 26, 5.5), 0xE34A9E)
            fill(box(6.2, 22.5, 23, 5, 2.5), 0xFFF2F9)
            fill(box(3.5, 4, 27, 20.5, 5.5), 0xFF78CC)
            fill(box(3.5, 12, 6, 12, 2.5), 0xFF78CC)
            line([.init(x: 10.6, y: 14), .init(x: 15, y: 18.4), .init(x: 23.5, y: 9.9)], 0xFFF2F9, 4.4)

        case .shop:
            fill(box(5, 12, 24, 18, 4), 0x8461FF)
            fill(box(8, 19, 7, 7, 2), 0xDDF4FF)
            fill(box(18, 19, 7, 11, 2.5), 0x542AC5)
            fill(box(18, 26, 7, 4, 0), 0x542AC5)
            let canopy = Path { p in
                p.move(to: CGPoint(x: 2.2, y: 12))
                p.addLine(to: CGPoint(x: 5.7, y: 6))
                p.addQuadCurve(to: CGPoint(x: 9, y: 4), control: CGPoint(x: 6.8, y: 4))
                p.addLine(to: CGPoint(x: 25, y: 4))
                p.addQuadCurve(to: CGPoint(x: 28.3, y: 6), control: CGPoint(x: 27.2, y: 4))
                p.addLine(to: CGPoint(x: 31.8, y: 12))
                p.closeSubpath()
            }
            fill(canopy, 0x1CB0F6)
            for x: CGFloat in [2, 22] {
                fill(box(x, 9.4, 10, 8, 4), 0x1CB0F6)
            }
            fill(box(12, 4, 10, 13.5, 4), 0x18E3BA)
            fill(box(12, 4, 10, 5, 0), 0x18E3BA)

        case .profile:
            let blue: UInt32 = 0xDB7DFF
            let navy: UInt32 = 0x4B3798
            fill(oval(2.5, 4.5, 10.5, 11), blue)
            fill(oval(21, 4.5, 10.5, 11), blue)
            fill(oval(2.5, 6.2, 29, 24.6), blue)
            fill(oval(5.5, 9.5, 23, 18.6), 0xFFFFFF)
            for x: CGFloat in [8, 18.6] {
                fill(oval(x, 14.2, 7.4, 8.4), navy)
                fill(oval(x + 2, 15.4, 2.7, 2.7), 0xFFFFFF)
            }
            fill(oval(15.3, 20.1, 3.4, 2.5), navy)
            fill(oval(15, 23.4, 4, 2.8), 0xFF6886)
        }
    }
}
