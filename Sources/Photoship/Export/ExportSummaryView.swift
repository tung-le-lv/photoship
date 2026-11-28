import AppKit
import PhotoshipCore
import SwiftUI

/// Shown when an export ends (FR-026): exported, skipped and failed counts with reasons, and
/// "Show in Finder". Presented as a card over the window so it never blocks browsing or quitting.
struct ExportSummaryView: View {
    let job: ExportJob
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(job.state == .completed ? Color.primary : Color.orange)

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow { Text("Exported"); Text("\(job.exportedCount)").monospacedDigit() }
                GridRow { Text("Skipped"); Text("\(job.skippedItems.count)").monospacedDigit() }
                GridRow { Text("Failed"); Text("\(job.failedItems.count)").monospacedDigit() }
            }

            let problems = job.failedItems + job.skippedItems
            if !problems.isEmpty {
                List(problems) { item in
                    HStack {
                        Text(item.photoID).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(reason(item.state)).foregroundStyle(.secondary)
                    }
                }
                .frame(height: min(200, CGFloat(problems.count) * 26 + 12))
            }

            HStack {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([job.destination])
                }
                Spacer()
                Button("Done") { onDone() }
            }
        }
        .padding(20)
        .frame(width: 420)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .shadow(radius: 6)
        .padding(16)
    }

    private var title: String {
        switch job.state {
        case .completed: "Export Complete"
        case .cancelled: "Export Cancelled"
        default: "Export Stopped — \(job.fatalFailure?.message ?? "Error")"
        }
    }

    private var symbol: String {
        job.state == .completed ? "checkmark.circle" : "exclamationmark.triangle"
    }

    private func reason(_ state: ExportItemState) -> String {
        switch state {
        case .failed(let failure), .skipped(let failure): failure.message
        default: ""
        }
    }
}
