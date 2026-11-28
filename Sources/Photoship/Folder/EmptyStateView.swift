import PhotoshipCore
import SwiftUI

/// No folder, empty folder, and access-denied states (spec edge cases).
struct EmptyStateView: View {
    enum Kind {
        case noFolder
        case emptyFolder(name: String)
        case accessDenied(name: String)
    }

    let kind: Kind
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.title2.weight(.semibold))
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Button(buttonTitle) {
                if case .accessDenied = kind { model.chooseFolderAgain() } else { model.showOpenPanel() }
            }
            .keyboardShortcut(.defaultAction)
            .controlSize(.large)
            .padding(.top, 4)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var symbol: String {
        switch kind {
        case .noFolder: "photo.on.rectangle.angled"
        case .emptyFolder: "folder"
        case .accessDenied: "lock"
        }
    }

    private var title: String {
        switch kind {
        case .noFolder: "Open a Folder of Photos"
        case .emptyFolder(let name): "No Photos in “\(name)”"
        case .accessDenied(let name): "Can’t Open “\(name)”"
        }
    }

    private var message: String {
        switch kind {
        case .noFolder:
            "Photoship shows the photos in a folder on your Mac. Your originals are never changed."
        case .emptyFolder:
            "This folder has no supported photos. Photoship opens \(SupportedFormats.displayList) files directly inside the folder (not in subfolders)."
        case .accessDenied:
            "Photoship doesn’t have permission to read this folder. Choose it again to grant access, or check its permissions in Finder (File ▸ Get Info)."
        }
    }

    private var buttonTitle: String {
        switch kind {
        case .noFolder: "Open Folder…"
        case .emptyFolder: "Choose Another Folder…"
        case .accessDenied: "Choose Folder Again…"
        }
    }
}
