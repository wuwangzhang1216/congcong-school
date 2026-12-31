import SwiftUI

/// Registration points are measured in a 1000 × 1000 aspect-fit square.
/// Each costume has a different head tilt, cheek profile and shoulder height.
struct MascotRig {
    struct Eyes {
        var left, right: CGPoint
        var radius: CGFloat
        init(_ x: CGFloat, _ y: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ radius: CGFloat) {
            left = .init(x: x, y: y)
            right = .init(x: x2, y: y2)
            self.radius = radius
        }
    }

    struct Arm {
        let palm, shoulder: CGPoint
        let radius: CGFloat
        let contour: [CGPoint]

        init(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ sx: CGFloat, _ sy: CGFloat,
             _ edge: [(Int, Int)]) {
            palm = CGPoint(x: x, y: y)
            shoulder = CGPoint(x: sx, y: sy)
            radius = r
            contour = edge.map { CGPoint(x: $0.0, y: $0.1) }
        }

        /// Top edge of paw, curved cheek and scarf down to the backpack.
        var cutout: Path {
            var path = Path()
            path.move(to: CGPoint(x: 0, y: contour[0].y))
            for pt in contour { path.addLine(to: pt) }
            path.addLine(to: CGPoint(x: 0, y: contour[contour.count - 1].y))
            path.closeSubpath()
            return path
        }
    }

    let wave, think: Eyes
    let arm: Arm

    static let original = Self(
        wave: Eyes(328,280,566,342,53), think: Eyes(382,354,613,321,55),
        arm: Arm(122,381,67,238,533,
                 [(170,300),(177,336),(185,359),(190,400),(196,420),(207,440),(222,460),
                  (241,480),(250,489),(251,538),(232,560),(214,596),(200,603)]))

    static let outfits: [String: Self] = [
        "skin_graduate": Self(
            wave: Eyes(365,358,570,409,46), think: Eyes(379,434,583,405,48),
            arm: Arm(184,450,57,280,578,
                     [(222,377),(233,400),(242,420),(248,460),(253,480),(263,500),(278,520),
                      (301,540),(297,560),(292,580),(276,600),(261,636),(245,639)])),
        "skin_glasses": Self(
            wave: Eyes(388,306,615,357,53), think: Eyes(401,365,623,334,54),
            arm: Arm(180,409,66,301,543,
                     [(228,330),(234,361),(245,379),(248,400),(252,420),(258,440),(269,460),
                      (283,480),(307,500),(314,517),(316,540),(310,560),(295,580),(272,620),(250,623)])),
        "skin_party": Self(
            wave: Eyes(402,391,599,439,46), think: Eyes(419,451,614,420,46),
            arm: Arm(222,487,57,321,610,
                     [(260,418),(272,445),(279,460),(281,480),(286,500),(295,520),(310,540),
                      (331,560),(338,572),(339,600),(324,620),(310,640),(299,661),(282,665)])),
        "skin_crown": Self(
            wave: Eyes(399,365,601,418,46), think: Eyes(420,425,624,396,47),
            arm: Arm(217,459,57,313,577,
                     [(254,390),(269,420),(278,460),(283,480),(292,500),(306,520),(330,542),
                      (329,580),(317,603),(297,635),(272,642)])),
        "skin_wizard": Self(
            wave: Eyes(378,378,580,428,46), think: Eyes(422,444,617,416,46),
            arm: Arm(201,476,58,298,598,
                     [(235,406),(249,425),(256,460),(260,480),(266,500),(277,520),(293,540),
                      (317,560),(315,586),(303,614),(280,652),(262,656)])),
        "skin_astronaut": Self(
            wave: Eyes(379,316,584,369,47), think: Eyes(413,384,629,352,49),
            arm: Arm(181,427,59,281,556,
                     [(144,365),(192,369),(216,379),(234,400),(245,420),(254,440),(263,460),
                      (277,480),(290,500),(308,520),(306,560),(290,580),(265,615),(240,622)])),
        "skin_sunglasses": Self(
            wave: Eyes(395,300,620,352,68), think: Eyes(400,365,620,335,70),
            arm: Arm(181,410,67,295,542,
                     [(230,332),(241,361),(249,380),(251,400),(254,420),(259,440),(268,460),
                      (280,480),(297,500),(317,520),(312,560),(297,580),(278,612),(253,623)])),
        "skin_pirate": Self(
            wave: Eyes(376,333,579,376,49), think: Eyes(364,384,590,355,53),
            arm: Arm(188,430,60,290,563,
                     [(226,359),(241,384),(249,420),(253,440),(260,460),(270,480),(284,500),
                      (304,520),(307,560),(292,580),(266,615),(242,618)])),
        "skin_headphones": Self(
            wave: Eyes(373,326,596,377,50), think: Eyes(407,386,628,353,50),
            arm: Arm(178,439,64,291,559,
                     [(150,378),(177,371),(203,375),(222,384),(236,400),(242,420),(246,440),
                      (254,460),(264,480),(279,500),(301,520),(308,540),(309,560),(301,580),
                      (278,616),(250,625)])),
        "skin_laurel": Self(
            wave: Eyes(397,307,619,361,51), think: Eyes(401,358,628,326,53),
            arm: Arm(192,409,64,307,532,
                     [(239,331),(253,363),(259,380),(261,400),(265,420),(273,440),(284,460),
                      (303,480),(325,500),(324,540),(311,560),(297,580),(279,607),(260,613)])),
        "skin_bowtie": Self(
            wave: Eyes(381,290,606,345,50), think: Eyes(398,352,624,322,52),
            arm: Arm(184,380,65,273,527,
                     [(227,306),(242,340),(248,380),(252,400),(259,420),(270,440),(286,460),
                      (298,480),(290,500),(286,520),(283,540),(276,560),(273,600),(255,604)]))
    ]
}

