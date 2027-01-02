# How CodeLurk works, and its limits

## Previews

Markdown, SVG and tables open as a preview, unless something in the file has changed; then the source comes first. HTML always
opens as source.

- Previews can't use the network, so opening a file never sends anything out. Pages that load fonts, styles or scripts
  from a CDN will look incomplete: press ⌥⌘B to open them in your browser.
- Markdown looks much as it does on GitHub: task lists, notes, footnotes, tables, links to headings, and front matter as a small
  table. Pictures from the web don't load, and maths and codes like `:tada:` stay as they were typed. ⌘E comments on the
  formatted page too, and names the lines of the source.
- Mermaid diagrams show in Markdown and in `.mmd` and `.mermaid` files. They are drawn on your Mac by Mermaid, which is part
  of the app. Click a diagram or picture to zoom with +, − and 0; Escape goes back.
- HTML pages can use other files in the opened folder, except files that usually hold secrets, such as `.env`.
- Scripts in HTML pages run on macOS 14 and later. On macOS 13 pages are shown without them.
- Only finished pages can be previewed. React, Vue or template files need their own dev server.
- Tables show up to 100,000 rows and 200 columns. Click a heading to sort.

## How changes are tracked

When a folder opens for the first time, each file is cloned into `~/Library/Caches/CodeLurk`. On APFS disks clones share
storage with the original, so they take almost no space. When you mark a file as read, its clone is replaced.

The clones stay when the folder closes, so next time it can show what changed since you last read each file. A clone holds on to
the space of the old version once the file changes or goes, so there are limits to what stays:

- Files over 2 MB aren't kept, and neither is anything above 200 MB in one folder. Changes to those are still listed later, but
  without a comparison.
- A folder is forgotten a month after you last opened it, or when 20 others came after it. Most go sooner if they are gone from
  your disk. CodeLurk sees to that a few seconds after it starts. **File > Open Recent > Clear Menu** forgets all folders that aren't
  open at once.
- If the same folder is open in two copies of the app, only the first one remembers, and the other one tells you.
- In folders with more than 100,000 files, changes made while CodeLurk was closed are only found in the first 100,000.

If the folder you opened can't be read for a while, because it was moved, its disk isn't connected or its permissions changed,
CodeLurk says so and keeps what it knows. Nothing in it counts as deleted, and when it's back, the list goes on from there. The same
goes for a folder inside it, but there CodeLurk doesn't say anything.

And in general:

- Files that usually hold secrets are never copied. Changes to them are listed without a comparison. These are `.env` files of all
  kinds, keys and certificates such as `.pem`, `.key`, `.p12` and `id_ed25519`, and files such as `.npmrc`, `.netrc`,
  `credentials.json` and `secrets.yml`. The list is in `Workspace.swift`.
- Files over 20 MB are listed when they change, but not displayed.
- Generated folders such as `node_modules`, `dist` and `.git` are not watched. The list is in `Workspace.swift`.
- Folders named in `.gitignore` are not watched either. Entries with wildcards are not applied.
- At most 100,000 files are tracked, starting from the top of the folder. Past that, edits are only listed while the folder is open
  and without a comparison, and the file finder does not include them. Open a project rather than a folder of projects.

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

## Talking to your agent

When you select something with the mouse, one line offers to talk about it. It leaves the keyboard alone, so copying works as always. It
opens when you type, click on it, or press Return or ⌘E. Escape sends it away, and what you wrote is there again when you select the same
lines. A right click opens it with everything else you can do there. If you don't want the line, switch it off with **View > Offer to
Comment When Selecting**.

You choose who gets your words, and CodeLurk remembers that. To find out who is there, it looks at the programs that run on your Mac in
the opened folder, in a folder around it or in one inside it:

- **Claude Code**, 2.1.224 or later, has an inbox for messages from other programs on the same Mac. CodeLurk puts your comment there.
  Claude Code treats it like a request from a teammate: it starts on it at once, or after the step it's at, and still asks for everything
  it normally asks for. If you've switched its permission prompts off, it asks you first whether it may take the message, and drops
  it after five minutes without an answer. You'll find its own answer in its own window.
