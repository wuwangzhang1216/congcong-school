import PencilKit
import SceneKit
import SwiftUI

/// Temporary manipulatives. Nothing on this desk is submitted as an answer.
struct StudyDesk: View {
    let math: Bool
    @State private var page = 0
    @Binding var ink: PKDrawing
    @State private var cursor = 5
    @State private var pieces = 4
    @State private var shaded = 1
    @State private var blocks = [CGPoint(x: 0.25, y: 0.4), CGPoint(x: 0.42, y: 0.4)]
    @State private var shape = 0
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Namespace private var tabHighlight
    private let tools = ["草稿", "积木", "数轴", "分数", "立体"]
    private let toolSymbols = ["pencil.line", "square.stack.3d.up.fill", "ruler", "chart.pie.fill", "cube.fill"]
    private let solids = ["长方体", "正方体", "圆柱", "球"]

    var body: some View {
        VStack(spacing: 10) {
            if math {
                // Show all five tools without a discovery swipe at default size.
                ViewThatFits(in: .horizontal) {
                    toolTabs
                    ScrollView(.horizontal, showsIndicators: false) { toolTabs }
                }
            }
            Group {
                switch page {
                case 1: bricks
                case 2: numberLine
                case 3: fraction
                case 4: solid
                default: writing
                }
            }.padding(12).frame(maxWidth: .infinity)
                .background(DuoColors.surface, in: .rect(cornerRadius: 16))
                .overlay {
                    RoundedRectangle(cornerRadius: 16).strokeBorder(DuoColors.border, lineWidth: 2).allowsHitTesting(
                        false)
                }
        }
    }