/// Separate rigid arm and torso layers. The round joint stays behind the
/// scarf, so raising the paw never stretches the book, cheek or helmet.
struct MascotArtwork: View {
    let skin: String
    let pose: MascotPose
    let sample: MascotMotionSample
    let side: CGFloat
    var focus: Double? = nil
    private var gaze: Double { focus == nil ? sample.gaze : 0.95 }

    var body: some View {
        let image = Image(pose.artwork(skin: skin))
        let rig = MascotRig.outfits[skin] ?? .original
        if sample.action == .wave {
            Canvas { context, size in
                context.translateBy(x: (size.width - side) / 2, y: (size.height - side) / 2)
                context.scaleBy(x: side / 1000, y: side / 1000)
                let sprite = context.resolve(image)
                let scale = 1000 / max(1, max(sprite.size.width, sprite.size.height))
                let width = sprite.size.width * scale
                let height = sprite.size.height * scale
                let rect = CGRect(x: (1000 - width) / 2, y: (1000 - height) / 2, width: width, height: height)
                let arm = rig.arm
                let edge = arm.cutout
                var hand = context
                hand.translateBy(x: arm.shoulder.x, y: arm.shoulder.y)
                hand.rotate(by: .degrees(sample.armAngle))
                hand.translateBy(x: -arm.shoulder.x, y: -arm.shoulder.y)
                let link = Path { path in
                    path.move(to: arm.shoulder)
                    path.addLine(to: arm.palm)
                }
                // Fill the newly visible inside of the forearm and the shoulder socket.
                hand.stroke(link, with: .color(Color(hex: 0x272A43)),
                            style: .init(lineWidth: arm.radius * 1.88, lineCap: .round))
                // Keep anti-aliased cheek pixels on the torso, not on the swinging arm.
                hand.clip(to: edge.offsetBy(dx: -6, dy: 0))
                hand.draw(sprite, in: rect)
                context.clip(to: edge, options: .inverse)
                context.draw(sprite, in: rect)
            }
            .padding(-side * 0.08)
        } else {
            image.resizable().scaledToFit()
                .overlay {
                    if sample.eyelid > 0 || gaze > 0, pose == .think || pose == .wave {
                        animateEyes(pose == .think ? rig.think : rig.wave)
                    }
                }
        }
    }

