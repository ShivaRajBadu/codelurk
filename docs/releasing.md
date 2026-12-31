# Releasing a new version

1. Raise the number in `VERSION`, and in the download link in the README. It may only have numbers with dots between them.
2. Run `scripts/test.sh`. Everything has to pass.
3. Run `scripts/package.sh`. It makes four files in `dist`:

   | File | For |
   | --- | --- |
   | `CodeLurk-<version>.dmg` | People who download the app |
   | `CodeLurk-<version>.dmg.sha256` | Its checksum |
   | `CodeLurk-<version>-update.zip` | Copies that update themselves |
   | `update.txt` | Tells those copies about the new version, and is signed |

4. Put all four on a GitHub release with the tag `v<version>`. Every release needs an `update.txt`, because copies look for it in the
   newest one. If a release isn't meant for them, attach the `update.txt` of the release before.
5. Open a copy of the version before, choose **Check for Updates…**, and see that it works.

If something is wrong with a release, delete it on GitHub or mark it as a pre-release. Then nobody is offered it any more, and
copies that have fetched it but not put it in place yet drop it the next time they look.

## The keys

An installed copy only takes a new version whose `update.txt` was signed with a key it knows. So even someone who gets into the
GitHub account can't put a program on the Macs of everyone who uses CodeLurk.

- `~/.codelurk-release/main.key` signs every release. It never leaves that folder, except as a copy in a password manager, and
  never belongs into this repository.
- `~/.codelurk-release/spare.key` is for a bad day. Keep it only in a password manager.
- `Resources/update-keys.txt` holds the public halves. They are part of the app, and no secret.

**If the main key is lost,** the spare one takes its place for good, because copies out there know no other. Sign the next release
and all later ones with it. Make a new spare one with `swift scripts/new-key.swift <file>`, and put its public half into the list
instead of the lost one's.

**If the main key is stolen,** do the same at once. Copies that have that release no longer trust the stolen one.

**If both are lost,** installed copies can't update themselves any more. Everybody has to download the next version by hand.

To turn a key from the password manager into a file again, copy it there and run `umask 077; pbpaste > <file>`. Then
`CODELURK_KEY_FILE=<file> scripts/package.sh` signs with it.
