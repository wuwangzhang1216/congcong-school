import SwiftUI

/// State of an option card in a quiz question.
enum OptionCardState: Equatable {
    case `default`    // neutral surface with thin border
    case selected     // blue fill + blue border
    case correct      // pale green face + green border and label
    case wrong        // pale red face + red border and label
    case disabled     // grayed out, non-interactive

    fileprivate static let tint = Animation.easeOut(duration: 0.12)
}

/// Flat option faces with a crisp 2pt border. State fills are opaque and
/// adaptive; depth comes from the button's bottom ledge, never a blurred glow.
struct OptionCardModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    let state: OptionCardState

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card)
        content
            .duoFont(.subhead, weight: .semibold)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            // The verdict can also change the label and its layout. Only
            // the face, outline and ink share the ledge's colour transition.
            .animation(reduceMotion ? nil : OptionCardState.tint) { face in
                face.foregroundStyle(foregroundColor)
                    .background(backgroundColor, in: shape)
                    .overlay {
                        shape.strokeBorder(state.edge(contrast), lineWidth: 2)
                            .allowsHitTesting(false)
                    }
            }
    }

    private var backgroundColor: Color {
        switch state {
        case .default:  return DuoColors.canvas
        case .selected: return DuoColors.selectedFill
        case .correct:  return DuoColors.correctChoice
        case .wrong:    return DuoColors.wrongFill
        case .disabled: return DuoColors.bgSoft
        }
    }

    private var foregroundColor: Color {
        switch state {
        case .default:  return DuoColors.ink
        case .selected: return DuoColors.linkInk
        case .correct:  return DuoColors.successInk
        case .wrong:    return DuoColors.errorInk
        case .disabled: return contrast == .increased ? DuoColors.ink : DuoColors.disabledInk
        }
    }

}

extension View {
    func optionCard(state: OptionCardState) -> some View {
        modifier(OptionCardModifier(state: state))
    }
}

/// Paint the border and lower edge together during a selection or verdict.
extension OptionCardState {
    var ledgeColor: Color {
        switch self {
        case .default, .disabled: return DuoColors.border
        case .selected: return DuoColors.selectedBorder
        case .correct:  return DuoColors.correctBorder
        case .wrong:    return DuoColors.wrongBorder
        }
    }

    fileprivate func edge(_ contrast: ColorSchemeContrast) -> Color {
        guard contrast == .increased else { return ledgeColor }
        switch self {
        case .default, .disabled: return DuoColors.inkMuted
        case .selected: return DuoColors.linkInk
        case .correct: return DuoColors.successInk
        case .wrong: return DuoColors.errorInk
        }
    }
}

/// Removing an inactive card's shadow must leave its text and drag target
/// stationary. A crossed-out answer can still be tapped to restore it.
struct OptionCardButtonStyle: StudyControlStyle {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var enabled
    let state: OptionCardState

    func face(configuration: ButtonStyleConfiguration) -> some View {
        let flat = !enabled && (state == .disabled || state == .default)
        return configuration.label
            .modifier(ControlPress(outline: RoundedRectangle(cornerRadius: Radius.card),
                                   rim: flat ? .clear : state.edge(contrast),
                                   depth: 2, pressed: configuration.isPressed,
                                   rimAnimation: OptionCardState.tint))
    }
}

/// The three points of travel match the placeholders in word order exercises.
struct ChunkyChipStyle: StudyControlStyle {
    @Environment(\.isEnabled) private var enabled
    var ledgeColor: Color = DuoColors.border
    var isCapsule: Bool = true
    var depth: CGFloat = 3

    private var ledgeShape: AnyShape {
        isCapsule ? AnyShape(Capsule()) : AnyShape(RoundedRectangle(cornerRadius: Radius.card))
    }

    func face(configuration: ButtonStyleConfiguration) -> some View {
        configuration.label
            .modifier(ControlPress(outline: ledgeShape, rim: enabled ? ledgeColor : .clear,
                                   depth: depth, pressed: configuration.isPressed))
    }
}
