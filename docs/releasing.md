# Releasing a new version

1. Raise the number in `VERSION`, and in the download link in the README.
2. Run `scripts/test.sh`. Everything has to pass.
3. Run `scripts/package.sh`. It makes four files in `dist`:

   | File | For |
   | --- | --- |
   | `CodeLurk-<version>.dmg` | People who download the app |
   | `CodeLurk-<version>.dmg.sha256` | Its checksum |
   | `CodeLurk-<version>-update.zip` | Copies that update themselves |
   | `update.txt` | Tells those copies about the new version, and is signed |

4. Put all four on a GitHub release with the tag `v<version>`. Leave out `update.txt`, and nobody will get the update.
5. Open an older copy, choose **Check for Updates…**, and see that it works.

A release marked as a pre-release on GitHub isn't offered to installed copies.

## The keys

An installed copy only takes a new version whose `update.txt` was signed with one of our keys. So even someone who gets into
the GitHub account can't put a program on the Macs of everyone who uses CodeLurk.

- `~/.codelurk-release/main.key` signs every release. It never leaves that folder, and never belongs into this repository.
- `~/.codelurk-release/spare.key` is for a bad day. Keep it somewhere else, such as in a password manager.
- `Resources/update-keys.txt` holds the public halves. They are part of the app, and no secret.

**If the main key is lost,** sign the next release with the spare one: `CODELURK_KEY=<file> scripts/package.sh`. Make a new pair
with `swift scripts/sign-update.swift --new-key <file>`, and add its public half to the list in that same release.

**If the main key is stolen,** do the same, and take its public half off the list. Copies that have that release no longer
trust it.

**If both are lost,** installed copies can't update themselves any more. Everybody has to download the next version by hand.
