import Foundation

// Everything the core needs from the system it runs on. Each system has a file of its own next to this one, with the same
// `FolderWatcher`, `FileWatcher` and `System`.

/// What happened at a path, as far as the system says.
struct FileEvent: OptionSet {
    let rawValue: Int
    static let created = FileEvent(rawValue: 1), renamed = FileEvent(rawValue: 2), removed = FileEvent(rawValue: 4)
    static let isFolder = FileEvent(rawValue: 8)
    /// Something inside changed, but not everything was reported.
    static let lookInside = FileEvent(rawValue: 16)
    /// The watched folder itself was moved or deleted.
    static let rootChanged = FileEvent(rawValue: 32)
}
