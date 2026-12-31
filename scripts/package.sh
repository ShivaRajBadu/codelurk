#!/bin/sh
# Makes everything for a new version, in dist: the disk image that people download with its checksum, and the zip and the
# signed file that installed copies use to update themselves. See docs/releasing.md.
set -eu
cd "$(dirname "$0")/.."
key="${CODELURK_KEY:-$HOME/.codelurk-release/main.key}"
[ -r "$key" ] || { echo "The key for signing is missing: $key" >&2; exit 1; }
scripts/build-app.sh --release
name="CodeLurk-$(cat VERSION)"
inside=$(mktemp -d)
trap 'rm -rf "$inside"' EXIT
cp -R dist/CodeLurk.app "$inside/"
ln -s /Applications "$inside/Applications"
rm -f "dist/$name"* dist/update.txt
hdiutil create -quiet -volname CodeLurk -srcfolder "$inside" -fs HFS+ -format ULMO "dist/$name.dmg"
ditto -c -k --keepParent dist/CodeLurk.app "dist/$name-update.zip"
swift scripts/sign-update.swift "$key" dist/CodeLurk.app "dist/$name-update.zip" dist/update.txt
(cd dist && shasum -a 256 "$name.dmg" > "$name.dmg.sha256" && cat "$name.dmg.sha256")
