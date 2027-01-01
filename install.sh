#!/bin/sh
# Gets the newest CodeLurk, puts it in Applications and opens it:
#
#   curl -fsSL https://raw.githubusercontent.com/ShivaRajBadu/codelurk/main/install.sh | sh
#
# It needs no password. An older CodeLurk makes room for the new one, and your settings stay. macOS shows no warning afterwards, for
# it only does that with apps from a browser. Another folder than Applications goes after it: ... | sh -s -- ~/Apps
set -eu

stop() { echo "$*" >&2; exit 1; }

# The last line starts it, so nothing happens if only a part of this file arrives.
main() {
  [ "$(uname -s)" = Darwin ] || stop "CodeLurk needs a Mac so far. We're working on Linux."
  system=$(sw_vers -productVersion)
  [ "${system%%.*}" -ge 13 ] || stop "CodeLurk needs macOS 13 or later, and this is $system."
  folder=${1:-/Applications}
  # Not everybody may put something there.
  [ $# -gt 0 ] || [ -w "$folder" ] || folder=$HOME/Applications
  app=$folder/CodeLurk.app
  ! pgrep -xq CodeLurk || stop "CodeLurk is open. Quit it, and then do this again."
  inside=$(mktemp -d)
  # If it stops halfway, the old one goes back.
  trap '[ -e "$app" ] || [ ! -e "$inside/old" ] || mv "$inside/old" "$app"; rm -rf "$inside"' EXIT
  trap 'exit 1' HUP INT TERM

  # Installed copies read the same list to keep themselves up to date. Its first line is a signature for them.
  curl -fsSL -o "$inside/update.txt" https://github.com/ShivaRajBadu/codelurk/releases/latest/download/update.txt || stop "The list of versions didn't come. Please try again."
  tail -n +2 "$inside/update.txt" > "$inside/list"
  says() { plutil -extract "$1" raw -o - "$2" 2> /dev/null; }
  chip=mac-x64; [ "$(sysctl -n hw.optional.arm64 2> /dev/null)" != 1 ] || chip=mac-arm64
  id=$(says app "$inside/list") && version=$(says "files.$chip.version" "$inside/list") && needs=$(says "files.$chip.needs" "$inside/list") &&
    size=$(says "files.$chip.size" "$inside/list") && sum=$(says "files.$chip.sha256" "$inside/list") && url=$(says "files.$chip.url" "$inside/list") ||
    stop "The list of versions makes no sense. Please try again."
  [ "$(printf '%s\n' "$needs" "$system" | sort -V | head -n 1)" = "$needs" ] || stop "CodeLurk $version needs macOS $needs or later, and this is $system."
  [ ! -e "$app" ] || [ "$(says CFBundleIdentifier "$app/Contents/Info.plist")" = "$id" ] || stop "$app is something else, so it stays as it is."

  echo "Getting CodeLurk $version ($((size / 1000000)).$((size / 100000 % 10)) MB)"
  curl -fsSL -o "$inside/new.zip" "$url" || stop "CodeLurk didn't come. Please try again."
  [ "$(shasum -a 256 "$inside/new.zip" | cut -d ' ' -f 1)" = "$sum" ] || stop "What came isn't what we published, so nothing was changed. Please try again."
  ditto -x -k "$inside/new.zip" "$inside/new" && codesign --verify --strict --deep "$inside/new/CodeLurk.app" || stop "What came isn't whole, so nothing was changed. Please try again."

  mkdir -p "$folder" || stop "There is no folder $folder, and it can't be made."
  [ ! -e "$app" ] || mv "$app" "$inside/old" || stop "The CodeLurk in $folder can't be replaced. Put it in the Trash, and then do this again."
  mv "$inside/new/CodeLurk.app" "$app" || stop "Nothing can be put in $folder. At the top of this file it says how to name another folder."
  echo "It's in $folder, and opens now. For the command “lurk”, choose CodeLurk > Set Up Terminal Command."
  open "$app" || true
}

{ main "$@"; }
