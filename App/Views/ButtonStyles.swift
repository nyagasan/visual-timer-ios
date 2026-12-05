import SwiftUI

/// White rounded button with `#d8dad3` border (HTML `button`), optional "selected"
/// state for presets (`#e3eadd` / `#8e9e81`), 0.45 opacity when disabled.
struct CardButtonStyle: ButtonStyle {
    var selected = false
    var fillsWidth = true
    var padding: CGFloat = 12

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        configuration.label
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            .padding(padding)
            .background(shape.fill(selected ? Palette.selectedFill : (configuration.isPressed ? Palette.pressed : Color.white)))
            .overlay(shape.strokeBorder(selected ? Palette.selectedEdge : Palette.border, lineWidth: 1))
            .foregroundStyle(Palette.text)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(shape)
    }
}

/// Dark green primary button (HTML `.primary`).
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(configuration.isPressed ? Palette.darkPressed : Palette.dark)
            )
            .foregroundStyle(.white)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
