#!/bin/sh
# Builds Probe the way CodeLurk is built for Linux, and fails if that got heavy. Probe has the whole engine in it, so this is nearly
# all that CodeLurk takes there. On a Mac it is built in a container without a network.
# Usage: scripts/size.sh [folder for what is built]
set -eu
cd "$(dirname "$0")/.."
if [ "$(uname)" = Darwin ]; then
  tar c Package.swift Sources scripts/size.sh | docker run --rm -i --cpus 3 --memory 3500m --network none "${IMAGE:-swift:6.1-noble}" \
    sh -c 'mkdir /code && cd /code && tar x && scripts/size.sh'
  exit
fi
folder=${1:-.build}
swift build -c release --static-swift-stdlib --product Probe -Xlinker --gc-sections -Xlinker -s --scratch-path "$folder"
program=$folder/release/Probe
size=$(wc -c < "$program")
packed=$(gzip -9 -c "$program" | wc -c)
echo "Probe takes $size bytes, and $packed after gzip"
status=0
[ "$size" -le 13000000 ] || { echo "TOO LARGE: over 13 MB"; status=1; }
[ "$packed" -le 5000000 ] || { echo "TOO LARGE: over 5 MB after gzip"; status=1; }
# The full Foundation brings over 30 MB of it, as soon as one thing is used that the small one lacks.
if grep -q icudt "$program"; then echo "LANGUAGE DATA (icudt) is inside"; status=1; fi
exit $status
