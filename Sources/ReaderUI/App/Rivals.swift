import AppKit

/// Another app that can edit code. The horror.
struct Rival: Equatable {
    let name: String, url: URL, remark: String
}

/// The joke at the door: CodeLurk won’t move in with apps that can edit. What it does is real, so it keeps to three rules:
/// nothing happens without a click on that very app, apps only go to the Trash, and there is always a way past.
struct Rivals {
    /// By the ID that each maker gave its app, so nothing else can be taken for one. Xcode isn’t here on purpose: people
    /// need its tools to build software.
    static let known: [(id: String, remark: String)] = [
        ("com.microsoft.VSCode", "Has been seen editing. In public."),
        ("com.microsoft.VSCodeInsiders", "Like the other one, but earlier."),
        ("com.vscodium", "Edits, but on principle."),
        ("com.todesktop.230313mzl4w4u92", "Named after the thing it types with."),
        ("com.exafunction.windsurf", "Should be at the beach."),
        ("dev.zed.Zed", "Fast. We respect that. Still edits."),
        ("dev.zed.Zed-Preview", "Edits from the future."),
        ("com.sublimetext.4", "Has been evaluating you for free since 2008."),
        ("com.sublimetext.3", "A classic. Classics edit too."),
        ("com.panic.Nova", "Pretty. Pretty editable."),
        ("com.barebones.bbedit", "Says “edit” right on the box."),
        ("com.coteditor.CotEditor", "Small, cute, and it edits."),
        ("com.macromates.TextMate", "Old friends can edit too."),
        ("com.trae.app", "Edits while you look away."),
        ("dev.kiro.desktop", "Writes a plan first. Then edits."),
        ("com.google.antigravity", "What goes up must be edited."),
        ("com.google.android.studio", "A whole studio, just for editing."),
        ("com.jetbrains.intellij", "Knows a lot. Mostly about editing."),
        ("com.jetbrains.intellij.ce", "Edits with the whole community."),
        ("com.jetbrains.WebStorm", "Storms in and edits."),
        ("com.jetbrains.pycharm", "Charming. Don’t fall for it."),
        ("com.jetbrains.pycharm.ce", "Charming, and free. Careful."),
        ("com.jetbrains.goland", "Go. Land somewhere else."),
        ("com.jetbrains.PhpStorm", "There is a storm. It edits."),
        ("com.jetbrains.rubymine", "Mine? Ours. No editing."),
        ("com.jetbrains.rider", "Rides in, edits, rides out."),
        ("com.jetbrains.CLion", "A lion that edits."),
        ("com.jetbrains.rustrover", "Good dog. Bad habit."),
    ]

    var find: () -> [Rival]
    var isOpen: (Rival) -> Bool
    /// Moves an app to the Trash. Gives the reason if that didn’t work.
    var remove: (Rival, @escaping (Error?) -> Void) -> Void

    static let real = Rivals(
        find: {
            // Only apps that are installed. Not a copy on a backup disk or in the Trash.
            let folders = FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask]).map { $0.standardizedFileURL.path + "/" }
            return known.flatMap { app in
                NSWorkspace.shared.urlsForApplications(withBundleIdentifier: app.id).filter { u in folders.contains { u.standardizedFileURL.path.hasPrefix($0) } }
                    .map { Rival(name: FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: ""), url: $0, remark: app.remark) }
            }
        },
        isOpen: { r in NSWorkspace.shared.runningApplications.contains { $0.bundleURL?.standardizedFileURL == r.url.standardizedFileURL } },
        remove: { r, done in NSWorkspace.shared.recycle([r.url]) { _, error in DispatchQueue.main.async { done(error) } } }
    )
}
