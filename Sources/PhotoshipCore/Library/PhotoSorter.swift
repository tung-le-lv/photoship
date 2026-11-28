import Foundation

/// Grid ordering (FR-003, data-model.md PhotoFolder.sortOrder). The order is total and stable:
/// ties break by file name using Finder-style comparison.
public enum PhotoSorter {
    public static func sorted(_ photos: [Photo], by order: PhotoSortOrder) -> [Photo] {
        photos.sorted { a, b in
            switch order {
            case .captureDateAscending:
                if a.sortDate != b.sortDate { return a.sortDate < b.sortDate }
            case .captureDateDescending:
                if a.sortDate != b.sortDate { return a.sortDate > b.sortDate }
            case .fileName:
                break
            }
            let byName = a.fileName.localizedStandardCompare(b.fileName)
            if byName != .orderedSame { return byName == .orderedAscending }
            return a.fileName < b.fileName
        }
    }
}
