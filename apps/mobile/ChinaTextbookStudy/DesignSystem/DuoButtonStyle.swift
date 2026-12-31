import SwiftUI

/// Keep SwiftUI's native cancellation, scrolling, keyboard and accessibility
/// activation semantics. Only a committed action can request feedback.
protocol StudyControlStyle: PrimitiveButtonStyle {
    associatedtype Face: View
    var canTrigger: Bool { get }
    func face(configuration: ButtonStyleConfiguration) -> Face
}

extension StudyControlStyle {
    var canTrigger: Bool { true }

    func makeBody(configuration: PrimitiveButtonStyleConfiguration) -> some View {
        Button(role: configuration.role) {
            guard canTrigger else { return }
            StudyActionFeedback.perform { configuration.trigger() }
        } label: {
            configuration.label
        }
        .buttonStyle(PressedAppearance(style: self))
        .disabled(!canTrigger)
    }
}

private struct PressedAppearance<Style: StudyControlStyle>: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    let style: Style

    func makeBody(configuration: Configuration) -> some View {
        style.face(configuration: configuration)
            .onChange(of: configuration.isPressed) { _, pressed in
                // Warm the motor for every style, including path nodes and
                // text actions. SwiftUI still owns cancellation and release.
                if pressed && enabled && style.canTrigger { HapticEngine.shared.prepareForAction() }
            }
    }
}

extension Binding where Value: Equatable {
    /// Emit only for a user's edit. Refreshing the bound value in code is silent.
    @MainActor var withStudyFeedback: Binding<Value> {
        Binding(get: { wrappedValue }, set: { next, transaction in
            guard next != wrappedValue else { return }
            StudyActionFeedback.perform { self.transaction(transaction).wrappedValue = next }
        })
    }
}

private extension Motion {
    static func control(pressed: Bool, enabled: Bool, reduced: Bool) -> Animation? {
        guard enabled && !reduced else { return nil }
        // Most of the travel happens on the first two frames of a quick tap.
        return pressed ? .timingCurve(0.14, 0.76, 0.28, 1, duration: 0.052) : press
    }
}

/// The course map draws its own stone base. It shares the press and release
/// with the rectangular controls without moving the progress ring.
struct ControlFacePress: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme
    let depth: CGFloat
    let pressed: Bool
    var lowered = false

    func body(content: Content) -> some View {
        let down = pressed && enabled && !lowered
        let travel = !reduceMotion && (lowered || down) ? depth : 0
        let light = (scheme == .dark ? 1.0 : -1.0) * (reduceMotion ? 0.085 : 0.035)
        content
            .animation(Motion.control(pressed: down, enabled: enabled && !lowered, reduced: reduceMotion)) { face in
                face.brightness(down ? light : 0).offset(y: travel)
            }
    }
}

/// Only the face moves. The rim and the entire hit rectangle stay put.
struct ControlPress<Outline: Shape>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let outline: Outline
    let rim: Color
    let depth: CGFloat
    let pressed: Bool
    var lowered = false
    var rimAnimation: Animation? = nil

    func body(content: Content) -> some View {
        content
            .modifier(ControlFacePress(depth: depth, pressed: pressed, lowered: lowered))
            .background {
                outline.fill(rim).offset(y: depth)
                    .animation(reduceMotion ? nil : rimAnimation, value: rim)
            }
            .padding(.bottom, depth)
            .contentShape(.interaction, Rectangle())
    }
}

/// Four tangent quadratic arcs keep the face and its ledge aligned at every scale.
private struct ActionButtonOutline: Shape {
    func path(in rect: CGRect) -> Path {
        let r = min(14, rect.width / 2, rect.height / 2)
        guard r > 0 else { return Path() }
        let x = rect.minX, y = rect.minY, right = rect.maxX, bottom = rect.maxY
        var path = Path()
        path.move(to: CGPoint(x: x, y: y + r))
        path.addQuadCurve(to: CGPoint(x: x + r, y: y), control: CGPoint(x: x, y: y))
        path.addLine(to: CGPoint(x: right - r, y: y))
        path.addQuadCurve(to: CGPoint(x: right, y: y + r), control: CGPoint(x: right, y: y))
        path.addLine(to: CGPoint(x: right, y: bottom - r))
        path.addQuadCurve(to: CGPoint(x: right - r, y: bottom), control: CGPoint(x: right, y: bottom))
        path.addLine(to: CGPoint(x: x + r, y: bottom))
        path.addQuadCurve(to: CGPoint(x: x, y: bottom - r), control: CGPoint(x: x, y: bottom))
        path.closeSubpath()
        return path
    }
}

private struct ActionFace: ViewModifier {
    let face: Color
    let rim: Color
    let pressed: Bool
    let disabled: Bool
    var outlined = false
    var depth: CGFloat = 4
    var small = false

    func body(content: Content) -> some View {
        let rounded = RoundedRectangle(cornerRadius: small ? 13 : 14, style: .circular)
        let shape = small || outlined ? AnyShape(rounded) : AnyShape(ActionButtonOutline())
        content
            .background {
                shape.fill(face)
                if outlined { rounded.strokeBorder(rim, lineWidth: 2) }
            }
            // At rest a disabled face sits exactly over its ledge. Paint the edge once.
            .modifier(ControlPress(outline: shape, rim: disabled ? .clear : rim,
                                   depth: depth, pressed: pressed, lowered: disabled))
    }
}

/// Only non-interactive labels take the pale gray of the recessed surface.
/// Retain a dark label for increased contrast, including disabled actions.
private func inactiveActionInk(_ contrast: ColorSchemeContrast) -> Color {
    if contrast == .increased { return DuoColors.ink }
    return DuoColors.mutedActionLabel
}

