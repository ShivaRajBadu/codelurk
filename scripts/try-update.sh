#!/bin/sh
# Tries a whole update with the real app, the way it happens on someone's Mac: it finds a new version, gets it, and puts it in
# its own place. Run package.sh first. It takes about a minute, and nothing comes to the front.
#
#   scripts/try-update.sh
#       before anything is published: the app in dist under another name, with keys, versions and a place to look of its own
#   scripts/try-update.sh <address of an update.txt> [folder for the app] [the app of the version before]
#       afterwards: that one has to turn into exactly the app in dist. Without it, a copy of the new one that calls itself 0.0.1
set -eu
cd "$(dirname "$0")/.."
home=$(mktemp -d); home=$(cd "$home" && pwd -P)
address=${1:-} id=test.codelurk.update settings=test.codelurk.update place=${2:-$home/Applications} before=${3:-} bad=0
[ -z "$address" ] || id=io.github.shivarajbadu.codelurk settings=test.codelurk.published
app="$place/CodeLurk trial.app" orders="$home/orders"
[ ! -e "$app" ] || { echo "There is already something at $app" >&2; exit 1; }
# What it remembers stays in here, away from your own CodeLurk. Without that folder it wouldn't find its settings.
mkdir -p "$place" "$orders" "$home/project" "$home/site" "$home/user"
echo one > "$home/project/a.txt"
clang -dynamiclib -fobjc-arc -Wall -framework AppKit -o "$home/inside.dylib" scripts/try-update.m

