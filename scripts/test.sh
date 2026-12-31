#!/bin/sh
# Runs every check. The five parts are independent, so they run at the same time.
set -u
cd "$(dirname "$0")/.."
swift build || exit 1
logs=$(mktemp -d)
.build/debug/CoreChecks > "$logs/core" 2>&1 & a=$!
.build/debug/UIChecks --reading "$@" > "$logs/reading" 2>&1 & b=$!
.build/debug/UIChecks --large > "$logs/large" 2>&1 & c=$!
.build/debug/UIChecks --tools "$@" > "$logs/tools" 2>&1 & d=$!
.build/debug/UIChecks --previews "$@" > "$logs/previews" 2>&1 & e=$!
status=0
wait $a || status=1
wait $b || status=1
wait $c || status=1
wait $d || status=1
wait $e || status=1
cat "$logs/core" "$logs/reading" "$logs/large" "$logs/tools" "$logs/previews"
rm -r "$logs"
[ $status = 0 ] && echo "ALL PARTS PASSED" || echo "SOMETHING FAILED"
exit $status
