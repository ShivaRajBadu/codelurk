#!/bin/sh
# Measures what the README says about speed and memory, with a made-up folder of 20,000 files. Opens a window for a moment.
set -eu
cd "$(dirname "$0")/.."
swift build -c release -Xswiftc -enable-testing --product UIChecks --scratch-path .build/numbers
.build/numbers/release/UIChecks --numbers
