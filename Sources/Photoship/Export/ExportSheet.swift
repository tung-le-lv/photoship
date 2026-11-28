import PhotoshipCore
import SwiftUI

/// Export settings (contracts/ui-commands.md#export-sheet-fr-021-to-fr-024). Starting the export
/// closes the sheet; progress is shown by `ExportProgressBar`, so browsing stays possible.
struct ExportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @ViewState private var destination: URL?
    @ViewState private var quality = Double(ExportSettings.defaultQuality)
    @ViewState private var removeLocation = false
    @ViewState private var loaded = false

    var body: some View {
        let plan = model.exportPlan
        VStack(alignment: .leading, spacing: 16) {
            Text("Export Styled Photos").font(.title3.weight(.semibold))

            LabeledContent("Destination") {
                HStack {
                    Text(destination?.path(percentEncoded: false) ?? "Not chosen")
                        .lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(destination == nil ? .secondary : .primary)
                        .frame(maxWidth: 280, alignment: .leading)
                    Button("Choose…") {
                        if let url = model.chooseExportDestination(initial: destination) { destination = url }
                    }
                }
            }

            LabeledContent("JPEG quality") {
                HStack {
                    Slider(value: $quality, in: Double(ExportSettings.qualityRange.lowerBound)...Double(ExportSettings.qualityRange.upperBound))
                        .frame(width: 200)
                        .accessibilityLabel("JPEG quality")
                    Text("\(Int(quality))").monospacedDigit().frame(width: 32, alignment: .trailing)
                }
            }

            Toggle("Remove location (GPS) from exported photos", isOn: $removeLocation)

            VStack(alignment: .leading, spacing: 4) {
                Text(plan.exportCount == 1 ? "Export 1 photo" : "Export \(plan.exportCount) photos").font(.headline)
                if plan.noStyleCount > 0 {
                    Text("\(plan.noStyleCount) selected \(plan.noStyleCount == 1 ? "photo has" : "photos have") no style and will be skipped")
                        .foregroundStyle(.secondary)
                }
                if plan.unreadableCount > 0 {
                    Text("\(plan.unreadableCount) can’t be opened and will be skipped").foregroundStyle(.secondary)
                }
                Text("Originals are never changed. Existing files are never overwritten.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Export") {
                    guard let destination else { return }
                    model.startExport(to: destination, quality: Int(quality), removeLocation: removeLocation)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(destination == nil || plan.exportCount == 0)
            }
        }
        .padding(20)
        .frame(width: 520)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            let defaults = model.settings.exportDefaults ?? ExportSettings()
            quality = Double(defaults.jpegQuality)
            removeLocation = defaults.removeLocation
            destination = defaults.destinationBookmark.flatMap { BookmarkStore.resolve($0)?.url }
        }
    }
}

/// Non-modal progress: "k of N", a bar and Cancel (FR-026).
struct ExportProgressBar: View {
    let job: ExportJob
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "square.and.arrow.up")
            VStack(alignment: .leading, spacing: 4) {
                Text(job.state == .cancelling ? "Cancelling…" : "Exporting \(job.completedCount) of \(job.totalCount)")
                    .font(.callout.weight(.medium)).monospacedDigit()
                ProgressView(value: Double(job.completedCount), total: Double(max(job.totalCount, 1)))
                    .frame(width: 220)
            }
            Button("Cancel") { model.cancelExport() }
                .disabled(job.state == .cancelling)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .shadow(radius: 4)
        .padding(16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Exporting \(job.completedCount) of \(job.totalCount)")
    }
}
