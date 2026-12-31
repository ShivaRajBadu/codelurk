#!/bin/sh
# Runs every check. The parts don't depend on each other, so several run at the same time.
# Usage: scripts/test.sh [folder for screenshots]
set -u
cd "$(dirname "$0")/.."
swift build || exit 1
logs=$(mktemp -d)
parts="core $(.build/debug/UIChecks --list)"
printf '%s\n' $parts | xargs -P 5 -I{} sh -c '
  part=$1; logs=$2; shift 2; began=$(date +%s)
  if [ "$part" = core ]; then .build/debug/CoreChecks; else .build/debug/UIChecks "--$part" "$@"; fi > "$logs/$part" 2>&1 || echo "$part" >> "$logs/.failed"
  echo "      took $(($(date +%s) - began)) s" >> "$logs/$part"
' sh {} "$logs" "$@"
for part in $parts; do echo "--- $part"; cat "$logs/$part"; done
echo
echo "$(cat "$logs"/* | grep -c '^ok ') checks passed, $(cat "$logs"/* | grep -c '^FAIL ') failed"
status=0
if [ -f "$logs/.failed" ]; then echo "SOMETHING FAILED in: $(tr '\n' ' ' < "$logs/.failed")"; status=1; else echo "ALL PARTS PASSED"; fi
rm -r "$logs"
exit $status
