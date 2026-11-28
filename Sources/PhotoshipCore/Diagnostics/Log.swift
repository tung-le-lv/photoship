import os

/// Unified logging categories. The app writes no log files of its own (contracts/app-data.md).
public enum Log {
    public static let library = Logger(subsystem: Photoship.bundleIdentifier, category: "library")
    public static let imaging = Logger(subsystem: Photoship.bundleIdentifier, category: "imaging")
    public static let styles = Logger(subsystem: Photoship.bundleIdentifier, category: "styles")
    public static let export = Logger(subsystem: Photoship.bundleIdentifier, category: "export")
    public static let persistence = Logger(subsystem: Photoship.bundleIdentifier, category: "persistence")
}