    private var toolTabs: some View {
        HStack(spacing: 4) {
            ForEach(tools.indices, id: \.self) { i in
                Button {
                    guard page != i else { return }
                    withAnimation(reduced ? nil : Motion.reveal) { page = i }
                    tick()
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: toolSymbols[i])
                            .font(.system(size: 17, weight: .bold))
                            .frame(height: 22)
                            .accessibilityHidden(true)
                        Text(tools[i]).duoFont(.caption, weight: .bold)
                            .fixedSize()
                    }
                    .foregroundStyle(i == page ? DuoColors.linkInk : DuoColors.inkMuted)
                    .padding(.horizontal, 5)
                    .frame(minWidth: 46, maxWidth: .infinity, minHeight: 58)
                    .background {
                        if page == i {
                            RoundedRectangle(cornerRadius: Radius.card)
                                .fill(DuoColors.selectedFill)
                                .matchedGeometryEffect(id: "tool-highlight", in: tabHighlight)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(StudyPressStyle())
                .accessibilityAddTraits(page == i ? .isSelected : [])
                .accessibilityIdentifier("desk-\(i)")
            }
        }
    }

    private var writing: some View {
        VStack {
            HStack {
                Label("随手写", systemImage: "pencil.tip").lineLimit(1)
                Spacer()
                Button("撤销") {
                    ink = PKDrawing(strokes: Array(ink.strokes.dropLast()))
                    tick(false)
                }
                .frame(minWidth: 48, minHeight: 44).disabled(ink.strokes.isEmpty)
                Button("清空") {
                    ink = PKDrawing()
                    tick(false)
                }
                .frame(minWidth: 48, minHeight: 44).disabled(ink.strokes.isEmpty)
            }.duoFont(.caption, weight: .bold).foregroundStyle(DuoColors.linkInk)
            ScratchCanvas(ink: $ink)
                .frame(height: 188)
                .background {
                    Canvas { context, size in
                        for x in stride(from: 8.0, to: size.width, by: 20) {
                            for y in stride(from: 8.0, to: size.height, by: 20) {
                                context.fill(
                                    Path(ellipseIn: CGRect(x: x, y: y, width: 2, height: 2)),
                                    with: .color(DuoColors.border))
                            }
                        }
                    }
                }
            Text("仅用于本题，离开后自动清除").duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
        }
    }

    private var bricks: some View {
        VStack {
            Stepper(
                "积木  \(blocks.count) 块",
                onIncrement: {
                    guard blocks.count < 20 else { return }
                    let n = blocks.count
                    blocks.append(.init(x: 0.1 + Double(n % 5) * 0.2, y: 0.15 + Double(n / 5) * 0.22))
                    tick()
                },
                onDecrement: {
                    if !blocks.isEmpty {
                        blocks.removeLast()
                        tick(false)
                    }
                })
            GeometryReader { g in
                ForEach(blocks.indices, id: \.self) { i in
                    let pt = blocks[i]
                    let tint = i.isMultiple(of: 2) ? DuoColors.macaw : DuoColors.fox
                    StudyShape(kind: .cube, tint: tint)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                        .position(x: pt.x * g.size.width, y: pt.y * g.size.height)
                        .gesture(
                            DragGesture(minimumDistance: 1, coordinateSpace: .named("block-box")).onChanged { event in
                                guard blocks.indices.contains(i) else { return }
                                let w = max(48, g.size.width)
                                let h = max(48, g.size.height)
                                blocks[i] = .init(
                                    x: min(w - 22, max(22, event.location.x)) / w,
                                    y: min(h - 22, max(22, event.location.y)) / h)
                            }.onEnded { _ in tick() }
                        )
                        .accessibilityLabel("第\(i+1)块积木")
                        .accessibilityAction(named: "移到左边") { blocks[i].x = 0.24 }
                        .accessibilityAction(named: "移到右边") { blocks[i].x = 0.76 }
                }
            }.frame(height: 190).coordinateSpace(name: "block-box")
            Text("拖一拖，分成几组试试").duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
        }.duoFont(.subhead).foregroundStyle(DuoColors.ink)
    }

    private var numberLine: some View {
        VStack(spacing: 20) {
            Text("\(cursor)").duoNumeral(.display).foregroundStyle(DuoColors.linkInk)
                .contentTransition(.numericText())
                .animation(reduced ? nil : Motion.press, value: cursor)
            GeometryReader { g in
                let dx = max(1, (g.size.width - 36) / 20)
                ZStack(alignment: .leading) {
                    Capsule().fill(DuoColors.border).frame(height: 5).padding(.horizontal, 18)
                    ForEach(0...20, id: \.self) { i in
                        let major = i.isMultiple(of: 5)
                        Capsule().fill(i <= cursor ? DuoColors.linkInk : DuoColors.inkMuted)
                            .frame(width: 2, height: major ? 20 : 9)
                            .overlay { if major { Text("\(i)").duoNumeral(.caption).fixedSize().offset(y: 29) } }
                            .offset(x: 17 + CGFloat(i) * dx)
                    }
                    Circle().fill(DuoColors.macaw).frame(width: 30, height: 30)
                        .overlay { Circle().stroke(.white, lineWidth: 3) }.shadow(radius: 2, y: 2)
                        .offset(x: 3 + CGFloat(cursor) * dx)
                }.frame(height: 66).contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0).onChanged { event in
                            let next = min(20, max(0, Int(((event.location.x - 18) / dx).rounded())))
                            if next != cursor {
                                cursor = next
                                tick()
                            }
                        })
            }.frame(height: 83).accessibilityHidden(true)
            Stepper("移动到 \(cursor)", value: $cursor, in: 0...20)
        }.duoFont(.body).foregroundStyle(DuoColors.ink).padding(.vertical)
    }

    private var fraction: some View {
        VStack {
            ZStack {
                ForEach(0..<pieces, id: \.self) { n in
                    Slice(index: n, count: pieces)
                        .fill(n < shaded ? DuoColors.macaw : DuoColors.bgSofter)
                        .overlay { Slice(index: n, count: pieces).stroke(DuoColors.surface, lineWidth: 3) }
                        .contentShape(Slice(index: n, count: pieces))
                        .onTapGesture {
                            shaded = n + 1 == shaded ? n : n + 1
                        }
                }
            }.frame(width: 140, height: 140).accessibilityHidden(true)
            Stepper("平均分成 \(pieces) 份", value: $pieces, in: 2...12)
                .onChange(of: pieces) { _, n in
                    if shaded > n {
                        shaded = n // The shaded observer owns the removal feedback.
                    } else {
                        tick()
                    }
                }
            Stepper("涂色  \(shaded) / \(pieces)", value: $shaded, in: 0...pieces)
                .onChange(of: shaded) { old, value in tick(value > old) }
        }.duoFont(.subhead).foregroundStyle(DuoColors.ink)
    }

    private var solid: some View {
        VStack {
            Picker("立体图形", selection: $shape) {
                ForEach(solids.indices, id: \.self) { n in Text(solids[n]).tag(n) }
            }.pickerStyle(.segmented).onChange(of: shape) { _, _ in tick() }
            SolidPreview(shape: shape).id(shape).frame(height: 190)
                .accessibilityLabel(solids[shape])
            Text("用手指转一转，看看不同的面").duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
        }
    }

    private func tick(_ adding: Bool = true) {
        HapticEngine.shared.tap()
        SFXEngine.shared.play(adding ? .place : .remove)
    }
}

