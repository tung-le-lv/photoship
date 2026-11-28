import PhotoshipCore
import SwiftUI

/// The style panel (contracts/ui-commands.md#style-panel): Original plus every style with a
/// mini-preview of the current photo, a strength slider, and hold-to-compare.
struct StylePanelView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let targets = model.styleTargets
        let common = model.commonStyle
        VStack(alignment: .leading, spacing: 0) {
            header(targets: targets, common: common)
            Divider()
            if targets.isEmpty {
                ContentUnavailableView("No Photo Selected", systemImage: "photo",
                                       description: Text("Select photos in the grid or open one to try styles."))
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        StyleRow(styleID: nil, name: "Original", description: "No change; the photo as captured.",
                                 isActive: common == .some(nil), shortcut: nil)
                        ForEach(Array(model.catalog.styles.enumerated()), id: \.element.id) { index, style in
                            StyleRow(styleID: style.id, name: style.name, description: style.description,
                                     isActive: common == .some(style.id), shortcut: index < 9 ? "⌃\(index + 1)" : nil)
                        }
                    }
                    .padding(8)
                }
                Divider()
                footer
            }
        }
        .frame(minWidth: 240)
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

/// One style in the panel, with a mini-preview rendered from the current photo's thumbnail.
struct StyleRow: View {
    let styleID: StyleID?
    let name: String
    let description: String
    let isActive: Bool
    let shortcut: String?
    @Environment(AppModel.self) private var model
    @ViewState private var preview: CGImage?

    var body: some View {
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
            .padding(6)
            .contentShape(Rectangle())
            .background(isActive ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name). \(description)")
        .accessibilityAddTraits(isActive ? .isSelected : [])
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