say() { echo "$*"; case "$1" in FAIL*) bad=1 ;; esac; }
running() { pgrep -f "^$app/Contents/MacOS/CodeLurk" || true; }
info() { /usr/libexec/PlistBuddy -c "$1" "$2/Contents/Info.plist"; }
version() { info "Print :CFBundleShortVersionString" "$app"; }
order() {
  rm -f "$orders/answer"; printf '%s\n' "$*" > "$orders/new"; mv "$orders/new" "$orders/order"
  i=0; while [ ! -e "$orders/answer" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
  cat "$orders/answer" 2>/dev/null || echo "no answer"
}
sees() { order see | grep -q "$1"; }
# Gives up after half a minute, and then the rest makes no sense any more.
wait_for() {
  name=$1; shift; until=$(($(date +%s) + 30))
  while ! "$@" > /dev/null 2>&1; do
    if [ "$(date +%s)" -gt $until ]; then
      say "FAIL  $name"; [ ! -e "$orders/crashed" ] || echo "It crashed."; echo "It shows:"; order see; exit 1
    fi
    sleep 0.1
  done
  say "ok    $name"
}
same() { name=$1; shift; if "$@" > /dev/null 2>&1; then say "ok    $name"; else say "FAIL  $name"; fi; }
is_closed() { [ -z "$(running)" ]; }
is_behind() { [ ! -e "$orders/front" ]; }
has_crashed() { is_closed && [ -e "$orders/crashed" ] && rm "$orders/crashed"; }
quit() { order quit > /dev/null; wait_for "it quits" is_closed; }
register() { /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister "$@" 2>/dev/null || true; }
clean() {
  for p in $(running); do kill "$p" 2>/dev/null || true; done
  i=0; while [ -n "$(running)" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
  register -u "$app"; for a in "$home"/new/*/*.app; do register -u "$a"; done
  defaults delete "$settings" 2>/dev/null || true
  rm -rf "$app" "$home"
}
trap clean EXIT

# A copy of the app that takes orders. It has no icon in the Dock.
make() { # version, path, and whether it crashes
  mkdir -p "$(dirname "$2")"; rm -rf "$2"; cp -R "${before:-dist/CodeLurk.app}" "$2"
  info "Set :CFBundleIdentifier $id" "$2"; info "Set :CFBundleShortVersionString $1" "$2"; info "Set :CFBundleVersion $1" "$2"
  info "Delete :CFBundleDocumentTypes" "$2"; info "Add :LSUIElement bool true" "$2"; info "Add :LSEnvironment dict" "$2"
  info "Add :LSEnvironment:DYLD_INSERT_LIBRARIES string $home/inside.dylib" "$2"; info "Add :LSEnvironment:TRY_FOLDER string $orders" "$2"
  info "Add :LSEnvironment:CFFIXED_USER_HOME string $home/user" "$2"
  [ "$settings" = "$id" ] || info "Add :LSEnvironment:TRY_SETTINGS string $settings" "$2"
  if [ "${3:-}" = crash ]; then info "Add :LSEnvironment:TRY_CRASH string $1" "$2"; fi
}
start() { open -g "$app"; }
defaults write "$settings" updatesItself yes
defaults write "$settings" sawTour -bool true
defaults write "$settings" keepsEditors -bool true
defaults write "$settings" openFolders -array "$home/project"

if [ -n "$address" ]; then
  new=$(info "Print :CFBundleShortVersionString" dist/CodeLurk.app) old=0.0.1
  [ -z "$before" ] || old=$(info "Print :CFBundleShortVersionString" "$before")
  make "$old" "$app"; info "Set :CodeLurkUpdates:address $address" "$app"; codesign --force --sign - "$app" 2>/dev/null
  start; wait_for "$old runs in $place" sees "version $old"
  wait_for "it finds $new by itself" sees "$new is ready"
  quit
  same "$new has moved in" [ "$(version)" = "$new" ]
  same "it is exactly what is in dist" diff -r dist/CodeLurk.app "$app"
  same "macOS takes it for whole" codesign --verify --strict --deep "$app"
  same "it isn't marked as downloaded" [ -z "$(xattr -r "$app" | grep quarantine)" ]
  # The real one takes no orders. So this helps it, without changing anything in it.
  rm -f "$orders/answer"; CFFIXED_USER_HOME="$home/user" DYLD_INSERT_LIBRARIES="$home/inside.dylib" TRY_FOLDER="$orders" TRY_SETTINGS="$settings" "$app/Contents/MacOS/CodeLurk" > /dev/null 2>&1 &
  wait_for "it runs" sees "version $new"
  quit
  same "nothing came to the front" is_behind
  same "the settings of the real one know nothing of this" [ -z "$(defaults read "$id" 2>/dev/null | grep "$home")" ]
  [ $bad = 0 ] && echo "The update works" || echo "SOMETHING IS WRONG"
  exit $bad
fi

swiftc -o "$home/sign-update" scripts/sign-update/main.swift Sources/ReaderCore/Release.swift
swiftc -o "$home/new-key" scripts/new-key.swift
main=$(cd / && "$home/new-key" "$home/main.key") spare=$(cd / && "$home/new-key" "$home/spare.key")
ours() { # the same, and it looks for new versions in here
  make "$@"
  info "Delete :CodeLurkUpdates" "$2" 2>/dev/null || true
  info "Add :CodeLurkUpdates dict" "$2"; info "Add :CodeLurkUpdates:address string file://$home/site/update.txt" "$2"; info "Add :CodeLurkUpdates:keys array" "$2"
  info "Add :CodeLurkUpdates:keys:0 string $main" "$2"; info "Add :CodeLurkUpdates:keys:1 string $spare" "$2"
  codesign --force --sign - "$2" 2>/dev/null
}
publish() { # version, name of the key, and whether it crashes
  ours "$1" "$home/new/$1/CodeLurk.app" "${3:-}"
  ditto -c -k --keepParent "$home/new/$1/CodeLurk.app" "$home/site/$1.zip"
  "$home/sign-update" "$home/$2.key" "$home/site/$1.zip" "$home/site/update.txt" /dev/null "News of $1." "file://$home/site"
}

ours 0.0.1 "$app"; publish 0.0.2 main
start; wait_for "0.0.1 runs" sees "version 0.0.1"
wait_for "it finds 0.0.2 by itself" sees "0.0.2 is ready"
same "nothing changes while it is open" [ "$(version)" = 0.0.1 ]
quit
same "0.0.2 has moved in" [ "$(version)" = 0.0.2 ]
same "macOS takes it for whole" codesign --verify --strict --deep "$app"
same "it isn't marked as downloaded" [ -z "$(xattr -r "$app" | grep quarantine)" ]
sleep 0.5; same "it stays closed" is_closed

start; wait_for "0.0.2 runs, and says that it is new" sees "Updated to CodeLurk 0.0.2"
same "nothing came to the front" is_behind
publish 0.0.3 spare
order "menu Check for Updates…" > /dev/null; wait_for "asked, it finds 0.0.3, and says what is new" sees "News of 0.0.3."
order "click Restart Now" > /dev/null; wait_for "it opens again as 0.0.3" sees "version 0.0.3"
same "behind everything else" is_behind

publish 0.0.4 main crash
order "menu Check for Updates…" > /dev/null; wait_for "0.0.4 is ready. It will crash" sees "0.0.4 is ready"
order "click When I Quit" > /dev/null; quit
same "it has moved in" [ "$(version)" = 0.0.4 ]
start; wait_for "it crashes" has_crashed
start; wait_for "it crashes again" has_crashed
start; wait_for "0.0.3 is back, and opens" sees "version 0.0.3"
same "behind everything else" is_behind
same "whole" codesign --verify --strict --deep "$app"
wait_for "it says what happened" sees "doesn’t start on this Mac"
quit
same "what was read is remembered" grep -qF "$(basename "$home")" "$home"/user/Library/Caches/CodeLurk/folders/project-*/state.json

# Put there by hand, so there is none to go back to. But a repaired one is out.
ours 0.0.5 "$app" crash; publish 0.0.6 main
start; wait_for "0.0.5 always crashes" has_crashed
start; wait_for "so it does again" has_crashed
start; wait_for "but then it gets 0.0.6 before anything else, and that opens" sees "version 0.0.6"
same "behind everything else" is_behind
same "whole" codesign --verify --strict --deep "$app"
quit
[ $bad = 0 ] && echo "Updates work" || echo "SOMETHING IS WRONG"
exit $bad
