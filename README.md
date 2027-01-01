<div align="center">

<img src="docs/images/icon.png" width="128" alt="">

# CodeLurk

**The code editor that can’t edit.**<br>
Your AI writes. You lurk.

[**Download for Mac**](https://github.com/ShivaRajBadu/codelurk/releases/latest) · [Shortcuts](#shortcuts) · [How it works](docs/details.md)

macOS 13 or later · Apple chips and Intel · 2.7 MB

</div>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/changes-dark.png">
  <img src="docs/images/changes-light.png" alt="CodeLurk showing six files an agent just changed, with the changed words marked in the code">
</picture>

AI agents write most of the code now. Your job is to read it. For that you don’t need an editor with a hundred extensions.
You need to see **what changed, quickly, and understand it**.

CodeLurk is a small native Mac app that does only that. It looks like the editor you know, minus the editing. Open a folder,
let your agent work, and read along.

## Why you’ll like it

- **It knows what you’ve read.** Every file is compared with the last time *you* looked at it, not only with the last commit.
  Close it, let your agent work all night, and in the morning you’ll see what changed. It works without git too.
- **It’s live.** Edits show up while your agent is still typing. ⌘L follows along from file to file.
- **It talks back to your agent.** Comment on lines with ⌘E, then ⇧⌘E copies the whole review with file names and line numbers,
  ready to paste into Claude Code, Codex, Cursor or any other.
- **It can’t break anything.** There is no way to edit, and it never writes to your folder. (The first two versions had a bug
  there. [Please replace them](#install).)
- **It’s private.** No account and no tracking, and previews can’t reach the network. It goes online by itself only if you say
  yes: once a day it asks GitHub for a newer version, and gets it.

## Fast, with numbers

| | |
| :-- | --: |
| List a folder of 20,000 files | 0.04 s |
| Open a file | 0.08 s |
| Open a file of 60,000 lines | 0.07 s |
| Search all 20,000 files | 0.26 s |
| An agent’s edit, from disk to screen | 0.05 s |
| Memory with that folder open | 105 MB |

<sub>Measured on a Mac with an M5 chip. Run them yourself: `scripts/numbers.sh`.</sub>

## It’s them or me

CodeLurk doesn’t like to share a Mac with apps that can edit code. If it finds VS Code, Cursor, Zed, a JetBrains app or one of
their friends, it refuses to open until they’re gone.

<div align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/door-dark.png">
  <img src="docs/images/door-light.png" width="520" alt="A window that says: It’s them or me. It lists the editors on this Mac, each with a Move to Trash button. Below, a small link says: I’m keeping them. Let me in anyway">
</picture>
</div>

It’s a joke, and a harmless one. Nothing is removed unless you click that app’s button, apps only go to the Trash, your settings
and projects stay, and an app that is open is left alone. The small link lets you in with your editors, and it never asks again.

## Meet Kevin

Kevin is a pretend AI, and your first two minutes with CodeLurk. He writes real code into a practice folder while you watch,
makes everybody an admin, and tells you that you’re absolutely right. You learn everything you need by catching him.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/kevin-dark.png">
  <img src="docs/images/kevin-light.png" alt="Kevin has just let everybody log in as an admin, and a card asks you to tell him what you think">
</picture>

Already know him? He’s waiting under **Help > Meet Kevin**.

## A closer look

### Only what changed

⌥⌘U folds away everything else. Click a row to look behind it.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/only-changes-dark.png">
  <img src="docs/images/only-changes-light.png" alt="A long file reduced to the functions that changed">
</picture>

### Side by side

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/side-by-side-dark.png">
  <img src="docs/images/side-by-side-light.png" alt="The earlier and the current version of a file next to each other">
</picture>

### Collapse it to an outline

⌥⌘[ collapses the function you’re in, ⇧⌥⌘[ all of them. If something changed inside, the row says so.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/collapsed-dark.png">
  <img src="docs/images/collapsed-light.png" alt="A file with all functions collapsed to their first line">
</picture>

### Read the plan as well as the code

Markdown looks as it does on GitHub, Mermaid diagrams included. Also: HTML, SVG, PDF, tables and images.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/markdown-dark.png">
  <img src="docs/images/markdown-light.png" alt="A Markdown page with a diagram, a task list and a table">
</picture>

### See what others hide

Some characters are invisible to you, but not to a compiler or an AI. They can make code look like something it isn’t.
CodeLurk shows and counts them.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/hidden-characters-dark.png">
  <img src="docs/images/hidden-characters-light.png" alt="Hidden characters marked in the code, with a count above it">
</picture>

## And the rest

- Highlighting and symbols for **more than 100 languages and file types**, also inside web pages, templates and Markdown
- A small map of the whole file, coloured pairs of brackets, and lines that show the indentation
- Go to definition, find uses, symbols in a file, back and forward, tabs
- Find a file by name, or text in all files
- Compare with the last commit, the start of the branch, what isn’t pushed, or any commit
- History of a file, and who changed a line, **including which AI agent helped**
- Mark one change, one file or everything as read
- Renamed files show as one change, and lock files wait in a group of their own
- Light and dark, following your Mac

## Install

1. Download `CodeLurk-0.3.0.dmg` from [Releases](https://github.com/ShivaRajBadu/codelurk/releases/latest) and open it.
2. Drag CodeLurk to Applications.
3. Open it, and choose between your editors and us. **The first time, macOS will say that it can’t check the app**, because it isn’t registered with Apple yet. Close
   that message, go to **System Settings > Privacy & Security**, scroll down and choose **Open Anyway**.

You only do this once. CodeLurk asks if it may keep itself up to date. If you say yes, it gets each new version by itself (about
3 MB), and that moves in when you quit. They’re signed, so nobody else can slip you one. And if one crashes twice when you open it,
the old one is back at the third try. To look right away, choose **CodeLurk > Check for Updates…**.

**Do you have 0.1.0 or 0.2.0?** **CodeLurk > About CodeLurk** tells you. Please replace it now, by hand and for the last time. Those
versions have [a bug that can delete files](https://github.com/ShivaRajBadu/codelurk/releases/tag/v0.3.0), and they can’t update
themselves. Read what is still waiting and copy the comments you still need (⇧⌘E), because they forget both. Then quit, put the old
CodeLurk in the Trash, and follow the three steps above. Your settings stay.

To open folders from Terminal, choose **CodeLurk > Set Up Terminal Command** and paste the line it copies. Then:

```sh
lurk .              # this folder
lurk src/main.ts    # one file
```

<details>
<summary><b>Build it yourself</b></summary>

<br>You need Apple’s Command Line Tools (`xcode-select --install`), not the full Xcode.

```sh
git clone https://github.com/ShivaRajBadu/codelurk.git
cd codelurk
scripts/build-app.sh
open dist/CodeLurk.app
```

`scripts/test.sh` runs all checks. They use the real window, so you’ll see it for a moment. What you build yourself doesn’t update
itself, so your own changes are safe. How we make a release is in [docs/releasing.md](docs/releasing.md).

</details>

## A good way to use it

1. Open your project and press ⌘2 for the list of changes.
2. Let your agent work.
3. Press ⌥⌘↓ to go through the changes. It moves on to the next file by itself.
4. Something odd? Select it, press ⌘E and write what’s wrong.
5. All good? ⌘K marks the file as read and opens the next one.
6. ⇧⌘E copies your comments. Paste them to your agent, and repeat.

## Shortcuts

| Keys | Action |
| --- | --- |
| ⌘O | Open a folder |
| ⌘P | Find a file by name |
| ⇧⌘F | Search in all files, starting from the selected word |
| ⌘1 / ⌘2 | Files / Changes |
| ⌘-click or ⌃⌘J | Go to definition |
| ⌘E | Comment on the selected lines for your agent |
| ⇧⌘E | Copy all comments added to the review |
| ⌥⌘↓ / ⌥⌘↑ | Next / previous change, going on to the next file |
| ⌘K / ⇧⌘K | Mark as read and open the next changed file / mark all as read |
| ⌥⌘S | Side by side |
| ⌥⌘U | Show only the changed parts of a file; click a row of unchanged lines to open it |
| ⌥⌘[ / ⌥⌘] | Collapse / expand the function at the cursor (or click the arrow beside its line number) |
| ⇧⌥⌘[ / ⇧⌥⌘] | Collapse / expand everything |
| ⇧⌘M | Preview or source |
| ⌘L | Follow live edits: open each file as it is edited |

<details>
<summary><b>All the others</b></summary>

| Keys | Action |
| --- | --- |
| ⌘F | Find in the open file |
| ⇧⌘-click or ⌃⌘U | Find uses |
| ⇧⌘O | Go to a symbol in the file |
| ⌃G | Go to a line |
| ⌘[ / ⌘] | Back / forward |
| ⌥⌘D | Compare with the last commit, or the last read |
| ⇧⌘D | Choose what to compare with |
| ⌃⌘H | History of this file |
| ⌃⌘B | Who changed this line |
| ⇧⌘C | Copy a web link to the line |
| ⌥⌘C / ⌥⌘R | Copy path / show in Finder |
| ⌃⌘↓ / ⌃⌘↑ | Next / previous changed file |
| ⌥⌘K | Mark only the change at the cursor as read |
| ⌘D | Show or hide changes in the code |
| ⌃⌘W | Ignore changes in spaces and tabs |
| ⌥Z | Wrap long lines |
| ⌥⌘B | Open the page in your browser |
| ⌘T | Keep this tab open (or double-click it) |
| ⌃⇥ / ⌃⇧⇥ / ⌘W | Next / previous / close tab |
| ⌘B | Show or hide the sidebar |
| ⌘+ / ⌘− / ⌘0 | Text size |

</details>

## Good to know

- **Intel Macs:** the app is built for them, but so far only its inner workings have been tested there, not the window.
- **Mac only for now.** The app is built on Apple’s own frameworks, which is what keeps it small and fast.
- Definitions and symbols come from the shape of the code, not from a language server. That needs no setup in any language, but
  it can miss unusual code.
- If you try to type, the app will tell you no. Politely, most of the time.
- What you’ve read is remembered for a month after you last opened a folder. For that, copies of its files stay on your Mac, in
  `~/Library/Caches/CodeLurk`, but never of those that usually hold secrets, such as `.env`. **File > Open Recent > Clear Menu**
  throws them away, except for folders that are open. [This](docs/details.md#removing-it) removes everything.

More in [How it works](docs/details.md).

## Built with

Swift and AppKit, and one third-party part: [Mermaid](https://github.com/mermaid-js/mermaid), which draws the diagrams on your Mac.

## Licence

[MIT](LICENSE). Use it, change it, share it. Just don’t add editing.<br><sub>(You may. It’s the MIT licence. We’d just be sad.)</sub>
