import PhotoshipCore
import SwiftUI

/// Shown across the top of the timeline while anything is selected (specs/003 FR-016):
/// Clear (✕), "N selected", Clear Style (when any selected photo has one), Styles, Export and
/// Move to Trash.
struct SelectionBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            Button { model.selection = [] } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .help("Clear selection (Esc)")
                .accessibilityLabel("Clear selection")
            Text("\(model.selection.count) selected")
                .font(.headline)
                .monospacedDigit()
            Spacer()
            let styled = model.selection.filter { model.assignments[$0] != nil }
            if !styled.isEmpty {
                Button { model.removeStyle(from: styled) } label: {
                    Label("Clear Style", systemImage: "arrow.uturn.backward")
                }
                .help(styled.count == 1 ? "Remove the style from this photo (⌘⌫)" : "Remove the style from \(styled.count) photos (⌘⌫)")
            }
            Button { model.showStylePanel = true } label: { Label("Styles", systemImage: "camera.filters") }
            Button { model.beginExport() } label: { Label("Export…", systemImage: "square.and.arrow.up") }
                .disabled(!model.canExport)
            Button { model.moveToTrash() } label: { Image(systemName: "trash") }
                .help(model.selection.count == 1 ? "Move to Trash (⌫)" : "Move \(model.selection.count) photos to Trash (⌫)")
                .accessibilityLabel("Move to Trash")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }
}
