import SwiftUI

/// Shown over the dimmed grid while the folder is unavailable (drive unplugged, folder moved).
struct FolderStatusBanner: View {
    let folderName: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text("“\(folderName)” is unavailable")
                    .font(.headline)
                Text("Reconnect the drive or move the folder back. Your style choices are kept.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            ProgressView().controlSize(.small)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .padding(12)
        .accessibilityElement(children: .combine)
    }
}
