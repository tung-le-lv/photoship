import PhotoshipCore
import SwiftUI

/// The style panel (specs/002-genre-style-library/contracts/ui-commands-delta.md): header, search,
/// Original, Favorites, collapsible genre sections with mini-previews, then strength and compare.
struct StylePanelView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let targets = model.styleTargets
        let common = model.commonStyle
        VStack(alignment: .leading, spacing: 0) {
            header(targets: targets, common: common)
            SearchField()
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            Divider()
            if targets.isEmpty {
                ContentUnavailableView("No Photo Selected", systemImage: "photo",
                                       description: Text("Select photos in the grid or open one to try styles."))
            } else {
                styleList(common: common)
                Divider()
                footer
            }
        }
        .frame(minWidth: 240)
    }

    @ViewBuilder private func styleList(common: StyleID??) -> some View {
        let query = model.styleSearchText
        let searching = !StyleSearch.terms(query).isEmpty
        let sections = StyleSearch.sections(in: model.catalog, query: query)
        let showOriginal = StyleSearch.originalMatches(query)
        if searching && sections.isEmpty && !showOriginal {
            ContentUnavailableView {
                Label("No Styles Match “\(query)”", systemImage: "magnifyingglass")
            } actions: {
                Button("Clear Search") { model.styleSearchText = "" }
            }
            .frame(maxHeight: .infinity)
        } else {
            ScrollView {
                // Only rows on screen exist; each row's preview task is cancelled when it scrolls away.
                LazyVStack(alignment: .leading, spacing: 4, pinnedViews: .sectionHeaders) {
                    if showOriginal {
                        StyleRow(styleID: nil, name: "Original", description: "No change; the photo as captured.",
                                 isActive: common == .some(nil), shortcut: nil)
                    }
                    if !searching {
                        FavoritesSection(common: common)
                    }
                    ForEach(sections) { section in
                        // Sections with matches always show while searching (FR-008).
                        let collapsed = !searching && model.isCollapsed(section.genre.id)
                        Section {
                            if !collapsed {
                                ForEach(section.styles) { style in
                                    StyleRow(styleID: style.id, name: style.name, description: style.description,
                                             isActive: common == .some(style.id), shortcut: nil)
                                }
                            }
                        } header: {
                            GenreHeader(genre: section.genre, count: section.styles.count, collapsed: collapsed,
                                        collapsible: !searching) { model.toggleCollapsed(section.genre.id) }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
            .accessibilityLabel(searching ? "\(sections.reduce(0) { $0 + $1.styles.count }) styles" : "Styles")
        }
    }

    private func header(targets: Set<PhotoID>, common: StyleID??) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Styles").font(.headline)
            Group {
                if targets.count == 1, let id = targets.first {
                    Text(id)
                } else if targets.count > 1 {
                    Text("\(targets.count) photos" + (common == nil ? " · Multiple" : ""))
                } else {
                    Text("Nothing selected")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .padding(12)
    }

    @ViewBuilder private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.targetsHaveStyle {
                StrengthControl()
            }
            Text("Hold to Compare")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(model.isComparing ? Color.accentColor.opacity(0.3) : Color.secondary.opacity(0.15),
                            in: RoundedRectangle(cornerRadius: 6))
                .onLongPressGesture(minimumDuration: 0, maximumDistance: 50, pressing: { model.isComparing = $0 }, perform: {})
                .help("Shows the original while pressed. Shortcut: hold \\ in the viewer.")
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Hold to compare with the original")
                .disabled(model.viewedPhotoID == nil)
                .opacity(model.viewedPhotoID == nil ? 0.5 : 1)
        }
        .padding(12)
    }
}

/// Search field: filters as you type; Esc or the clear button empties it (FR-008, FR-009).
struct SearchField: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search styles", text: $model.styleSearchText)
                .textFieldStyle(.plain)
                .onExitCommand { model.styleSearchText = "" }
                .accessibilityLabel("Search styles")
            if !model.styleSearchText.isEmpty {
                Button { model.styleSearchText = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
    }
}

/// A pinned, collapsible genre header (FR-002, FR-007).
struct GenreHeader: View {
    let genre: Genre
    let count: Int
    var collapsed = false
    var collapsible = true
    var toggle: () -> Void = {}

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                if collapsible {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .rotationEffect(.degrees(collapsed ? 0 : 90))
                        .foregroundStyle(.secondary)
                }
                Text(genre.name).font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(count)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!collapsible)
        .background(.bar)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isHeader)
        .accessibilityLabel("\(genre.name), \(count) styles")
        .accessibilityValue(collapsible ? (collapsed ? "Collapsed" : "Expanded") : "")
        .accessibilityAction { toggle() }
    }
}

