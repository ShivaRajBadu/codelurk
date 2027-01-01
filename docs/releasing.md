# Releasing a new version

1. In `VERSION`, raise the number in the first line, and say in the second line what is new, in at most 160 letters. Copies show
   that line to people before they update. Raise the number in the README's download link too. It may only have numbers with dots
   between them.
2. Write the notes for the release into a file outside this repository, commit everything else, and push it to `main`.
3. Run `scripts/release.sh "<title>" <file with the notes>`. It stops as soon as something isn't right.

   - It shows what is new since the last release, and runs `scripts/test.sh` and `scripts/package.sh`.
   - `scripts/try-update.sh` tries a whole update with the new app, still under another name: on quitting, with Restart Now, and
     with a version that crashes, so that the one before has to come back.
   - It publishes the release as a pre-release, which nobody is offered. An old copy then updates itself with it, and has to turn
     into exactly the app in `dist`.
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

**If something is wrong with a release,** mark it as a pre-release on GitHub, or delete it. Then nobody is offered it any more, and
copies that have fetched it but not put it in place yet drop it the next time they look.

## What later versions have to respect

Copies out there can't be changed any more, only replaced. So these have to stay as they are:

- **The address.** It is built into every copy. Never rename the GitHub account or this repository.
- **The form of `update.txt`.** The first line is a signature, and the rest is JSON with an entry for each system. Copies only look
  at the entry for their own, and skip what they don't know. So there is room for more.
- **The way back.** The old version leaves itself in `~/Library/Caches/CodeLurk/before`, with a note for the new one
  (`WayBack.swift`). If the new one ends twice right after its start, the old one returns. It then has to get along with the settings
  that the new one has written.
- **The name and the ID** of the app. Copies refuse anything else.
- **The first version that is signed with an Apple developer account:** macOS 14.0 to 14.3 may refuse to let an app replace another
  one that it has just started. Copies start the new version once to see whether it can. That is fine as long as neither has such a
  signature. Try it there before.

## The keys

An installed copy only takes a new version whose `update.txt` was signed with a key it knows. So even someone who gets into the
GitHub account can't put a program on the Macs of everyone who uses CodeLurk.

- `~/.codelurk-release/main.key` signs every release. It never leaves that folder, except as a copy in a password manager, and must
  never end up in this repository.
- `~/.codelurk-release/spare.key` is for a bad day. Keep it only in a password manager.
- `Resources/update-keys.txt` holds the public halves. They are part of the app, and no secret.

**If the main key is lost,** the spare one takes its place for good, because copies out there know no other. Sign the next release
and all later ones with it. Make a new spare one with `swift scripts/new-key.swift <file>`, and put its public half into the list
instead of the lost one's.

**If the main key is stolen,** do the same at once. Copies that have that release no longer trust the stolen one.

**If both are lost,** installed copies can't update themselves any more. Everybody has to download the next version by hand.

To turn a key from the password manager into a file again, copy it there and run `umask 077; pbpaste > <file>`. Then
`CODELURK_KEY_FILE=<file> scripts/package.sh` signs with it. Do that once before the first release that has a new spare key in its list,
and see that it says “Signed”. After that it is too late to find out that the key in the password manager is the wrong one.
