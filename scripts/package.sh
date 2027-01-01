#!/bin/sh
# Makes everything for a new version, in dist: the disk image that people download with its checksum, and the zip and the
# signed file that installed copies use to update themselves. See docs/releasing.md.
set -eu
umask 022 # Everyone on a Mac has to be able to open the app, whatever this shell is set to.
cd "$(dirname "$0")/.."
key="${CODELURK_KEY_FILE:-$HOME/.codelurk-release/main.key}"
[ -r "$key" ] || { echo "There is no key for signing. CODELURK_KEY_FILE says in which file it is." >&2; exit 1; }
version=$(head -n 1 VERSION)
name="CodeLurk-$version"
inside=$(mktemp -d)
trap 'rm -rf "$inside"' EXIT
swiftc -o "$inside/sign-update" scripts/sign-update/main.swift Sources/ReaderCore/Release.swift
"$inside/sign-update" "$key" Resources/update-keys.txt /dev/null # Before the long part.
# Installed copies only take what is signed with a key they know, and some people skip versions. So each one has to know it.
git fetch -q --tags origin
touch "$inside/known.txt"
for tag in $(git tag -l 'v[0-9]*' --sort=version:refname | grep -vxF "v$version"); do
  case $tag in v0.1.0 | v0.2.0) continue ;; esac # These can't update themselves.
  git show "refs/tags/$tag:Resources/update-keys.txt" > "$inside/known.txt"
  "$inside/sign-update" "$key" Resources/update-keys.txt "$inside/known.txt" || { echo "That goes for $tag." >&2; exit 1; }
done
scripts/build-app.sh --release
chmod -R go+rX dist/CodeLurk.app # A program that was built before may still have other permissions.
rm -f "dist/$name"* dist/update.txt
ditto -c -k --keepParent dist/CodeLurk.app "dist/$name-update.zip"
"$inside/sign-update" "$key" "dist/$name-update.zip" "$inside/update.txt" "$inside/known.txt" "$(sed -n 2,3p VERSION)"
mkdir "$inside/image"
cp -R dist/CodeLurk.app "$inside/image/"
ln -s /Applications "$inside/image/Applications"
hdiutil create -quiet -volname CodeLurk -srcfolder "$inside/image" -fs HFS+ -format ULMO "dist/$name.dmg"
(cd dist && shasum -a 256 "$name.dmg" > "$name.dmg.sha256" && cat "$name.dmg.sha256")
mv "$inside/update.txt" dist/
