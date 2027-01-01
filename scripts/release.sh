#!/bin/sh
# Releases what is on main: checks it, packs it, publishes it so that nobody is offered it yet, lets an old copy update itself
# with it, and only then offers it to everybody. It stops as soon as something isn't right. See docs/releasing.md.
#
#   scripts/release.sh <title> <file with the notes>
set -eu
cd "$(dirname "$0")/.."
stop() { echo "$*" >&2; exit 1; }
[ $# = 2 ] && [ -s "$2" ] || stop 'Like this: scripts/release.sh "<title>" <file with the notes>'
title=$1 notes=$2 version=$(head -n 1 VERSION) repo=ShivaRajBadu/codelurk site=https://github.com/ShivaRajBadu/codelurk/releases
tag="v$version" name="CodeLurk-$version" commit=$(git rev-parse HEAD)

[ -z "$(git status --porcelain)" ] || stop "Something isn't committed."
git fetch -q --tags origin
[ "$commit" = "$(git rev-parse origin/main)" ] || stop "This isn't what is on main at GitHub."
[ -z "$(git tag -l "$tag")" ] || stop "There already is a $tag."
grep -q "$name.dmg" README.md || stop "The README links to another version."
gh auth status > /dev/null 2>&1 || stop "The GitHub CLI isn't signed in."
echo "New since the last release:"
git log --no-merges --format='  %s' "$(git tag -l 'v[0-9]*' --sort=-version:refname | head -n 1)..HEAD"

mkdir -p dist; scripts/test.sh > dist/test.txt 2>&1 || { grep '^FAIL\|^SOMETHING\|DOESN' dist/test.txt >&2; stop "Not every check passed. See dist/test.txt"; }
tail -n 2 dist/test.txt
scripts/package.sh
scripts/try-update.sh

gh release create "$tag" --repo "$repo" --target "$commit" --prerelease --title "$title" --notes-file "$notes" \
  "dist/$name.dmg" "dist/$name.dmg.sha256" "dist/$name-update.zip" dist/update.txt
trap 'echo "$tag is public, but only as a pre-release, so nobody is offered it. Repair it, or delete it with: gh release delete $tag --cleanup-tag" >&2' EXIT
curl -fsSL "$site/download/$tag/$name.dmg" | cmp - "dist/$name.dmg" || stop "What people would download isn't what is in dist."
scripts/try-update.sh "$site/download/$tag/update.txt"
gh release edit "$tag" --repo "$repo" --prerelease=false --latest > /dev/null
trap - EXIT
# It takes GitHub a moment.
i=0; until curl -fsSL "$site/latest/download/update.txt" 2>/dev/null | cmp -s - dist/update.txt || [ $i -ge 60 ]; do sleep 2; i=$((i + 1)); done
if ! scripts/try-update.sh "$site/latest/download/update.txt"; then
  gh release edit "$tag" --repo "$repo" --prerelease > /dev/null
  stop "The update didn't work, so nobody is offered $tag any more."
fi
echo "$tag is out: $site/tag/$tag"
