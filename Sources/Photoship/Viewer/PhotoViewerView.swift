import AppKit
import PhotoshipCore
import SwiftUI

/// The single-photo viewer (US1): the photo alone, with ‹ › on its sides (also ←/→), ⓘ for the
/// Info panel (also ⌘I) and ✕ back to the grid (also Esc). Fit/1:1 zoom as before.
struct PhotoViewerView: View {
    let photoID: PhotoID
    @Environment(AppModel.self) private var model
    @ViewState private var controller = ViewerController()
    @ViewState private var hovering = false
    @FocusState private var focused: Bool

    var body: some View {
        let photo = model.photo(photoID)
        HStack(spacing: 0) {
            ZStack {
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
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .padding()
                }
                navigationArrows
                // ✕ on top, then ⓘ (hidden while the Info panel is open; it has its own ✕), then 🗑.
                VStack(spacing: 8) {
                    CloseButton(help: "Back to grid (Esc)") { model.closeViewer() }
                    if !model.showInfoPanel {
                        RoundIconButton(systemImage: "info", help: "Info (⌘I)", accessibilityLabel: "Info") {
                            withAnimation(.easeOut(duration: 0.2)) { model.showInfoPanel = true }
                        }
                    }
                    // Acts on the photo on screen *when pressed* (model state), never a captured ID:
                    // a stale ID here once tried to trash the photo already trashed.
                    RoundIconButton(systemImage: "trash", help: "Move to Trash (⌫)", accessibilityLabel: "Move to Trash") {
                        model.moveToTrash()
                    }
                    // The Delete key, wherever focus is in the window (e.g. after clicking the photo).
                    // Not while the style panel is open: its search field needs ⌫ for typing.
                    .modifier(DeleteKeyShortcut(enabled: !model.showStylePanel))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(12)
            }
            .onHover { hovering = $0 }
            if model.showInfoPanel, let photo {
                PhotoInfoPanel(photo: photo, folder: model.folderURL) {
                    withAnimation(.easeOut(duration: 0.2)) { model.showInfoPanel = false }
                }
                .frame(width: 320)
                .transition(.move(edge: .trailing))
            }
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { model.showAdjacent(-1); return .handled }
        .onKeyPress(.rightArrow) { model.showAdjacent(1); return .handled }
        .onKeyPress(.escape) { model.closeViewer(); return .handled }
        .onKeyPress(.delete) { model.moveToTrash(); return .handled }
        .onKeyPress(.deleteForward) { model.moveToTrash(); return .handled }
        // Hold \ to show the original (FR-013).
        .onKeyPress(characters: ["\\"], phases: [.down, .repeat, .up]) { press in
            model.isComparing = press.phase != .up
            return .handled
        }
        .onChange(of: styleKey(photo), initial: true) {
            controller.renderStyle(model.assignments[photoID], mode: model.zoomMode, renderer: model.renderer)
        }
        .onDisappear { model.isComparing = false }
        .onAppear {
            focused = true
            #if DEBUG
            // -PhotoshipViewerHover YES shows the ‹ › arrows without a pointer (snapshots).
            if UserDefaults.standard.bool(forKey: "PhotoshipViewerHover") { hovering = true }
            #endif
        }
        .task(id: photoKey(photo)) {
            guard let photo, let folder = model.folderURL else { return }
            await controller.load(photo, folder: folder)
            // Next two and previous one, so stepping (and trashing) never waits on the disk.
            if let index = model.position(of: photoID) {
                let order = model.timelineOrder
                let neighbours = [index + 1, index - 1, index + 2].filter(order.indices.contains).compactMap { model.photo(order[$0]) }
                controller.prefetch(neighbours, current: photo, folder: folder)
            }
            if model.zoomMode == .actual { controller.loadFullResolution(photo, folder: folder) }
        }
        .onChange(of: model.zoomMode) { _, mode in
            if mode == .actual, let photo, let folder = model.folderURL { controller.loadFullResolution(photo, folder: folder) }
        }
    }

    /// ‹ and › at the photo's sides, shown while the pointer is over the photo; hidden at the ends.
    private var navigationArrows: some View {
        let index = model.position(of: photoID)
        let hasPrevious = (index ?? 0) > 0
        let hasNext = index.map { $0 + 1 < model.photos.count } ?? false
        return HStack {
            if hasPrevious {
                RoundIconButton(systemImage: "chevron.left", size: 44, help: "Previous photo (←)",
                                accessibilityLabel: "Previous photo") { model.showAdjacent(-1) }
            }
            Spacer()
            if hasNext {
                RoundIconButton(systemImage: "chevron.right", size: 44, help: "Next photo (→)",
                                accessibilityLabel: "Next photo") { model.showAdjacent(1) }
            }
        }
        .padding(.horizontal, 16)
        .opacity(hovering ? 1 : 0)
        .animation(.easeOut(duration: 0.15), value: hovering)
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

/// The Info panel beside the photo: when it was taken, the camera and exposure, the file, the
/// style applied, and where it was taken. Camera and location are read from the file when the
/// panel shows a photo; nothing leaves the Mac (Open in Maps is the user's choice).
struct PhotoInfoPanel: View {
    let photo: Photo
    let folder: URL?
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @ViewState private var details: PhotoDetails?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)) }
                    .buttonStyle(.plain)
                    .help("Hide info (⌘I)")
                    .accessibilityLabel("Close info")
                Text("Info").font(.title2)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 18)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Details").font(.subheadline).foregroundStyle(.secondary)
                    dateRow
                    if let details, let camera = details.cameraName {
                        row("camera.aperture", camera, lines: [details.exposureSummary, details.lensModel])
                    }
                    row("photo", photo.fileName, lines: [fileLine, rawLine])
                    styleRow
                    if let details, let coordinates = details.coordinateText, let lat = details.latitude, let lon = details.longitude {
                        row("mappin.and.ellipse", coordinates, lines: []) {
                            Button("Open in Maps") {
                                if let url = URL(string: "maps://?ll=\(lat),\(lon)&q=\(photo.fileName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "Photo")") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            .buttonStyle(.link)
                        }
                    }
                    if let folder {
                        row("folder", folder.lastPathComponent,
                            lines: [(folder.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath]) {
                            Button("Show in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([folder.appendingPathComponent(photo.fileName)])
                            }
                            .buttonStyle(.link)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .underPageBackgroundColor))
        .task(id: photo.fileName + "|\(photo.modifiedAt.timeIntervalSince1970)") {
            details = nil
            guard let folder else { return }
            let url = folder.appendingPathComponent(photo.fileName)
            details = await Task.detached(priority: .userInitiated) { PhotoDetails.read(url) }.value
        }
    }

    // MARK: Rows

    /// "28 Sep 2026", then "Mon, 8:35 AM  GMT+07:00" in the time zone
    /// the photo was taken in.
    @ViewBuilder private var dateRow: some View {
        if let (day, time) = captureText {
            row("calendar", day, lines: [time])
        } else {
            row("calendar", "No capture date", lines: ["Modified " + photo.modifiedAt.formatted(date: .abbreviated, time: .shortened)])
        }
    }

    private var captureText: (day: String, time: String)? {
        guard let date = photo.captureDate else { return nil }
        let zone = photo.captureUTCOffset.flatMap { TimeZone(secondsFromGMT: $0) } ?? .current
        // Always with the year, e.g. "28 Nov 2026".
        let day = date.formatted(Date.FormatStyle(timeZone: zone).month(.abbreviated).day().year())
        var time = date.formatted(Date.FormatStyle(timeZone: zone).weekday(.abbreviated).hour().minute())
        if let offset = photo.captureUTCOffset { time += "   " + PhotoDetails.utcOffsetText(offset) }
        return (day, time)
    }

    private var fileLine: String {
        var parts: [String] = []
        if let mp = PhotoDetails.megapixels(width: photo.pixelWidth, height: photo.pixelHeight) { parts.append(mp) }
        if photo.pixelWidth > 0 { parts.append("\(photo.pixelWidth) × \(photo.pixelHeight)") }
        parts.append(photo.format.rawValue.uppercased())
        parts.append(ByteCountFormatter.string(fromByteCount: photo.fileSize, countStyle: .file))
        return parts.joined(separator: "   ")
    }

    /// "+ DSCF0001.RAF (RAW, 33.4 MB)" for a RAW+JPEG pair.
    private var rawLine: String? {
        guard !photo.companions.isEmpty, let folder else { return nil }
        return photo.companions.map { name in
            let size = (try? folder.appendingPathComponent(name).resourceValues(forKeys: [.fileSizeKey]))?.fileSize
            return "+ \(name)" + (size.map { " (RAW, \(ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file)))" } ?? " (RAW)")
        }.joined(separator: "\n")
    }

    @ViewBuilder private var styleRow: some View {
        if let assignment = model.assignments[photo.fileName] {
            let name = model.catalog.style(assignment.styleID)?.name ?? assignment.styleID
            let family = model.catalog.genre(of: assignment.styleID)?.name
            row("camera.filters", name, lines: [[family, "Strength \(assignment.strength)%"].compactMap { $0 }.joined(separator: "   ")]) {
                Button("Clear Style") { model.removeStyle(from: [photo.fileName]) }
                    .buttonStyle(.link)
                    .help("Back to the original (⌘⌫)")
            }
        } else {
            row("camera.filters", "Original", lines: ["No style applied"])
        }
    }

    private func row(_ icon: String, _ title: String, lines: [String?]) -> some View {
        row(icon, title, lines: lines) { EmptyView() }
    }

    private func row<Extra: View>(_ icon: String, _ title: String, lines: [String?], @ViewBuilder extra: () -> Extra) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .frame(width: 24)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body).textSelection(.enabled)
                ForEach(lines.compactMap { $0 }, id: \.self) { line in
                    Text(line).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                        .lineLimit(2).truncationMode(.middle)
                }
                extra()
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Gives a button the plain Delete key (⌫) as its shortcut when enabled.
private struct DeleteKeyShortcut: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled { content.keyboardShortcut(.delete, modifiers: []) } else { content }
    }
}
