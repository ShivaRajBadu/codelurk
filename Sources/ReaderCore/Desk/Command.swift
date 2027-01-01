/// What the person can do with a key, a button or from a list of commands. What only one system has isn't among them.
/// On the Mac these are also the names of the actions in the menus.
public enum Command: String, CaseIterable {
    case nextChange, previousChange, nextChangedFile, previousChangedFile, markRead, markChangeRead, markAllRead
    case toggleChanges, toggleCompare, showComparisons, toggleSideBySide, toggleOnlyChanges, toggleSpaces, toggleFollow
    case writeNote, copyReview
    case goBack, goForward, nextTab, previousTab, keepTab, closeTab
    case showQuickOpen, showSearch, showSymbols, showGoToLine, goToDefinitionAtCursor, findUsesAtCursor, goToHidden
    case showHistory, showBlame, showWorktrees, copyPath, copyLink
    case showFiles, showChanged, togglePreview, collapse, expand, collapseAll, expandAll
    case toggleWrapping, biggerText, smallerText, defaultText
}

extension Desk {
    public func perform(_ command: Command) {
        switch command {
        case .nextChange: step(1); onUse?(.nextChange)
        case .previousChange: step(-1)
        case .nextChangedFile: stepFile(1)
        case .previousChangedFile: stepFile(-1)
        case .markRead: markRead()
        case .markChangeRead: markChangeRead()
        case .markAllRead: workspace?.markAllRead()

        case .toggleChanges: showsChanges.toggle(); reload()
        case .toggleCompare: compare(with: wanted == .lastCommit ? .lastRead : .lastCommit); view?.show(.changes)
        case .showComparisons: showComparisons()
        case .toggleSideBySide: choose { $0.sideBySide.toggle() }
        case .toggleOnlyChanges: choose { $0.onlyChanges.toggle() }
        case .toggleSpaces: choose { $0.ignoresSpaces.toggle() }
        case .toggleFollow: follows.toggle(); lastFollowed = Date(); view?.update()

        case .writeNote: writeNote(on: isPage ? nil : sheet.selectedLines(visible: rowsOnScreen))
        case .copyReview: copyReview()

        case .goBack: travel(from: \.back, to: \.forward)
        case .goForward: travel(from: \.forward, to: \.back)
        case .nextTab: switchTab(1)
        case .previousTab: switchTab(-1)
        case .keepTab: if let current { keep(current) }
        case .closeTab: if let current { close(current) } else { view?.closeWindow() }

        case .showQuickOpen: showQuickOpen()
        case .showSearch: showSearch()
        case .showSymbols: showSymbols()
        case .showGoToLine: showGoToLine()
        case .goToDefinitionAtCursor: useName(goToDefinition)
        case .findUsesAtCursor: useName(findUses)
        case .goToHidden: goToHidden()

        case .showHistory: showHistory()
        case .showBlame: showBlame()
        case .showWorktrees: showWorktrees()
        case .copyPath: if let current { view?.copy(current); notify("Path copied") }
        case .copyLink: copyLink()

        case .showFiles: view?.show(.files)
        case .showChanged: view?.show(.changes)
        case .togglePreview: togglePreview()
        case .collapse: collapse()
        case .expand: expand()
        case .collapseAll: collapseAll()
        case .expandAll: expandAll()

        // Text and code each remember their own choice.
        case .toggleWrapping: choose { if sheet.document.isProse { $0.wrapsText.toggle() } else { $0.wrapsCode.toggle() } }
        case .biggerText: setTextSize(options.textSize + 1)
        case .smallerText: setTextSize(options.textSize - 1)
        case .defaultText: setTextSize(Options().textSize)
        }
    }
    private func setTextSize(_ size: Double) { choose { $0.textSize = min(Options.textSizes.upperBound, max(Options.textSizes.lowerBound, size)) } }

    /// Whether a command would do something now.
    public func can(_ command: Command) -> Bool {
        switch command {
        case .nextChange, .previousChange, .nextChangedFile, .previousChangedFile: return !changes.isEmpty
        case .markRead, .markChangeRead: return comparison == .lastRead && current.map { changes[$0] != nil } ?? false
        case .markAllRead: return !unread.isEmpty
        case .toggleCompare, .showComparisons, .toggleFollow, .showQuickOpen, .showSearch, .showWorktrees: return workspace != nil
        case .writeNote, .showBlame, .showGoToLine, .goToDefinitionAtCursor, .findUsesAtCursor: return !sheet.rows.isEmpty
        case .copyReview: return !review.isEmpty
        case .goBack: return !back.isEmpty
        case .goForward: return !forward.isEmpty
        case .nextTab, .previousTab: return tabs.count > 1
        case .keepTab: return tabs.contains { $0.path == current && !$0.kept }
        case .showSymbols, .showHistory, .copyPath, .copyLink: return current != nil
        case .togglePreview: return current.flatMap { view?.pageKind($0) }?.hasSource ?? false
        case .collapse, .collapseAll: return hasCode && sheet.document.folding?.parts.isEmpty == false
        case .expand, .expandAll: return hasCode && !closed.isEmpty
        case .toggleWrapping: return hasCode
        case .toggleChanges, .toggleSideBySide, .toggleOnlyChanges, .toggleSpaces, .closeTab, .goToHidden, .showFiles, .showChanged, .biggerText, .smallerText, .defaultText: return true
        }
    }

    /// Whether something that can be switched on and off is on.
    public func isOn(_ command: Command) -> Bool {
        switch command {
        case .toggleChanges: return showsChanges
        case .toggleCompare: return wanted == .lastCommit
        case .toggleSideBySide: return options.sideBySide
        case .toggleOnlyChanges: return options.onlyChanges
        case .toggleSpaces: return options.ignoresSpaces
        case .toggleFollow: return follows
        case .togglePreview: return isPage
        case .toggleWrapping: return wraps
        default: return false
        }
    }
    /// Whether long lines of the open file go on below.
    public var wraps: Bool { sheet.document.isProse ? options.wrapsText : options.wrapsCode }
}

/// What keys are called in messages.
enum Keys {
    #if canImport(Darwin)
    static let showQuickOpen = "⌘P", writeNote = "⌘E", copyReview = "⇧⌘E", markRead = "⌘K"
    #else
    static let showQuickOpen = "Ctrl+P", writeNote = "Ctrl+E", copyReview = "Ctrl+Shift+E", markRead = "Ctrl+K"
    #endif
}