private struct Slice: Shape {
    let index: Int
    let count: Int
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        p.move(to: center)
        p.addArc(
            center: center, radius: min(rect.width, rect.height) / 2,
            startAngle: .degrees(360 * Double(index) / Double(count) - 90),
            endAngle: .degrees(360 * Double(index + 1) / Double(count) - 90), clockwise: false)
        p.closeSubpath()
        return p
    }
}

private struct ScratchCanvas: UIViewRepresentable {
    @Binding var ink: PKDrawing
    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var ink: Binding<PKDrawing>
        init(_ ink: Binding<PKDrawing>) { self.ink = ink }
        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            if ink.wrappedValue != canvasView.drawing { ink.wrappedValue = canvasView.drawing }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator($ink) }
    func makeUIView(context: Context) -> PKCanvasView {
        let v = PKCanvasView()
        v.isOpaque = false
        v.backgroundColor = .clear
        v.drawingPolicy = .anyInput
        v.tool = PKInkingTool(.pen, color: .label, width: 4)
        v.delegate = context.coordinator
        v.isScrollEnabled = false
        v.drawing = ink
        return v
    }
    func updateUIView(_ v: PKCanvasView, context: Context) {
        if v.drawing != ink { v.drawing = ink }
    }
}

private struct SolidPreview: UIViewRepresentable {
    let shape: Int
    func makeUIView(context: Context) -> SCNView {
        let v = SCNView()
        v.backgroundColor = .clear
        v.antialiasingMode = .multisampling4X
        let scene = SCNScene()
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.position = .init(0, 0, 6)
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.orthographicScale = 3.35
        scene.rootNode.addChildNode(camera)
        let solid: SCNGeometry =
            switch shape {
            case 0: SCNBox(width: 2.5, height: 1.05, length: 1.25, chamferRadius: 0.045)
            case 1: SCNBox(width: 1.75, height: 1.75, length: 1.75, chamferRadius: 0.045)
            case 2: SCNCylinder(radius: 0.92, height: 2.1)
            default: SCNSphere(radius: 1.15)
            }
        solid.firstMaterial?.diffuse.contents = UIColor(red: 0.09, green: 0.68, blue: 0.96, alpha: 1)
        let node = SCNNode(geometry: solid)
        node.eulerAngles = .init(0.42, -0.56, 0)
        scene.rootNode.addChildNode(node)
        v.scene = scene
        v.pointOfView = camera
        v.autoenablesDefaultLighting = true
        v.allowsCameraControl = true
        v.defaultCameraController.inertiaEnabled = false
        v.defaultCameraController.target = .init(0, 0, 0)
        v.setNeedsDisplay()
        return v
    }
    func updateUIView(_ v: SCNView, context: Context) {}
}
