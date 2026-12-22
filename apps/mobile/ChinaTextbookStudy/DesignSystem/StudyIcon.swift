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
