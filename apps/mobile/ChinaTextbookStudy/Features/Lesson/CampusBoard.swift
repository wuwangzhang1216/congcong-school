import SwiftUI

/// The tappable drawing and its accessibility tree use the same layout.
/// The desk marks represent the learner's own count, not a hint from Grade.
struct CampusBoard: View {
    let scene: CampusScene
    let locked: Bool
    let deskHeight: CGFloat
    @State private var order: [Int] = []
    @State private var raised = false
    @Environment(\.compactMathTools) private var compact
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if scene == .desks {
                GeometryReader { proxy in
                    let w = proxy.size.width
                    let h = proxy.size.height
                    ZStack {
                        ClassroomWall(night: scheme == .dark)
                            .accessibilityHidden(true)
                        ForEach(0..<3, id: \.self) { i in
                            let length = min(w * 0.30, h * 0.48) * (i == 2 ? 1.1 : 1)
                            desk(i)
                                .frame(width: length, height: length * 0.78)
                                .position(x: w * [0.28, 0.72, 0.50][i], y: h * (i == 2 ? 0.765 : 0.435))
                        }
                    }
                }
                .frame(height: deskHeight)
                .clipShape(.rect(cornerRadius: Radius.large))
            } else {
                HStack(spacing: 8) {
                    ForEach(0..<4, id: \.self) { i in
                        let icon = ["circle.fill", "triangle.fill", "star.fill", "square.fill"][i]
                        VStack(alignment: .leading, spacing: -1) {
                            Circle().fill(DuoColors.inkMuted).frame(width: 9, height: 9).offset(x: -2)
                            Image(systemName: icon)
                                .font(.system(size: compact ? 22 : 26, weight: .heavy))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: compact ? 50 : 68)
                                .background([Color(hex: 0x1598D7), Color(hex: 0x8956DB), Color(hex: 0x16A568), Color(hex: 0xF07144)][i], in: Pennant())
                                .padding(.leading, 3)
                                .overlay(alignment: .leading) {
                                    Capsule().fill(DuoColors.inkMuted).frame(width: 5).padding(.bottom, -20)
                                }
                                .padding(.bottom, 20)
                        }
                        .frame(maxWidth: 79, alignment: .leading)
                        .background(alignment: .bottomLeading) {
                            Ellipse().fill(.black.opacity(0.10))
                                .frame(width: 29, height: 7).offset(x: -9, y: 3)
                        }
                        .scaleEffect(x: 1, y: reduced || raised ? 1 : 0.88, anchor: .bottom)
                        .animation(reduced ? nil : Motion.reveal.delay(Double(i) * 0.046), value: raised)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(["圆形旗","三角旗","星星旗","方形旗"][i])
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, compact ? 16 : 36)
                .frame(maxWidth: .infinity)
                .background { Schoolyard(night: scheme == .dark, grass: compact ? 26 : 50) }
                .clipShape(.rect(cornerRadius: Radius.large))
                .onAppear { raised = true }
            }
        }
        .frame(maxWidth: 480)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("campus-board")
    }

    private func desk(_ i: Int) -> some View {
        let n = order.firstIndex(of: i)
        return Button {
            HapticEngine.shared.tap()
            SFXEngine.shared.play(n == nil ? .place : .remove, pitchStep: order.count)
            withAnimation(reduced ? nil : Motion.press) {
                if let n { order.remove(at: n) } else { order.append(i) }
            }
        } label: {
            DeskDrawing(marked: n != nil)
                .overlay(alignment: .topTrailing) {
                    if let n {
                        Text("\(n + 1)")
                            .font(.system(size: 19, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white).frame(width: 32, height: 32)
                            .contentTransition(reduced ? .identity : .numericText())
                            .background(DuoColors.humpback, in: Circle())
                            .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                            .offset(x: 5, y: -6)
                            .transition(reduced ? .identity : .scale(scale: 0.55).combined(with: .opacity))
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(StudyPressStyle())
        .accessibilityLabel(["前排左边的课桌","前排右边的课桌","后排的课桌"][i])
        .accessibilityValue(n.map { "数到第 \($0+1) 张" } ?? "还没数")
        .accessibilityHint(locked ? "" : n == nil ? "点一下标记，再选择下方的答案" : "再点一次取消标记")
        .accessibilityAddTraits(n == nil ? [] : .isSelected)
        .accessibilityIdentifier("campus-desk-\(i)")
        .disabled(locked)
    }
}

private struct Schoolyard: View {
    let night: Bool
    let grass: CGFloat

    var body: some View {
        Canvas { context, size in
            let width = size.width
            let ground = size.height - grass
            let sky = Color(hex: night ? 0x263F56 : 0xE5F7FF)
            let cloud = Color.white.opacity(night ? 0.16 : 0.95)
            let lawn = Color(hex: night ? 0x265446 : 0xCEF3B1)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(sky))
            for x: CGFloat in [0.23, 0.79] {
                let y: CGFloat = x < 0.5 ? 16 : 7
                let band = CGRect(x: width * x - 29, y: y, width: 60, height: 9)
                context.fill(Path(roundedRect: band, cornerRadius: 5), with: .color(cloud))
                context.fill(Path(ellipseIn: CGRect(x: width * x - 12, y: y - 8, width: 22, height: 17)),
                             with: .color(cloud))
            }
            context.fill(Path(CGRect(x: 0, y: ground, width: width, height: grass)), with: .color(lawn))
            for x: CGFloat in [0.13, 0.42, 0.76, 0.90] {
                let mark = CGRect(x: width * x, y: ground + grass * 0.72, width: 16, height: 4)
                context.fill(Path(roundedRect: mark, cornerRadius: 2), with: .color(.white.opacity(0.45)))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct Pennant: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: .zero)
        p.addLine(to: CGPoint(x: rect.maxX, y: 0))
        p.addLine(to: CGPoint(x: rect.maxX * 0.82, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: 0, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

private struct ClassroomWall: View {
    let night: Bool
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat, _ hex: UInt32) {
                ctx.fill(Path(roundedRect: CGRect(x: x*w, y: y*h, width: width*w, height: height*h), cornerRadius: radius), with: .color(Color(hex: hex)))
            }
            box(0,0,1,1,0,night ? 0x28424A : 0xDDF5F1)
            box(0,0.47,1,0.53,0,night ? 0x35474C : 0xFFF1CF)
            box(0,0.44,1,0.04,0,night ? 0x48646A : 0xB3DDD9)
            box(0.29,-0.15,0.42,0.38,6,0xD79C57)
            box(0.303,-0.15,0.394,0.357,5,0x26837B)
            box(0.275,0.206,0.45,0.031,3,0xF4C579)
            box(0.59,0.181,0.043,0.025,2,0xFFFFFF)
            for x: CGFloat in [0.043,0.795] {
                box(x,-0.06,0.162,0.34,5,night ? 0x8AB7CC : 0xFFFFFF)
                box(x+0.012,-0.06,0.138,0.31,3,night ? 0x33749C : 0xA4DFFB)
                box(x+0.075,0,0.012,0.27,1,night ? 0x8AB7CC : 0xFFFFFF)
                box(x,0.089,0.16,0.021,1,night ? 0x8AB7CC : 0xFFFFFF)
            }
        }
    }
}

struct DeskDrawing: View {
    let marked: Bool
    var body: some View {
        Canvas { ctx, size in
            ctx.scaleBy(x: size.width / 100, y: size.height / 78)
            func box(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,_ r: CGFloat,_ hex: UInt32) {
                ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r), with: .color(Color(hex: hex)))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: 1,y: 62,width: 98,height: 15)), with: .color(.black.opacity(0.1)))
            for x: CGFloat in [17,74] { box(x,25,9,36,4,0x375671) }
            for x: CGFloat in [9,81] {
                box(x,27,10,44,4,0x4E7B9C)
                box(x-1,65,12,7,3,0x294865)
            }
            // Counted desks are blue like a selected option. Green belongs
            // to the verdict, even when a child has only counted one desk.
            box(9,23,82,28,6,marked ? 0x167AAC : 0xD6732A)
            box(10,25,80,22,4,marked ? 0x4CB9EB : 0xF69B38)
            box(25,31,50,9,4,marked ? 0x116B9D : 0xAB542A)
            box(29,36,26,4,2,0xF7F9F1)
            box(0,14,100,14,6,marked ? 0x1283BD : 0xBC6220)
            var top = Path()
            top.move(to: CGPoint(x: 1, y: 15))
            top.addLine(to: CGPoint(x: 10,y: 3))
            top.addQuadCurve(to: CGPoint(x: 17,y: 0),control: CGPoint(x: 12,y: 0))
            top.addLine(to: CGPoint(x: 83,y: 0))
            top.addQuadCurve(to: CGPoint(x: 90,y: 3),control: CGPoint(x: 88,y: 0))
            top.addLine(to: CGPoint(x: 99,y: 15))
            top.closeSubpath()
            let face: UInt32 = marked ? 0x8CDFFF : 0xFFD26A
            ctx.fill(top, with: .color(Color(hex: face)))
            box(0,12,100,11,5,face)
            box(8,15,35,3,1.5,marked ? 0xDBF7FF : 0xFFE7A9)
        }.allowsHitTesting(false)
    }
}
