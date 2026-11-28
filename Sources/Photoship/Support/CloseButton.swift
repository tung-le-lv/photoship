import SwiftUI

/// A round icon button drawn over a photo (close, info, previous, next).
struct RoundIconButton: View {
    let systemImage: String
    var size: CGFloat = 30
    var help: String
    var accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.43, weight: .bold))
                .frame(width: size, height: size)
                .background(.regularMaterial, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(accessibilityLabel)
    }
}

/// A round ✕ button that closes a full-window view (the photo viewer, a full-size style).
/// Esc does the same; the shortcut is attached here so every close button gets it.
struct CloseButton: View {
    var help = "Close (Esc)"
    let action: () -> Void

    var body: some View {
        RoundIconButton(systemImage: "xmark", help: help, accessibilityLabel: "Close", action: action)
            .keyboardShortcut(.cancelAction)
    }
}
