# CodeLurk

A small, fast, read-only code viewer for Mac, for reading and checking code that AI agents write.
Native Swift and AppKit. The only third-party part is the Mermaid script that draws diagrams.

- Folder tree, with syntax highlighting and Go to Symbol for more than 100 languages and file types, including code inside web
  pages, templates and Markdown
- Live view of changes: edited files are marked in the tree and listed under Changes, newest first, with how many
  lines changed. Lock files and other generated files come last, in a group of their own
- Shows exactly what changed since you last read a file, with or without git
- Compare with your last commit, the start of the branch, what isn't pushed yet or any commit, or look at one commit alone
- See a file's history and who changed a line, including which AI agent helped, and copy a web link to the lines
- Renamed and moved files show as one change
- The branch is in the title bar, and other worktrees can be opened from the menu
- Comment on lines and copy the comment, with file and line numbers, for your coding agent
- Changes shown inline or side by side, with the changed words marked and all places shown beside the scroll bar
- Tabs
- Shows characters that can't be seen, such as those that reverse text or have no width, and counts them above the file. Code
  can hide instructions or look different from what it does with them.
- Previews: Markdown, Mermaid diagrams, HTML, SVG, PDF, CSV and TSV tables, and images
- Go to definition, find uses, symbols in a file, back and forward
- Find a file by name, or search text across all files

## Build and open

    ./scripts/build-app.sh
    open -a "$PWD/dist/CodeLurk.app" ~/path/to/folder

Needs macOS 13 or later and Apple's Command Line Tools.

## The lurk command

Choose CodeLurk > Set Up Terminal Command. It copies one line to paste into Terminal, which links `lurk` into
`/usr/local/bin`. Then:

    lurk .
    lurk src/main.ts

## Shortcuts

| Keys | Action |
| --- | --- |
| ⌘O | Open a folder |
| ⌘P | Find a file by name |
| ⌘F | Find in the open file |
| ⇧⌘F | Search in all files, starting from the selected word |
| ⌘1 / ⌘2 | Files / Changes |
| ⌘-click or ⌃⌘J | Go to definition |
| ⇧⌘-click or ⌃⌘U | Find uses |
| ⇧⌘O | Go to a symbol in the file |
| ⌃G | Go to a line |
| ⌘[ / ⌘] | Back / forward |
| ⌘E | Comment on the selected lines for your agent |
| ⇧⌘E | Copy all comments added to the review |
| ⌥⌘D | Compare with the last commit, or the last read |
| ⇧⌘D | Choose what to compare with |
| ⌃⌘H | History of this file |
| ⌃⌘B | Who changed this line |
| ⇧⌘C | Copy a web link to the line |
| ⌥⌘C / ⌥⌘R | Copy path / show in Finder |
| ⌥⌘↓ / ⌥⌘↑ | Next / previous change, going on to the next file |
| ⌃⌘↓ / ⌃⌘↑ | Next / previous changed file |
| ⌘K / ⇧⌘K | Mark as read and open the next changed file / mark all as read |
| ⌥⌘K | Mark only the change at the cursor as read |
| ⌘D | Show or hide changes in the code |
| ⌥⌘S | Side by side |
| ⌃⌘W | Ignore changes in spaces and tabs |
| ⌥⌘U | Show only the changed parts of a file; click a row of unchanged lines to open it |
| ⌥Z | Wrap long lines |
| ⇧⌘M | Preview or source |
| ⌥⌘B | Open the page in your browser |
| ⌘T | Keep this tab open (or double-click it) |
| ⌃⇥ / ⌃⇧⇥ / ⌘W | Next / previous / close tab |
| ⌘L | Follow live edits: open each file as it is edited |
| ⌘B | Show or hide the sidebar |
| ⌘+ / ⌘− / ⌘0 | Text size |

## Previews

Markdown, SVG and tables open as a preview unless the file has unread changes; then the source comes first. HTML always
opens as source.

- Previews can't use the network, so opening a file never sends anything out. Pages that load fonts, styles or scripts
  from a CDN will look incomplete: press ⌥⌘B to open them in your browser.
- Markdown looks as it does on GitHub: task lists, notes, footnotes, tables, links to headings, and front matter as a small
  table. ⌘E comments on the formatted page too, and names the lines of the source.
- Mermaid diagrams show in Markdown and in `.mmd` and `.mermaid` files. They are drawn on your Mac by Mermaid, which is part
  of the app. Click a diagram or picture to zoom with +, − and 0; Escape goes back.
- HTML pages can use other files in the opened folder, except files that usually hold secrets, such as `.env`.
- Scripts in HTML pages run on macOS 14 and later. On macOS 13 pages are shown without them.
- Only finished pages can be previewed. React, Vue or template files need their own dev server.
- Tables show up to 100,000 rows and 200 columns. Click a heading to sort.

## How changes are tracked

When a folder opens, each file is cloned into `~/Library/Caches/CodeLurk`. On APFS disks clones share
storage with the original, so they take almost no space. Clones are deleted when the app closes, so unread
changes are not remembered between launches.

- `.env*`, `.pem`, `.key`, `.p12` and `.pfx` files are never copied. Changes to them are listed without a comparison.
- Files over 20 MB are listed when they change, but not displayed.
- Generated folders such as `node_modules`, `dist` and `.git` are not watched. The list is in `Workspace.swift`.
- Folders named in `.gitignore` are not watched either. Entries with wildcards are not applied.
- At most 100,000 files are tracked, starting from the top of the folder. Past that, edits are still listed but
  without a comparison, and the file finder does not include them. Open a project rather than a folder of projects.

Git comparisons list up to 2,000 commits and 5,000 changed files, and leave out edits inside submodules. Moved files
are paired up to 1,000 files, 2 MB each and 100 MB in all. Git is only read: nothing is fetched or written, and programs
named in the opened folder's own git settings are never started.

## Definitions and symbols

These come from keywords and the shape of the code, not a full language server. That keeps the app small and works in
every supported language without setup, but it can miss unusual code and it doesn't know about types: if two things
share a name, both are listed.

## Search

Finds plain text and ignores case unless you type a capital letter. It covers the same files that are tracked, so
`node_modules` and folders in `.gitignore` are left out, along with binary files and files over 20 MB. It lists the
first match on each line, up to 5,000 lines. Results are not updated as files change; press Return to search again.

## Tests

    ./scripts/test.sh

This opens the real window briefly. Pass a folder to save screenshots there.
