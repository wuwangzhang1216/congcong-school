import SwiftUI

/// Centre, width and height in the same aspect-fit square as MascotRig.
struct MouthAnchor {
    let x, y, width, height: CGFloat
    init(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    struct Set {
        let wave, think, cheer, oops: MouthAnchor
        subscript(pose: MascotPose) -> MouthAnchor {
            switch pose {
            case .wave: wave
            case .think: think
            case .cheer: cheer
            case .oops: oops
            }
        }
    }

    static let original = Set(wave: .init(421,408,121,119), think: .init(519,445,100,86),
                              cheer: .init(450,394,117,122), oops: .init(438,556,32,41))
    static let skins: [String: Set] = [
        "skin_graduate": .init(wave: .init(446,471,107,99), think: .init(503,513,88,75),
                               cheer: .init(448,472,112,114), oops: .init(484,572,30,37)),
        "skin_glasses": .init(wave: .init(477,434,117,106), think: .init(531,455,102,91),
                              cheer: .init(468,426,115,117), oops: .init(443,535,28,39)),
        "skin_party": .init(wave: .init(479,499,101,97), think: .init(537,523,85,72),
                            cheer: .init(469,488,104,103), oops: .init(478,589,25,34)),
        "skin_crown": .init(wave: .init(478,478,105,99), think: .init(543,504,88,74),
                            cheer: .init(467,469,104,106), oops: .init(492,576,28,36)),
        "skin_wizard": .init(wave: .init(457,492,104,103), think: .init(539,520,86,76),
                             cheer: .init(466,485,106,110), oops: .init(462,593,25,30)),
        "skin_astronaut": .init(wave: .init(460,426,106,100), think: .init(544,464,95,81),
                                cheer: .init(473,422,112,106), oops: .init(520,516,25,34)),
        "skin_sunglasses": .init(wave: .init(485,445,119,98), think: .init(535,463,105,81),
                                 cheer: .init(465,431,120,108), oops: .init(450,531,29,46)),
        "skin_pirate": .init(wave: .init(459,448,110,106), think: .init(488,478,95,79),
                             cheer: .init(458,436,106,110), oops: .init(514,542,30,39)),
        "skin_headphones": .init(wave: .init(462,451,115,107), think: .init(540,472,96,81),
                                 cheer: .init(473,432,109,114), oops: .init(495,565,32,43)),
        "skin_laurel": .init(wave: .init(482,428,115,102), think: .init(540,446,102,91),
                             cheer: .init(476,424,118,115), oops: .init(542,536,31,41)),
        "skin_bowtie": .init(wave: .init(469,408,114,108), think: .init(532,440,98,87),
                             cheer: .init(470,397,116,118), oops: .init(452,504,27,42))
    ]
}

struct MascotSpeech: View {
    let skin: String
    let pose: MascotPose
    @ObservedObject private var audio = AudioPlayer.shared

    var body: some View {
        if audio.isPlaying {
            TimelineView(.animation(minimumInterval: 1.0 / 24)) { _ in
                let level = audio.speechLevel
                Canvas { context, size in
                    let mouth = (MouthAnchor.skins[skin] ?? MouthAnchor.original)[pose]
                    context.scaleBy(x: size.width / 1000, y: size.height / 1000)
                    context.translateBy(x: mouth.x, y: mouth.y)
                    context.rotate(by: .degrees(pose == .think ? -8 : pose == .oops ? 0 : 13))
                    context.scaleBy(x: mouth.width / 100, y: mouth.height / 100)
                    // Feather just the lip area, keeping the nose and cheeks clear.
                    let fur = Color(hex: 0xF5EFF0)
                    let cover = Path(roundedRect: .init(x: -59, y: -51, width: 118, height: 108), cornerRadius: 19)
                    context.drawLayer { layer in
                        layer.addFilter(.blur(radius: size.width * 0.003))
                        layer.fill(cover, with: .color(fur))
                    }
                    let w = 36 + level * 13
                    let y = -9 - level * 26
                    let d = 1 + level * 80
                    let lips = Path { p in
                        p.move(to: .init(x: -w, y: y))
                        p.addQuadCurve(to: .init(x: w, y: y), control: .init(x: 0, y: y + 16))
                        p.addCurve(to: .init(x: -w, y: y),
                                   control1: .init(x: w * 0.86, y: y + 10 + d),
                                   control2: .init(x: -w * 0.86, y: y + 10 + d))
                        p.closeSubpath()
                    }
                    context.stroke(lips, with: .color(Color(hex: 0x611E27)), style: .init(lineWidth: 6, lineJoin: .round))
                    context.clip(to: lips)
                    context.fill(lips, with: .linearGradient(Gradient(colors: [Color(hex: 0x4C1317), Color(hex: 0xCE3E40)]),
                                                              startPoint: .init(x: 0, y: y), endPoint: .init(x: 0, y: y + d)))
                    let tongue = Path(ellipseIn: .init(x: -41, y: y + 9 + d * 0.37, width: 82, height: 58))
                    context.fill(tongue, with: .color(Color(hex: 0xFF7873)))
                }
            }
        }
    }
}
