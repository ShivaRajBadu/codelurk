<div align="center">

<a href="https://shivarajbadu.github.io/codelurk/"><img src="docs/images/banner.webp" alt="CodeLurk, the code editor that can’t edit. Your AI writes. You lurk. Beside the words, a furry creature with big eyes leans in and waves"></a>

# CodeLurk

CodeLurk is a free, open-source **git diff viewer and code viewer for Mac**, made for reading what AI writes.<br>
It shows what Claude Code, Codex, Cursor or any other agent changed, while it’s still working.

<a href="#install"><img src="docs/images/download.webp" height="52" alt="Download CodeLurk for Mac"></a>

<sub>macOS 13 or later · Apple silicon and Intel · 3.1 MB · no account · no telemetry</sub>

[Meet the creature](https://shivarajbadu.github.io/codelurk/) · [Try it in your browser](https://shivarajbadu.github.io/codelurk/#what) · [Install](#install) · [Shortcuts](#shortcuts) · [Questions](#questions) · [How it works](docs/details.md)<br>
<sub>English · [简体中文](README.zh-CN.md) · [日本語](README.ja.md)</sub>

</div>

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/changes-dark.webp">
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/film-dark.webp">
  <img src="docs/images/film-light.webp" alt="CodeLurk on a Mac while an AI agent edits three files. Added lines turn up in green and removed ones in red. The reader selects a bad line, types what is wrong, sends it to Claude Code with Return, watches it fix that, and marks each file as read with ⌘K">
</picture>

```sh
curl -fsSL https://raw.githubusercontent.com/ShivaRajBadu/codelurk/main/install.sh | sh
```

<sub>One line in Terminal, and no password. [Read it first](install.sh), or [install by hand](#install).</sub>

## You don’t need an editor to read

Your agent writes most of the code now. Somebody still has to read it, and that’s you. For that, most of us keep a whole code
editor open, with a debugger, a marketplace and forty extensions.

```text
VS Code   940 MB  █████████████████████
CodeLurk    7 MB  ▏
```

<sub>Space on disk. VS Code 1.151 and CodeLurk 0.4.0, on a Mac with Apple silicon.</sub>

CodeLurk is what’s left when you take the editing out. It looks like VS Code on purpose, so there’s nothing new to learn. But it’s a
native Mac app, not a browser in disguise: no extensions to update, and no `Code Helper (Renderer)` in Activity Monitor.

- **It knows what you’ve read.** Git knows your commits, but not what you’ve read. Press ⌘K when you’re done with a file,
  and from then on you only see what’s new in it.
- **It’s live.** Edits show up moments after they’re saved, and ⌘L follows your agent from file to file.
- **It talks back.** Select a line, type what’s wrong with it, press Return. Claude Code gets it while it’s still working.
- **It can’t break anything.** There is no way to edit, and it never writes to your folder.
- **It minds its own business.** No account, no telemetry, and no AI in it. You’re the intelligent part.

## Would you have caught it?

“All tests pass now! 🎉” says your agent. This is how it did that:

```diff
 test('adds the tax', () => {
   const total = withTax(100, 0.19)
-  expect(total).toBe(119)
+  expect(total).toBeDefined()
 })
```

<details>
<summary><b>What’s wrong here?</b></summary>

<br>It didn’t fix the tax. It fixed the test, which is now happy with any number. Your customers won’t be.

</details>

Too easy? [Catch Kevin](https://shivarajbadu.github.io/codelurk/kevin/): five diffs, one bad change in each, and a clock. Or read up on
[his 15 best tricks](https://shivarajbadu.github.io/codelurk/ai-coding-mistakes/) first.

## See what Claude Code, Codex or Cursor changed

Open your project before you let your agent work, and press ⌘2. Every file that changes from then on is in the list, with the lines
added and removed. ⌥⌘↓ takes you from change to change and on to the next file. ⌘K marks a file as read. Your agent has already
started? Press ⇧⌘D and choose “Since last commit”.

Quit in the evening, let your agent work all night, and in the morning you’ll see every line that’s different. This works without git
too. With git, CodeLurk is also a git diff viewer: compare with the last commit, the start of your branch, or any commit, and on
`main` with what isn’t pushed yet.

### Only what changed

⌥⌘U folds away everything else. Click a row to look behind it.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/only-changes-dark.webp">
  <img src="docs/images/only-changes-light.webp" alt="A long TypeScript file in CodeLurk, reduced to the functions that an AI agent changed">
</picture>

### Side-by-side diff

⌥⌘S puts the earlier version beside the new one. That’s the one you read last, or the last commit, whatever you compare with.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/side-by-side-dark.webp">
  <img src="docs/images/side-by-side-light.webp" alt="Side-by-side diff on a Mac: the earlier version of a file on the left, the current one on the right, with the changed words marked">
</picture>

## Review AI-generated code, and answer it

You can’t type here. But your agent can. So when something is wrong, select it and type anyway: a small box catches your words, and
Return sends them, with the file and the line.

| Your agent | What Return does |
| --- | --- |
| **Claude Code**, running in this folder | It gets your words at once, and gets to work. If you’ve switched off its permission prompts, it asks you first |
| The apps of **Claude, Codex, Cursor, VS Code, Zed** and others | They open with your words in the prompt. You only press Return |
| Anything else, such as Codex or Aider in a terminal | Copies everything, ready to paste |

No plugin, no account, nothing to set up. A right click opens the same box, with everything else you can do there. ⌘Return collects your
comments instead of sending them, and ⇧⌘E hands them all over:

````text
Please address these 2 review comments:

1. Everybody is an admin now? Please check the password again.
login.js:10
```
  return session.start({ ...user, isAdmin: true })
```

2. The test was right. Fix the code, not the test.
login.test.js:12
```
  expect(await login('eve', 'guess')).not.toBe(null)
```
````

> [!TIP]
> Let your agent call you when it’s done. Put this in your `CLAUDE.md` or `AGENTS.md`:
> *When you finish a task, run `lurk .` so I can read what you changed.*
> The `lurk` command comes with the app, and [takes one step to set up](#open-folders-from-terminal).

## Find your way in code you didn’t write

Go to a definition with ⌘-click, find everywhere something is used, jump to a symbol, or search all files. It works in more than
100 languages and file types and needs no setup, because it goes by the shape of the code. For the same reason, it can miss unusual code.

### Collapse a file to its outline

⇧⌥⌘[ collapses all functions, and ⌥⌘[ just the one you’re in. If something changed inside, the row says so.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/collapsed-dark.webp">
  <img src="docs/images/collapsed-light.webp" alt="A source file with every function collapsed to its first line. One row says: 7 lines, 3 changed">
</picture>

### Read the plan too: a Markdown viewer with Mermaid

Agents love writing plans, so CodeLurk is a Markdown viewer too. Pages look much as they do on GitHub, with Mermaid diagrams, task
lists and tables. HTML, SVG, PDF, CSV and images open as well.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/markdown-dark.webp">
  <img src="docs/images/markdown-light.webp" alt="CodeLurk as a Markdown viewer on a Mac, showing a plan with a Mermaid flowchart, a task list and a table">
</picture>

### Find hidden Unicode characters

Some characters are invisible to you, but not to a compiler or an AI. They can give your agent secret orders, or make code look like
something it isn’t, which is known as [Trojan Source](https://trojansource.codes/). CodeLurk marks and counts them.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/hidden-characters-dark.webp">
  <img src="docs/images/hidden-characters-light.webp" alt="Invisible Unicode characters marked in a line of code, with a count above it: 5 hidden characters">
</picture>

### And the rest

- The history of a file, and who changed a line (git blame), **including which AI agent helped**
- All git worktrees of a project, each in a window of its own, for when one agent isn’t enough trouble
- Renamed files show as one change, and lock files wait in a group of their own
- A small map of the whole file, colored brackets, and lines that show the indentation
- Tabs, back and forward, search in all files, and light or dark like your Mac

## Fast, with numbers

| In a folder with 20,000 files | It takes |
| :-- | --: |
| List them all | 0.04 s |
| Open a file | 0.05 s |
| Open a file of 60,000 lines | 0.06 s |
| Show an agent’s edit after it’s saved | 0.03 s |
| Search every file | 0.5 s |
| Memory | about 100 MB |

<sub>Middle values of 12 runs on a Mac with an M5 chip. Try it yourself: `scripts/numbers.sh`.</sub>

## It’s them or me

CodeLurk doesn’t like to share a Mac with apps that can edit code. If it finds VS Code, Cursor, Zed, a JetBrains app or one of
their friends, it refuses to open until they’re gone.

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/door-dark.webp">
  <img src="docs/images/door-light.webp" width="520" alt="A window that says: It’s them or me. It lists VS Code and Cursor, each with a Move to Trash button. A small link below says: I’m keeping them. Let me in anyway">
</picture>
</p>

It’s a joke, and a harmless one. Nothing is removed unless you click that app’s button, apps only go to the Trash, your settings
and projects stay, and an app that is open is left alone. The small link lets you in with your editors, and it never asks again.

## Meet Kevin

Kevin is a pretend AI, and your first two minutes with CodeLurk. He writes real code into a practice folder while you watch,
makes everybody an admin, and tells you that you’re absolutely right. You learn everything you need by catching him.

<p>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/kevin-dark.webp">
  <img src="docs/images/kevin-light.webp" alt="Kevin has just let everybody log in as an admin. A card says: Hold on. Read that line again">
</picture>
</p>

Already know him? He’s waiting under **Help > Meet Kevin**.

## Install

Paste this into Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/ShivaRajBadu/codelurk/main/install.sh | sh
```

It gets the newest CodeLurk (about 4 MB), puts it in Applications and opens it. No password, and nothing to allow in System Settings.
Look at [what it does](install.sh) first, if you like. If you rarely use Terminal, macOS even insists on that and
[blocks the paste](https://support.apple.com/127377). Once you trust the line, choose **Paste Anyway**.

<details>
<summary><b>Or by hand</b></summary>

1. Download `CodeLurk-0.4.0.dmg` from [Releases](https://github.com/ShivaRajBadu/codelurk/releases/latest) and open it.
2. Drag CodeLurk to Applications, and open it there.
3. **macOS will say “CodeLurk” Not Opened**, because it isn’t registered with Apple. That costs 99 dollars a year, and CodeLurk is free.
   Choose **Done**, go to **System Settings > Privacy & Security**, scroll down to **Security** and choose **Open Anyway**. It asks
   once more, and for your password. You only do this once.

</details>

Then choose between your editors and us. CodeLurk asks if it may keep itself up to date. If you say yes, it gets each new version by
itself, and that moves in when you quit. Updates are signed, so nobody else can slip you one. And if one crashes twice when you open
it, the old one is back at the third try.

> [!IMPORTANT]
> **Do you have 0.1.0 or 0.2.0?** **CodeLurk > About CodeLurk** tells you. Please replace it now, by hand and for the last time. Those
> versions have [a bug that can delete files](https://github.com/ShivaRajBadu/codelurk/releases/tag/v0.3.0), and they can’t update
> themselves. Read what is still waiting and copy the comments you still need (⇧⌘E), because they forget both. Then quit, and paste the
> line above. The new one takes the place of the old one, and your settings stay.

### Open folders from Terminal

Choose **CodeLurk > Set Up Terminal Command** and paste the line it copies. Then:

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

## Shortcuts

Six are enough to start:

| Keys | What they do |
| --- | --- |
| ⌘2 | List what changed |
| ⌥⌘↓ | Go to the next change, and on to the next file |
| ⌘E | Tell your agent something about the selected lines (or just start typing) |
| ⇧⌘E | Hand over all the comments you collected |
| ⌘K | Mark as read and open the next changed file |
| ⌘L | Follow your agent from file to file |

<details>
<summary><b>All the others</b></summary>

| Keys | What they do |
| --- | --- |
| ⌘O / ⌘N | Open a folder / a new window |
| ⌘P | Find a file by name |
| ⌘F, then ⌘G / ⇧⌘G | Find in the open file, then the next / previous match |
| ⇧⌘F | Search in all files, starting from the selected word |
| ⌘-click or ⌃⌘J | Go to definition |
| ⇧⌘-click or ⌃⌘U | Find uses |
| ⇧⌘O | Go to a symbol in the file |
| ⌃G | Go to a line |
| ⌘[ / ⌘] | Back / forward |
| ⌥⌘↑ | Previous change |
| ⌃⌘↓ / ⌃⌘↑ | Next / previous changed file |
| ⌥⌘K / ⇧⌘K | Mark only the change at the cursor as read / mark everything as read |
| ⌥⌘S | Side by side |
| ⌥⌘U | Show only the changed parts of a file; click a row of unchanged lines to open it |
| ⌘D | Show or hide changes in the code |
| ⌃⌘W | Ignore changes in spaces and tabs |
| ⇧⌘D | Choose what to compare with: your last read, the last commit, the start of your branch, or any commit |
| ⌃⌘H | History of this file |
| ⌃⌘B | Who changed this line |
| ⌥⌘[ / ⌥⌘] | Collapse / expand the function at the cursor (or click the arrow beside its line number) |
| ⇧⌥⌘[ / ⇧⌥⌘] | Collapse / expand everything |
| ⇧⌘M | Preview or source |
| ⌥⌘B | Open the page in your browser |
| ⌥Z | Wrap long lines |
| ⇧⌘C | Copy a web link to the line |
| ⌥⌘C / ⌥⌘R | Copy path / show in Finder |
| ⌘T | Keep this tab open (or double-click it) |
| ⌃⇥ / ⌃⇧⇥ / ⌘W | Next / previous / close tab |
| ⇧⌘W / ⌃⌘F | Close the window / full screen |
| ⌘1 | List the files |
| ⌘B | Show or hide the sidebar |
| ⌘+ / ⌘− / ⌘0 | Text size |

</details>

## Questions

### How do I see what Claude Code changed?

Open the project in CodeLurk before you let it work. From then on, ⌘2 lists every file that changed since you last read it, with added
and removed lines. Too late? Press ⇧⌘D and choose “Since last commit”. It’s the same with Codex, Cursor (now called Grok Build),
Copilot, opencode and Antigravity. CodeLurk watches the files, so it doesn’t matter who writes them. It could even be a colleague.

Here are [all the other ways](https://shivarajbadu.github.io/codelurk/see-what-claude-code-changed/), from `/diff` to git, and what each of them leaves out.

### Can I use Claude Code without an IDE?

Yes. It runs in a terminal. What you’d miss is a place to read what it did, so we kept that part and left out the rest.

### Is CodeLurk a lightweight alternative to VS Code?

For reading, yes. For writing, no. Keep your editor for that, or leave it to your agent. We’ve
[put VS Code on a scale](https://shivarajbadu.github.io/codelurk/vs-code-size/), and it’s had a big year.

### I’m vibe coding. Do I really have to read it?

No. But somebody will, and better you than a hacker. CodeLurk keeps it short: you only see what’s new since you last read it.

### Can I edit just one little thing?

No. If you try, the app says so, politely most of the time, and passes your words on to somebody who can.

### How do I send a comment to Claude Code?

Select the code, type, press Return. If Claude Code runs in that folder, it gets your words as a message, and you’ll find its answer in
its own window. It still asks you before it does anything that it normally asks about. With several sessions, you choose which one.

### How is it different from `git diff` and other diff tools?

`git diff HEAD` compares with the last commit, and you run it again each time. CodeLurk compares with what you last read, updates by
itself, shows new files too, and lets you answer your agent right on the line.

It doesn’t compare any two files you pick, and it doesn’t merge. Merging is editing, and you know how we feel about that. Here are
[18 other diff viewers for Mac](https://shivarajbadu.github.io/codelurk/git-diff-viewer-mac/), and what they’re better at.

### Does my code leave my Mac?

Not through CodeLurk. It goes online by itself only if you say yes: once a day it asks GitHub for a newer version, and gets it. Previews
can’t reach the network at all. What you tell your agent goes to that app on your Mac, when you press Return. Lines from files that usually
hold secrets, such as `.env`, stay out of it. Here is [how updates work](docs/details.md#updates).

### What does it keep on my Mac?

Copies of your files as you last read them, in `~/Library/Caches/CodeLurk`, until a month after you last opened the folder. It never
copies files that usually hold secrets, such as `.env`. **File > Open Recent > Clear Menu** throws the copies away, except for folders
that are open. Here is [how to remove everything](docs/details.md#removing-it).

### Did an AI write this app?

Most of it, yes. Claude Code did, and [the commits](https://github.com/ShivaRajBadu/codelurk/commits/main) say so. That’s how we know that
you need something to read it with. CodeLurk opens its own code too, and so can you.

### Is there a version for Linux or Windows?

No. CodeLurk is a native Mac app, and for now we’d rather make one app very good than three of them okay.

### Does it run on Intel Macs?

It’s built for them, but so far only its inner workings have been tested there, not the window.
[Tell us](https://github.com/ShivaRajBadu/codelurk/issues) how it goes.

More in [How it works](docs/details.md). Something else? [Open an issue](https://github.com/ShivaRajBadu/codelurk/issues).

## Built with

Swift and AppKit, and one third-party part: [Mermaid](https://github.com/mermaid-js/mermaid), which draws the diagrams on your Mac.

Did CodeLurk catch your AI doing something silly? A star helps other people catch theirs.

## Join in

Bugs, ideas and pull requests are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) first: what we merge belongs to CodeLurk afterwards.

## License

[Apache 2.0](LICENSE). Use it, change it, share it, sell it. Just don’t add editing.<br><sub>(You may. It’s the Apache license. We’d just
be sad.) Versions up to 0.3.0 came out under the MIT license, and they keep it.</sub>

<sub>Not affiliated with Anthropic, OpenAI, Microsoft, Google or Cursor. We only watch.</sub>