    private func animateEyes(_ eyes: MascotRig.Eyes) -> some View {
        Canvas { context, size in
            // The overlay is applied to the aspect-fit image, not its square parent.
            let side = max(size.width, size.height)
            context.translateBy(x: (size.width - side) / 2, y: (size.height - side) / 2)
            context.scaleBy(x: side / 1000, y: side / 1000)
            let angle = atan2(eyes.right.y - eyes.left.y, eyes.right.x - eyes.left.x)
            for (i, eye) in [eyes.left, eyes.right].enumerated() {
                if i == 1 && (skin == "skin_pirate" || sample.action == .wink) { continue }
                var lid = context
                lid.translateBy(x: eye.x, y: eye.y)
                lid.rotate(by: .radians(angle))
                lid.scaleBy(x: eyes.radius, y: eyes.radius)
                if skin == "skin_sunglasses" {
                    // A specular sweep stays inside the opaque lenses.
                    let lens = Path(ellipseIn: CGRect(x: -0.95, y: -0.74, width: 1.9, height: 1.48))
                    lid.clip(to: lens)
                    let offset = sample.progress * 3 - 1.5
                    let streak = Path { line in
                        line.move(to: .init(x: offset + 0.62, y: -0.86))
                        line.addLine(to: .init(x: offset - 0.62, y: 0.86))
                    }
                    lid.stroke(streak, with: .color(.white.opacity(0.7 * max(sample.eyelid, gaze))), lineWidth: 0.3)
                    continue
                }

                if gaze > 0 {
                    // Slide the pupils from the high, inquisitive resting gaze
                    // down toward the answer area. Preserve the outer eye patches.
                    lid.opacity = min(1, gaze * 2)
                    let white = Path(ellipseIn: .init(x: -0.99, y: -1.04, width: 1.98, height: 2.08))
                    lid.clip(to: white)
                    lid.fill(white, with: .radialGradient(Gradient(colors: [.white, Color(hex: 0xEBE7ED)]),
                                                          center: .zero, startRadius: 0.55, endRadius: 1.04))
                    lid.translateBy(x: (i == 0 ? 0.32 : 0.12) + (focus.map { 0.28 * $0 } ?? 0.12 * gaze), y: -0.27 + 0.65 * gaze)
                    let pupil = Path(ellipseIn: .init(x: -0.64, y: -0.77, width: 1.28, height: 1.54))
                    lid.fill(pupil, with: .linearGradient(Gradient(colors: [Color(hex: 0x100E1F), Color(hex: 0x39384D)]),
                                                          startPoint: .init(x: 0, y: -0.32), endPoint: .init(x: 0, y: 0.76)))
                    lid.fill(Path(ellipseIn: .init(x: 0.02, y: -0.56, width: 0.34, height: 0.34)), with: .color(.white))
                    continue
                }
                // Two curved lids close over the whites. The lower lid travels
                // less than the upper one, with a short closed-eye hold.
                let open = 1 - sample.eyelid
                let rim = Path(ellipseIn: CGRect(x: -1.15, y: -1.19, width: 2.30, height: 2.38))
                lid.clip(to: rim)
                let shade = GraphicsContext.Shading.linearGradient(
                    Gradient(colors: [Color(hex: 0x444762), Color(hex: 0x30334D)]),
                    startPoint: .init(x: -0.6, y: -1), endPoint: .init(x: 0.4, y: 1))
                for side in [-1.0, 1.0] {
                    let height = side < 0 ? -1.5 * open : 1.12 * open
                    let cover = Path { p in
                        p.move(to: CGPoint(x: -1.4, y: side * 1.35))
                        p.addLine(to: CGPoint(x: -1.4, y: 0.52 + height))
                        p.addQuadCurve(to: .init(x: 1.4, y: 0.52 + height),
                                       control: .init(x: 0, y: -0.55 + height))
                        p.addLine(to: .init(x: 1.4, y: side * 1.35))
                        p.closeSubpath()
                    }
                    lid.fill(cover, with: shade)
                }
                let crease = Path { p in
                    p.move(to: .init(x: -0.78, y: 0.19))
                    p.addQuadCurve(to: .init(x: 0.78, y: 0.19), control: .init(x: 0, y: -0.47))
                }
                lid.stroke(crease, with: .color(Color(hex: 0x131528).opacity(pow(sample.eyelid, 4))),
                           style: .init(lineWidth: 0.23, lineCap: .round))
            }
        }
    }
}
