import CoreGraphics
import SwiftUI

/// Before/after comparison drawn on the image itself: the original shows left of a vertical
/// divider and the edited image right of it. Drag anywhere on the image (or the handle) to move
/// the divider; the arrow keys move it too when the slider has keyboard focus.
struct CompareSlider: View {
    let original: CGImage
    let edited: CGImage
    let editedName: String
    /// Divider position as a fraction of the image width, 0 (all edited) to 1 (all original).
    @Binding var position: Double

    var body: some View {
        GeometryReader { geometry in
            let size = fittedSize(in: geometry.size)
            let x = size.width * position
            ZStack(alignment: .topLeading) {
                image(edited, size)
                image(original, size)
                    .mask(alignment: .leading) { Rectangle().frame(width: max(0, x)) }
                labels(width: size.width)
                divider(x: x, height: size.height)
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                position = min(max(value.location.x / max(size.width, 1), 0), 1)
            })
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Compare with original")
        .accessibilityValue("\(Int((position * 100).rounded())) percent original")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: position = min(1, position + 0.1)
            case .decrement: position = max(0, position - 0.1)
            @unknown default: break
            }
        }
    }

    private func image(_ image: CGImage, _ size: CGSize) -> some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .interpolation(.high)
            .frame(width: size.width, height: size.height)
    }

    /// "Original" and the style name in the top corners, each fading out as its side closes.
    private func labels(width: CGFloat) -> some View {
        HStack {
            chip("Original").opacity(position > 0.12 ? 1 : 0)
            Spacer()
            chip(editedName).opacity(position < 0.88 ? 1 : 0)
        }
        .padding(10)
        .frame(width: width)
        .animation(.easeOut(duration: 0.15), value: position > 0.12)
        .animation(.easeOut(duration: 0.15), value: position < 0.88)
        .allowsHitTesting(false)
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.black.opacity(0.55), in: Capsule())
            .foregroundStyle(.white)
    }

    private func divider(x: CGFloat, height: CGFloat) -> some View {
        ZStack {
            Rectangle()
                .fill(.white)
                .frame(width: 2, height: height)
                .shadow(color: .black.opacity(0.5), radius: 2)
            Circle()
                .fill(.white)
                .frame(width: 34, height: 34)
                .shadow(color: .black.opacity(0.4), radius: 3)
                .overlay(Image(systemName: "arrow.left.and.right").font(.system(size: 13, weight: .bold)).foregroundStyle(.black))
        }
        .frame(width: 34, height: height)
        .offset(x: x - 17)
        .allowsHitTesting(false)
    }

    /// The largest size with the image's aspect ratio that fits.
    private func fittedSize(in bounds: CGSize) -> CGSize {
        guard edited.width > 0, edited.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
        let aspect = CGFloat(edited.width) / CGFloat(edited.height)
        return bounds.width / bounds.height > aspect
            ? CGSize(width: bounds.height * aspect, height: bounds.height)
            : CGSize(width: bounds.width, height: bounds.width / aspect)
    }
}
