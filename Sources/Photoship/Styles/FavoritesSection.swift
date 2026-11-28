import PhotoshipCore
import SwiftUI

/// Favorites at the top of the style panel (FR-012): the user's order, ⌃1…⌃9 badges on the first
/// nine, drag a row onto another to move it there. Hidden while searching or when empty, and it
/// can't be collapsed (contracts/ui-commands-delta.md).
struct FavoritesSection: View {
    let common: StyleID??
    @Environment(AppModel.self) private var model

    var body: some View {
        let favorites = model.favorites
        if !favorites.isEmpty {
            Section {
                ForEach(Array(favorites.enumerated()), id: \.element.id) { index, style in
                    StyleRow(styleID: style.id, name: style.name, description: style.description,
                             isActive: common == .some(style.id), shortcut: index < 9 ? "⌃\(index + 1)" : nil)
                        .draggable(style.id)
                        .dropDestination(for: String.self) { items, _ in
                            guard let dragged = items.first, dragged != style.id else { return false }
                            model.moveFavorite(dragged, before: style.id)
                            return true
                        }
                }
            } header: {
                HStack {
                    Text("Favorites").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("Drag to reorder").font(.caption).foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
                .background(.bar)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .accessibilityLabel("Favorites, \(favorites.count) styles")
            }
        }
    }
}
