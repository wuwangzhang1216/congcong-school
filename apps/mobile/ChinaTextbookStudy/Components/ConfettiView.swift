import SwiftUI
import UIKit

/// Two short bursts from each side of the central score.
struct ConfettiView: UIViewRepresentable {
    var active: Bool
    /// 持续喷射的秒数（默认 0.3 = 原短爆）。
    var burstDuration: Double = 0.3

    func makeUIView(context: Context) -> ConfettiHostView {
        ConfettiHostView()
    }

    func updateUIView(_ uiView: ConfettiHostView, context: Context) {
        uiView.setActive(active, duration: burstDuration)
    }
}

final class ConfettiHostView: UIView {
    private var hasFired = false

    private var pendingBurst: Double?

    func setActive(_ active: Bool, duration: Double) {
        guard active, !UIAccessibility.isReduceMotionEnabled else {
            pendingBurst = nil
            hasFired = false
            layer.sublayers?.compactMap { $0 as? CAEmitterLayer }.forEach { $0.removeFromSuperlayer() }
            return
        }
        guard !hasFired else { return }
        pendingBurst = duration
        fireIfReady()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        fireIfReady()
    }

    private func fireIfReady() {
        // SwiftUI can deliver the trigger before UIKit has laid out the host.
        guard let burstDuration = pendingBurst, !bounds.isEmpty else { return }
        pendingBurst = nil
        hasFired = true
        let colors: [UIColor] = [
            UIColor(red: 0.345, green: 0.8, blue: 0.008, alpha: 1),     // feather
            UIColor(red: 0.11, green: 0.69, blue: 0.965, alpha: 1),     // macaw
            UIColor(red: 1, green: 0.784, blue: 0, alpha: 1),           // bee
            UIColor(red: 1, green: 0.294, blue: 0.294, alpha: 1),       // cardinal
            UIColor(red: 0.808, green: 0.51, blue: 1, alpha: 1),        // beetle
            UIColor(red: 1, green: 0.588, blue: 0, alpha: 1),           // fox
            UIColor(red: 0.537, green: 0.886, blue: 0.098, alpha: 1),   // maskGreen
            UIColor(red: 0.078, green: 0.831, blue: 0.957, alpha: 1),   // sea
        ]

        let shapes = [
            makeConfettiImage(size: CGSize(width: 6, height: 12), radius: 2),
            makeConfettiImage(size: CGSize(width: 7, height: 7), radius: 3.5)
        ]
        for xFraction in [0.19, 0.81] {
            let emitter = CAEmitterLayer()
            emitter.emitterPosition = CGPoint(x: bounds.width * xFraction, y: bounds.height * 0.36)
            emitter.emitterSize = CGSize(width: 10, height: 10)
            emitter.emitterShape = .point
            emitter.renderMode = .unordered

            var cells: [CAEmitterCell] = []
            for (index, color) in colors.enumerated() {
                let cell = CAEmitterCell()
                cell.birthRate = 9
                cell.lifetime = 1.65
                cell.lifetimeRange = 0.25
                cell.velocity = min(365, max(240, bounds.height * 0.43))
                cell.velocityRange = 100
                cell.emissionRange = .pi * 0.4
                cell.emissionLongitude = -.pi / 2 // upward
                cell.spin = 3
                cell.spinRange = 6
                cell.contentsScale = traitCollection.displayScale
                cell.scale = 0.85
                cell.scaleRange = 0.2
                cell.yAcceleration = 475
                cell.alphaSpeed = -0.54

                cell.color = color.cgColor

                // The sprite is white; colour is applied once by the cell.
                cell.contents = shapes[index % shapes.count]

                cells.append(cell)
            }

            emitter.emitterCells = cells
            layer.addSublayer(emitter)

            // Stop emitting after the requested burst window
            DispatchQueue.main.asyncAfter(deadline: .now() + burstDuration) {
                emitter.birthRate = 0
            }
            // Remove layer after particles die
            DispatchQueue.main.asyncAfter(deadline: .now() + burstDuration + 2) {
                emitter.removeFromSuperlayer()
            }
        }
    }

    private func makeConfettiImage(size: CGSize, radius: CGFloat) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = traitCollection.displayScale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIColor.white.setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: radius).fill()
        }.cgImage
    }
}
