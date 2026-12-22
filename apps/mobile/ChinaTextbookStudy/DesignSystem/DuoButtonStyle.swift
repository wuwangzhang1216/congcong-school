import SwiftUI

/// Both button sizes use the same light direction as the map. Only the face
/// moves. Keeping the hit region fixed prevents missed taps on quick presses.
private struct PressedFace: ViewModifier {
    let face: Color
    let rim: Color
    let raised: Bool
    let pressed: Bool
    var depth: CGFloat = 5
    var radius: CGFloat = 17
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                shape.fill(face)
                if raised {
                    shape.fill(LinearGradient(stops: [.init(color: .white.opacity(0.24), location: 0), .init(color: .clear, location: 0.3), .init(color: .clear, location: 1)],
                                              startPoint: .top, endPoint: .bottom))
                    shape.inset(by: 1.5)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.48), .clear, .black.opacity(0.04)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 2)
                    Capsule().fill(.white.opacity(0.42))
                        .frame(width: radius, height: 3)
                        .rotationEffect(.degrees(-9))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(.top, 6).padding(.leading, 10)
                } else {
                    shape.strokeBorder(rim, lineWidth: 2)
                }
            }
            .offset(y: pressed ? depth : 0)
            .background(shape.fill(rim).offset(y: depth))
            .padding(.bottom, depth)
            .contentShape(shape)
            .animation(reduceMotion ? nil : Motion.press, value: pressed)
    }
}

struct ChunkyButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    enum Variant { case primary, secondary, danger, ghost, disabled }
    let variant: Variant

    init(_ variant: Variant = .primary) { self.variant = variant }

    func makeBody(configuration: Configuration) -> some View {
        let kind = isEnabled ? variant : .disabled
        let colors = colors(for: kind)
        return configuration.label
            .duoFont(.button, weight: .heavy)
            .foregroundStyle(colors.ink)
            .shadow(color: colors.ink == .white ? Color.black.opacity(0.14) : .clear, radius: 0, y: 1)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 50)
            .modifier(PressedFace(face: colors.face, rim: colors.rim,
                                  raised: kind != .ghost && kind != .disabled,
                                  pressed: configuration.isPressed && kind != .disabled,
                                  depth: kind == .disabled ? 2 : 5))
            .fixedSize(horizontal: false, vertical: true)
            .allowsHitTesting(kind != .disabled)
    }

    private func colors(for kind: Variant) -> (face: Color, ink: Color, rim: Color) {
        switch kind {
        case .primary: return (DuoColors.actionFace, .white, DuoColors.darken(DuoColors.actionFace, by: 0.15))
        case .secondary: return (DuoColors.underWhite(DuoColors.secondary, minimum: 3.25), .white, DuoColors.darken(DuoColors.underWhite(DuoColors.secondary, minimum: 3.25)))
        case .danger: return (Color(hex: 0xE73652), .white, Color(hex: 0xB6223E))
        case .ghost: return (DuoColors.surface, DuoColors.linkInk, DuoColors.border)
        case .disabled: return (DuoColors.bgSofter, DuoColors.inkMuted, DuoColors.bgSofter)
        }
    }
}

struct ChunkySmallButtonStyle: ButtonStyle {
    var background: Color = DuoColors.primary
    var shadowColor: Color = DuoColors.primaryDark

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .duoFont(.caption, weight: .bold)
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .modifier(PressedFace(face: DuoColors.underWhite(background), rim: DuoColors.underWhite(shadowColor, minimum: 6), raised: true,
                                  pressed: configuration.isPressed, depth: 3, radius: 13))
            .fixedSize(horizontal: true, vertical: true)
    }
}