struct ChunkyButtonStyle: StudyControlStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    enum Variant { case primary, secondary, retry, danger, ghost, disabled }
    let variant: Variant
    var canTrigger: Bool { variant != .disabled }

    init(_ variant: Variant = .primary) { self.variant = variant }

    func face(configuration: ButtonStyleConfiguration) -> some View {
        let kind = isEnabled ? variant : .disabled
        let colors = colors(for: kind)
        return configuration.label
            .duoFont(.body, weight: .heavy)
            .tracking(0.4)
            .foregroundStyle(colors.ink)
            .multilineTextAlignment(.center)
            .lineLimit(nil)
            .lineSpacing(2)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 44)
            .modifier(ActionFace(face: colors.face, rim: colors.rim, pressed: configuration.isPressed,
                                 disabled: kind == .disabled, outlined: kind == .ghost))
            .fixedSize(horizontal: false, vertical: true)
            .allowsHitTesting(variant != .disabled)
    }

    private func colors(for kind: Variant) -> (face: Color, ink: Color, rim: Color) {
        let night = scheme == .dark
        let strong = contrast == .increased
        let label: Color = night || strong ? DuoColors.navy : .white
        switch kind {
        case .primary where DuoColors.primary == DuoColors.feather:
            return (DuoColors.actionGreen, label, DuoColors.actionGreenEdge)
        case .secondary where DuoColors.secondary == DuoColors.macaw:
            return (DuoColors.actionBlue, label, DuoColors.actionBlueEdge)
        case .primary, .secondary:
            let face = DuoColors.underWhite(kind == .primary ? DuoColors.primary : DuoColors.secondary)
            return (face, .white, DuoColors.darken(face, by: 0.15))
        case .retry:
            return night ? (Color(hex: 0xFFD64A), label, Color(hex: 0xDA9800))
                         : (Color(hex: 0xFFC700), label, Color(hex: 0xE7A601))
        case .danger:
            if strong { return (Color(hex: 0xB92331), .white, Color(hex: 0x8A1A26)) }
            return night ? (Color(hex: 0xEE5555), label, Color(hex: 0xD84848))
                         : (DuoColors.cardinal, label, DuoColors.fire)
        case .ghost:
            return (DuoColors.surface, DuoColors.linkInk, strong ? DuoColors.inkMuted : DuoColors.border)
        case .disabled:
            return (DuoColors.bgSofter, inactiveActionInk(contrast), DuoColors.bgSofter)
        }
    }
}

struct ChunkySmallButtonStyle: StudyControlStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    var background: Color = DuoColors.primary
    var shadowColor: Color = DuoColors.primaryDark

    func face(configuration: ButtonStyleConfiguration) -> some View {
        let stock = background == DuoColors.feather || background == DuoColors.macaw
        let face: Color
        let rim: Color
        if scheme == .dark && background == DuoColors.feather {
            face = DuoColors.actionGreen
            rim = DuoColors.actionGreenEdge
        } else if scheme == .dark && background == DuoColors.macaw {
            face = DuoColors.actionBlue
            rim = DuoColors.actionBlueEdge
        } else {
            face = stock ? background : DuoColors.underWhite(background)
            rim = stock ? shadowColor : DuoColors.darken(face)
        }
        let ink: Color = stock && (contrast == .increased || scheme == .dark) ? DuoColors.navy : .white
        let muted = inactiveActionInk(contrast)
        return configuration.label
            .duoFont(.caption, weight: .heavy)
            .foregroundStyle(enabled ? ink : muted)
            .multilineTextAlignment(.center)
            .lineLimit(nil)
            .lineSpacing(2)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minWidth: 44, minHeight: 44)
            .modifier(ActionFace(face: enabled ? face : DuoColors.bgSofter, rim: enabled ? rim : DuoColors.bgSofter,
                                 pressed: configuration.isPressed, disabled: !enabled, depth: 3, small: true))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Bound the squeeze to three points, even on full-width rows and iPads.
/// The transform is local to the label so changing pages or revealing feedback
/// during a tap doesn't inherit the button's spring.
private struct FlatPress: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.isEnabled) private var enabled
    let pressed: Bool
    var pressedOpacity: Double = 0.84

    func body(content: Content) -> some View {
        let down = pressed && enabled
        let compress = down && !reduced
        content
            .animation(Motion.control(pressed: down, enabled: enabled, reduced: reduced)) { face in
                face.visualEffect { surface, proxy in
                    let longest = max(50, max(proxy.size.width, proxy.size.height))
                    return surface.scaleEffect(compress ? 1 - 3 / longest : 1)
                }
                .opacity(down ? pressedOpacity : 1)
            }
            .contentShape(.interaction, Rectangle())
    }
}

struct StudyPressStyle: StudyControlStyle {
    func face(configuration: ButtonStyleConfiguration) -> some View {
        configuration.label.modifier(FlatPress(pressed: configuration.isPressed))
    }
}

/// A subordinate action with a full-width hit target.
struct StudyTextActionStyle: StudyControlStyle {
    func face(configuration: ButtonStyleConfiguration) -> some View {
        configuration.label
            .duoFont(.button, weight: .heavy)
            .multilineTextAlignment(.center)
            .foregroundStyle(DuoColors.linkInk)
            .frame(maxWidth: .infinity, minHeight: 48)
            .modifier(FlatPress(pressed: configuration.isPressed, pressedOpacity: 0.7))
    }
}
