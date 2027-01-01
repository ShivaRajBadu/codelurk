#!/bin/sh
# Runs every check. The parts don't depend on each other, so several run at the same time, except those with tight time limits.
# Usage: scripts/test.sh [folder for screenshots]
set -u
cd "$(dirname "$0")/.."
swift build || exit 1
logs=$(mktemp -d)
trap 'echo "STOPPED"; exit 130' INT TERM
# Such as "CoreChecks-saving".
names() { for program in CoreChecks UIChecks; do ".build/debug/$program" --list "$@" | sed "s/^/$program-/"; done; }
parts=$(names)
timed=$(names --timed)
for program in CoreChecks UIChecks; do case "$parts" in *"$program-"*) ;; *) echo "$program DOESN'T START"; exit 1 ;; esac; done
# How many at once, then their names.
run() {
  count=$1; names=$2; shift 2
  printf '%s\n' $names | xargs -P "$count" -I{} sh -c '
    part=$1; logs=$2; shift 2; began=$(date +%s)
    ".build/debug/${part%%-*}" "--${part#*-}" "$@" > "$logs/$part" 2>&1 && grep -q "^All checks passed$" "$logs/$part" || echo "$part" >> "$logs/.failed"
    echo "      took $(($(date +%s) - began)) s" >> "$logs/$part"
  ' sh {} "$logs" "$@"
}
run 5 "$(printf '%s\n' $parts | grep -vxF "$timed")" "$@"
run 1 "$timed" "$@"
for part in $parts; do echo "--- $part"; cat "$logs/$part" || echo "$part" >> "$logs/.failed"; done
echo
echo "$(cat "$logs"/* | grep -c '^ok ') checks passed, $(cat "$logs"/* | grep -c '^FAIL ') failed"
status=0
if [ -f "$logs/.failed" ]; then echo "SOMETHING FAILED in: $(tr '\n' ' ' < "$logs/.failed")"; status=1; else echo "ALL PARTS PASSED"; fi
rm -r "$logs"
exit $status