/// 0–100 strength slider, one undo step per drag (FR-016).
struct StrengthControl: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let value = Double(model.targetStrength ?? StyleAssignment.defaultStrength)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Strength")
                Spacer()
                Text("\(Int(value))").monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.callout)
            Slider(value: Binding(
                get: { value },
                set: { model.setStrength(Int($0.rounded()), undoable: false) }
            ), in: 0...100) { editing in
                if editing { model.beginStrengthDrag() } else { model.endStrengthDrag() }
            }
            .accessibilityLabel("Style strength")
            .accessibilityValue("\(Int(value)) percent")
        }
    }
}

/// One style: mini-preview (rendered from the current photo's thumbnail), name, description,
/// active checkmark, optional ⌃n badge, and a star to mark it as a favorite (FR-011).
struct StyleRow: View {
    let styleID: StyleID?
    let name: String
    let description: String
    let isActive: Bool
    let shortcut: String?
    @Environment(AppModel.self) private var model
    @ViewState private var preview: CGImage?

    var body: some View {
        HStack(spacing: 4) {
            Button { model.applyStyle(styleID) } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.15))
                        if let preview {
                            Image(decorative: preview, scale: 2).resizable().scaledToFill()
                        }
                    }
                    .frame(width: 64, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(name).font(.body.weight(.medium))
                            Spacer(minLength: 4)
                            if let shortcut { Text(shortcut).font(.caption).foregroundStyle(.tertiary) }
                        }
                        Text(description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Image(systemName: "checkmark").opacity(isActive ? 1 : 0).foregroundStyle(Color.accentColor)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(name). \(description)")
            .accessibilityAddTraits(isActive ? .isSelected : [])

            if let styleID {
                let favorite = model.isFavorite(styleID)
                Button { model.toggleFavorite(styleID) } label: {
                    Image(systemName: favorite ? "star.fill" : "star")
                        .foregroundStyle(favorite ? Color.yellow : Color.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(favorite ? "Remove from Favorites" : "Add to Favorites")
                .accessibilityLabel(favorite ? "Remove \(name) from Favorites" : "Add \(name) to Favorites")
            } else {
                Color.clear.frame(width: 22, height: 22)
            }
        }
        .padding(6)
        .background(isActive ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .task(id: previewKey) { await loadPreview() }
    }

    private var sourcePhoto: Photo? {
        let id = model.viewedPhotoID ?? model.styleTargets.sorted().first
        return id.flatMap { model.photo($0) }
    }

    private var previewKey: String {
        guard let photo = sourcePhoto else { return "none" }
        return "\(photo.fileName)|\(photo.modifiedAt.timeIntervalSince1970)|\(styleID ?? "original")"
    }

    private func loadPreview() async {
        guard let photo = sourcePhoto, photo.loadState != .unreadable, let folder = model.folderURL else {
            preview = nil
            return
        }
        let style = styleID.map { StyleAssignment(photoID: photo.fileName, styleID: $0) }
        let image = await model.thumbnails.thumbnail(for: photo, in: folder, maxPixelSize: 192, style: style)
        guard !Task.isCancelled else { return }
        preview = image
    }
}
