import PhotoshipCore
import SwiftUI

/// Shown across the top of the timeline while anything is selected (specs/003 FR-016):
/// Clear (✕), "N selected", Styles and Export.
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
            Button { model.showStylePanel = true } label: { Label("Styles", systemImage: "camera.filters") }
            Button { model.beginExport() } label: { Label("Export…", systemImage: "square.and.arrow.up") }
                .disabled(!model.canExport)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }
}
