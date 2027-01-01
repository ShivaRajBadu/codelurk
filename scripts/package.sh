#!/bin/sh
# Makes everything for a new version, in dist: the disk image that people download with its checksum, and the zip and the
# signed file that installed copies use to update themselves. See docs/releasing.md.
set -eu
cd "$(dirname "$0")/.."
key="${CODELURK_KEY_FILE:-$HOME/.codelurk-release/main.key}"
[ -r "$key" ] || { echo "There is no key for signing. CODELURK_KEY_FILE says in which file it is." >&2; exit 1; }
version=$(head -n 1 VERSION)
name="CodeLurk-$version"
inside=$(mktemp -d)
trap 'rm -rf "$inside"' EXIT
# Installed copies only take what is signed with a key they know.
git fetch -q --tags origin
last=$(git tag -l 'v[0-9]*' --sort=-version:refname | grep -vxF "v$version" | head -1)
git show "refs/tags/$last:Resources/update-keys.txt" > "$inside/last-keys.txt" 2>/dev/null || echo "Copies of ${last:-the last release} don't update themselves yet."
swiftc -o "$inside/sign-update" scripts/sign-update/main.swift Sources/ReaderCore/Release.swift
"$inside/sign-update" "$key" Resources/update-keys.txt "$inside/last-keys.txt" # Before the long part.
scripts/build-app.sh --release
rm -f "dist/$name"* dist/update.txt
ditto -c -k --keepParent dist/CodeLurk.app "dist/$name-update.zip"
"$inside/sign-update" "$key" "dist/$name-update.zip" "$inside/update.txt" "$inside/last-keys.txt" "$(sed -n 2p VERSION)"
mkdir "$inside/image"
cp -R dist/CodeLurk.app "$inside/image/"
ln -s /Applications "$inside/image/Applications"
hdiutil create -quiet -volname CodeLurk -srcfolder "$inside/image" -fs HFS+ -format ULMO "dist/$name.dmg"
(cd dist && shasum -a 256 "$name.dmg" > "$name.dmg.sha256" && cat "$name.dmg.sha256")
mv "$inside/update.txt" dist/