- **Apps that take a prompt** open with your words in it, and nothing is sent before you press Return there. These are a new Claude Code
  session, Claude, Codex, Cursor, VS Code 1.140 or later, Zed, Antigravity 2.29 or later, and opencode 2. Your words are copied too, in
  case they don't show up there. A new Claude Code session gets no longer pieces of code, because Terminal would cut them off. It can
  look them up itself.
- **Other agents in a terminal,** such as Codex or Aider: your words are copied, and their window comes to the front.

Lines from files that usually hold secrets stay out of all this, and out of the copies too. Only the file and the line number are passed
on.

## Comments

Comments that you added to the review but didn't hand over yet are kept for a month, for each folder, with the lines they are about.
They are in CodeLurk's settings, and **Clear Menu** leaves them alone. Those on files that usually hold secrets are gone when the
folder closes, because they contain lines from them.

## Updates

CodeLurk asks if it may look for new versions. Unless you say yes, it never goes online by itself, and it asks twice at most. You
can change your mind in the menu of the gear, or look yourself with **Check for Updates…**.

- About once a day it gets one small file from this project's releases on GitHub, and about 4 MB more when there is a new version.
  In Low Data Mode it waits until you ask. It sends no cookies, no version, and nothing about you, your Mac or your code. GitHub
  sees your IP address, as it does with every download, and counts how often a file was downloaded.
- That file is signed with a key that isn't on GitHub. CodeLurk only takes a version that is newer, comes with a valid signature,
  and matches it byte for byte.
- A new version is fetched in the background, shows that it starts on your Mac, and then waits. When you quit, it changes places
  with the old one. That is a single step, or two where the disk or macOS doesn't allow that, so there is never half an app.
- The old version stays until the new one has run for ten seconds, or was closed as usual. If the new one ends twice before that,
  because it crashes for example, open CodeLurk once more. Then the old one is back, and tells you why.
- If CodeLurk crashes twice in a row and may look for updates, it does that first when you open it again, and puts a repaired
  version in place right away. That happens once in an hour. It takes ten seconds at most, or a minute if a new version is on its
  way.
- If it crashes twice in a row within a minute after you open it, it leaves your folders closed the next time, with or without
  updates. One of them may be the reason.
- Usually one line tells you once that a new version is ready. Only if yours has a serious bug, a card says so every day.
- If something goes wrong on the way, it tries again on two other days, and whenever you ask. If it gets no proper answer for a
  month, it says so.
- If we take a version back, copies that have only fetched it drop it. If yours already runs it, it stays until the next one comes
  out. When you turn updates off, what was only fetched goes as well.
- To go back to an older version, switch off **Update Automatically** in the menu of the gear first. Otherwise the new one is back a
  day later. Then quit, put CodeLurk in the Trash, and get the old one from
  [Releases](https://github.com/ShivaRajBadu/codelurk/releases). Just not 0.1.0 or 0.2.0, because those can delete files.
- It can't replace itself while it runs from the disk image, on a disk in a format for Windows, or where you aren't allowed to
  change apps. In Downloads, Documents and on the Desktop it doesn't try, because macOS would ask you for permission each time. In
  all these cases it tells you.
- After an update, macOS may ask again whether CodeLurk may open folders like Documents or Desktop. To macOS each version is a
  different app, as long as we don't have a paid Apple developer account.
- The first time a new version starts, macOS may ask Apple about it, as it does with every program that is new to your Mac.
- What you build yourself doesn't look for updates at all.

## Checking the download

Each release has a `.sha256` file for its disk image. Put it next to your download, and run this there to see whether that is whole:

```sh
shasum -a 256 -c CodeLurk-*.dmg.sha256
```

It comes from the same page, so it doesn't tell you whether you can trust us. For that, read the code and build it yourself.

## Removing it

Quit CodeLurk and put it in the Trash. What it remembers stays, in case you come back. To remove that too, paste this into Terminal:

```sh
rm -rf ~/Library/Caches/CodeLurk ~/Library/WebKit/io.github.shivarajbadu.codelurk
defaults delete io.github.shivarajbadu.codelurk
```

If you have set up the terminal command, `sudo rm /usr/local/bin/lurk` removes it.
