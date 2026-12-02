import SwiftUI

/// Emerald fill with an ink label. Reserve it for the one action that matters most in a view.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.manrope(.semiBold, size: 16))
            .foregroundStyle(isEnabled ? Color.onEmerald : Color.inkMuted)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, Space.md)
            .background(fill(isPressed: configuration.isPressed), in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .pressScale(configuration.isPressed)
    }

    private func fill(isPressed: Bool) -> Color {
        if !isEnabled { return .border }
        return isPressed ? .emeraldPressed : .emerald
    }
}

/// Transparent with a 1px ink border.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.manrope(.semiBold, size: 16))
            .foregroundStyle(Color.ink)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, Space.md)
            .background(configuration.isPressed ? Color.canvas : Color.surface, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(Color.ink, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .pressScale(configuration.isPressed)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }
}

private extension View {
    /// A slight settle on press, so buttons feel physical without any color trickery.
    func pressScale(_ isPressed: Bool) -> some View {
        scaleEffect(isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.2), value: isPressed)
    }
}

/// The third rung under `.primary` and `.secondary`: a text-only action, full width with a 44 pt
/// target. `.standard` (ink) for a real but lesser action, `.quiet` (muted) for "not now" choices
/// like Skip or Not now, `.destructive` (error) for Remove and Stop sharing.
enum TextActionKind {
    case standard, quiet, destructive

    var color: Color {
        switch self {
        case .standard: .ink
        case .quiet: .inkMuted
        case .destructive: .error
        }
    }
}

extension View {
    /// Style a button's label (or the button) as a text action. See `TextActionKind`.
    func textAction(_ kind: TextActionKind = .standard) -> some View {
        self
            .font(.label)
            .foregroundStyle(kind.color)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
    }
}
