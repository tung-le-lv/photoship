import PhotoshipCore
import SwiftUI

/// The single-photo viewer (US1): fit/1:1 zoom, info overlay, ←/→ navigation, Esc back to grid.
struct PhotoViewerView: View {
    let photoID: PhotoID
    @Environment(AppModel.self) private var model
    @ViewState private var controller = ViewerController()
    @FocusState private var focused: Bool

    var body: some View {
        let photo = model.photo(photoID)
        ZStack(alignment: .bottom) {
            ZoomableImageView(
                image: controller.displayImage(mode: model.zoomMode, comparing: model.isComparing),
                pixelSize: CGSize(width: photo?.pixelWidth ?? 1, height: photo?.pixelHeight ?? 1),
                mode: model.zoomMode
            )
            if controller.failed || photo?.loadState == .unreadable {
                ContentUnavailableView("Can’t Open Photo", systemImage: "exclamationmark.triangle",
                                       description: Text("“\(photoID)” couldn’t be read. It may be damaged or in an unsupported format."))
            }
            if controller.isLoadingFull {
                ProgressView("Loading full resolution…")
                    .padding(10)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding()
            }
            if let photo {
                PhotoInfoBar(photo: photo, position: model.position(of: photoID).map { $0 + 1 }, total: model.photos.count)
            }
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { model.showAdjacent(-1); return .handled }
        .onKeyPress(.rightArrow) { model.showAdjacent(1); return .handled }
        .onKeyPress(.escape) { model.closeViewer(); return .handled }
        // Hold \ to show the original (FR-013).
        .onKeyPress(characters: ["\\"], phases: [.down, .repeat, .up]) { press in
            model.isComparing = press.phase != .up
            return .handled
        }
        .onChange(of: styleKey(photo), initial: true) {
            controller.renderStyle(model.assignments[photoID], mode: model.zoomMode, renderer: model.renderer)
        }
        .onDisappear { model.isComparing = false }
        .onAppear { focused = true }
        .task(id: photoKey(photo)) {
            guard let photo, let folder = model.folderURL else { return }
            await controller.load(photo, folder: folder)
            if model.zoomMode == .actual { controller.loadFullResolution(photo, folder: folder) }
        }
        .onChange(of: model.zoomMode) { _, mode in
            if mode == .actual, let photo, let folder = model.folderURL { controller.loadFullResolution(photo, folder: folder) }
        }
    }

    /// Re-render when the style, strength, zoom or base image changes.
    private func styleKey(_ photo: Photo?) -> String {
        let a = model.assignments[photoID]
        let base = controller.baseImage(for: model.zoomMode).map { "\($0.width)x\($0.height)" } ?? "none"
        return "\(photoKey(photo))|\(a?.styleID ?? "-")|\(a?.strength ?? -1)|\(base)"
    }

    private func photoKey(_ photo: Photo?) -> String {
        guard let photo else { return photoID }
        return "\(photo.fileName)|\(photo.fileSize)|\(photo.modifiedAt.timeIntervalSince1970)"
    }
}

/// File name, capture date, dimensions and camera (FR-006).
struct PhotoInfoBar: View {
    let photo: Photo
    let position: Int?
    let total: Int

    var body: some View {
        HStack(spacing: 16) {
            Text(photo.fileName).font(.headline).lineLimit(1)
            if let date = photo.captureDate {
                Label(date.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar")
            }
            if photo.pixelWidth > 0 {
                Label("\(photo.pixelWidth) × \(photo.pixelHeight)", systemImage: "aspectratio")
            }
            if let camera = photo.cameraModel {
                Label(camera, systemImage: "camera")
            }
            Spacer(minLength: 0)
            if let position {
                Text("\(position) of \(total)").foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .font(.callout)
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .padding(12)
        .accessibilityElement(children: .combine)
    }
}
