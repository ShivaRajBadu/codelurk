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
# Also among what git ignores, for the compiler doesn't.
is_clean() { [ -z "$(git status --porcelain; git status --porcelain --ignored Sources Resources | grep -v '\.DS_Store$')" ]; }

is_clean || stop "Something isn't committed."
git fetch -q --tags origin
[ "$commit" = "$(git rev-parse origin/main)" ] || stop "This isn't what is on main at GitHub."
last=$(git tag -l 'v[0-9]*' --sort=-version:refname | head -n 1)
# A number that is too low reaches nobody, and after one that is too high, nobody gets the next ones.
IFS=. read -r a b c <<N
${last#v}
N
case $version in
  "$a.$b.$((c + 1))" | "$a.$((b + 1)).0" | "$((a + 1)).0.0") ;;
  *) stop "After ${last#v} comes $a.$b.$((c + 1)), $a.$((b + 1)).0 or $((a + 1)).0.0, but VERSION says $version." ;;
esac
[ "$(sed -n 2p VERSION)" != "$(git show "$last:VERSION" | sed -n 2p)" ] || stop "VERSION still has the news of ${last#v}."
grep -q "$name.dmg" README.md || stop "The README links to another version."
gh auth status > /dev/null 2>&1 || stop "The GitHub CLI isn't signed in."
echo "New since ${last#v}:"
git log --no-merges --format='  %s' "$last..HEAD"

mkdir -p dist; touch dist/began
scripts/test.sh > dist/test.txt 2>&1 || { grep '^FAIL\|^SOMETHING\|DOESN\|error:' dist/test.txt >&2 || tail -n 5 dist/test.txt >&2; stop "Not every check passed. See dist/test.txt"; }
tail -n 2 dist/test.txt
scripts/package.sh
# Also what was changed and changed back.
touched=$(find Package.swift VERSION Resources Sources scripts -type f ! -name .DS_Store -newer dist/began)
is_clean && [ "$(git rev-parse HEAD)" = "$commit" ] && [ -z "$touched" ] || stop "Something was changed in here meanwhile, and may be in the app. $touched"
scripts/try-update.sh
# The one that people have now has to be able to read this one. That isn't always the last one, for a bad one was taken back.
# (0.1.0 and 0.2.0 can't update themselves. Without any release that is offered, the address leads to the list of them.)
have=$(curl -fsSL -o /dev/null -w '%{url_effective}' "$site/latest"); have=${have##*/} before=
case $have in
  releases | v0.1.0 | v0.2.0) echo "Nobody has one yet that updates itself." ;;
  v[0-9]*) before=dist/before/CodeLurk.app; rm -rf dist/before*
    curl -fsSL -o dist/before.zip "$site/download/$have/CodeLurk-${have#v}-update.zip"; ditto -x -k dist/before.zip dist/before ;;
  *) stop "What do people have now? GitHub says $have." ;;
esac

trap 'echo "$tag may be public, but only as a pre-release, so nobody is offered it. Look at $site, and delete it with: gh release delete $tag --repo $repo --cleanup-tag" >&2' EXIT
gh release create "$tag" --repo "$repo" --target "$commit" --prerelease --title "$title" --notes-file "$notes" \
  "dist/$name.dmg" "dist/$name.dmg.sha256" "dist/$name-update.zip" dist/update.txt
curl -fsSL "$site/download/$tag/$name.dmg" | cmp - "dist/$name.dmg" || stop "What people would download isn't what is in dist."
scripts/try-update.sh "$site/download/$tag/update.txt" "" $before
trap 'echo "$tag may be offered to everybody now, and nobody knows whether it works. Take it back with: gh release edit $tag --repo $repo --prerelease" >&2' EXIT
gh release edit "$tag" --repo "$repo" --prerelease=false --latest > /dev/null
# It takes GitHub a moment.
i=0; until curl -fsSL "$site/latest/download/update.txt" 2>/dev/null | cmp -s - dist/update.txt || [ $i -ge 60 ]; do sleep 2; i=$((i + 1)); done
if ! scripts/try-update.sh "$site/latest/download/update.txt" "" $before; then
  gh release edit "$tag" --repo "$repo" --prerelease > /dev/null
  trap - EXIT
  stop "The update didn't work, so nobody is offered $tag any more. Some may have it already, so repair it under a new number."
fi
trap - EXIT
echo "$tag is out: $site/tag/$tag"
