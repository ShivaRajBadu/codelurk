# Releasing a new version

1. In `VERSION`, raise the number in the first line, and say in the second line what is new, in at most 160 letters. Copies show
   that line to people before they update. After 0.3.0 comes 0.3.1, 0.4.0 or 1.0.0. Raise the number in the README's download link
   too, and in the short ones, `README.zh-CN.md` and `README.ja.md`. These two also have to change when a shortcut or the way to
   install does.

   **If it repairs something that does harm,** such as files that get lost, add its number as a third line, and leave that line there
   from then on. Copies that are older than this number show a card every day until they are up to date, instead of one line once.
   Nobody should see that card for anything less.
2. If the window looks different now, make the pictures in the README again with `scripts/pictures.sh`. Write the notes for the
   release into a file outside this repository, each paragraph on one line, because GitHub breaks lines there where the file does.
   Each release is a page of its own in search engines. So the title says what's new in words that people would look for, and the
   first line says what CodeLurk is.
   Commit everything else, and push it to `main`.
3. Run `scripts/release.sh "<title>" <file with the notes>`, and leave this folder alone until it is done. It stops as soon as
   something isn't right.

   - It shows what is new since the last release, and runs `scripts/test.sh` and `scripts/package.sh`.
   - `scripts/try-update.sh` tries a whole update with the new app, still under another name: on quitting, with Restart Now, with a
     version that crashes, so that the one before has to come back, and with one that crashes until it has got its own repair.
   - It publishes the release as a pre-release, which nobody is offered. Then the version that people have now updates itself with
     it, and has to turn into exactly the app in `dist`.
   - Only then does it make the release the latest one, and tries the same with the address that everybody's copy asks.

   It needs the [GitHub CLI](https://cli.github.com), signed in to the account that owns this repository.
4. Once in a while, and always when the updater changed, do it the way people do: download the version before in a browser, move it
   to Applications, open it with **Open Anyway**, and choose **Check for Updates…**. macOS asks a person some questions there that no
   script can answer.

`scripts/package.sh` makes four files in `dist`, and all of them belong to the release:

| File | For |
| --- | --- |
| `CodeLurk-<version>.dmg` | People who download the app |
| `CodeLurk-<version>.dmg.sha256` | Its checksum |
| `CodeLurk-<version>-update.zip` | Copies that update themselves |
| `update.txt` | Tells those copies about the new version, and is signed |

Every release needs an `update.txt`. Copies look for it in the latest one, and without it nobody gets the update. If a release isn't
meant for them, attach the `update.txt` of the release before.

**If something is wrong with a release,** mark it as a pre-release on GitHub. Then the one before is the latest again, and nobody is
offered the bad one any more. Copies that have fetched it but not put it in place yet drop it the next time they look. Those that
already run it keep it, and only take a higher number. So repair it under a new one, never under the same.

0.1.0 and 0.2.0 have to stay pre-releases, because they can delete files. Nobody should ever be offered them again.

## What later versions have to respect

Copies out there can't be changed any more, only replaced. So these have to stay as they are:

- **The address.** It is built into every copy. Never rename the GitHub account or this repository.
- **The form of `update.txt`.** The first line is a signature, and the rest is JSON with an entry for each system. Copies only look
  at the entry for their own, and skip what they don't know. So there is room for more. How `contents` is counted
  (`Release.sum(of:)`) belongs to it.
  `install.sh` reads the same file. It is the line for Terminal in the README, and always the one that is on `main`. It looks at
  `version`, `needs`, `size`, `sha256` and `url`.
- **The answer to `--can-you-start`.** Copies ask a new version that before they make room for it.
- **The way back.** The old version leaves itself in `~/Library/Caches/CodeLurk/before`, with a note for the new one
  (`WayBack.swift`). If the new one ends twice right after its start, the old one returns. It then has to get along with the settings
  that the new one has written. It is the new one that does this, so every version has to begin with `Starts.begin()` and
  `WayBack.isTaken`, before anything that could go wrong.
- **People with an older macOS.** When a version needs a newer one than before, they only hear that it is out. To keep offering them
  the last one that runs there, leave that one in the entries `mac-arm64` and `mac-x64`, and give the later ones entries with other
  names, which that last one already has to ask for first.
- **The name and the ID** of the app. Copies refuse anything else.
- **The first version that is signed with an Apple developer account:** macOS 14.0 to 14.3 may refuse to let an app replace another
  one that it has just started. Copies start the new version once to see whether it can. That is fine as long as neither has such a
  signature. Try it there before.

## The keys

An installed copy only takes a new version whose `update.txt` was signed with a key it knows. So even someone who gets into the
GitHub account can't put a program on the Macs of everyone who uses CodeLurk.

- `~/.codelurk-release/main.key` signs every release. It never leaves that folder, except as a copy in a password manager, and must
  never end up in this repository.
- The spare key is for a bad day. Keep it only in a password manager. Who gets into that folder should not find both.
- `Resources/update-keys.txt` holds the public halves. They are part of the app, and no secret.

`swift scripts/new-key.swift <file>` makes a key and prints its public half. If there already is a key in that file, it only prints the
public half again. So that also shows whether a key is the one in the list.

**To keep a key in a password manager,** copy the one line that is in its file. To get it back into a file, copy that line and run
`(umask 077; pbpaste > <file>)`. Try that once, before you delete the file: the public half has to be the one in
`Resources/update-keys.txt`. On the day when you need it, it is too late to find out that it is the wrong one.

**If the main key is lost,** the spare one takes its place for good, because copies out there know no other. Sign the next release
and all later ones with it: put it where the main key was. Make a new spare one, and put its public half into the list instead of the
lost one's.

**If the main key is stolen,** do the same at once. Copies that have that release no longer trust the stolen one.

**If both are lost,** installed copies can't update themselves any more. Everybody has to download the next version by hand.
The ones that are left behind have to be added to the exceptions in `scripts/package.sh`.
