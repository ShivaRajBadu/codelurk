# How CodeLurk works, and its limits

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

## Collapsing

⇧⌥⌘[ collapses functions and leaves classes open, so a file turns into its own table of contents. A collapsed function says
how many lines in it have changed, and Next Change stops there. Lines with hidden characters are never collapsed or left out.
Going to a line or searching the file opens what is in the way.
