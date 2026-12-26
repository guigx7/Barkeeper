#!/bin/sh
# Run the unit tests. They don't launch Barkeeper or touch the menu bar.
set -e
cd "$(dirname "$0")/.."
mkdir -p build
xcodegen generate --quiet
xcodebuild test -project Barkeeper.xcodeproj -scheme Barkeeper -destination 'platform=macOS' \
  -derivedDataPath build/dev > build/test.log 2>&1 || { grep -E "error:|failed" build/test.log | sort -u; echo "TESTS FAILED"; exit 1; }
grep -E "\.swift:[0-9]+:[0-9]+: warning:" build/test.log | sort -u || true
grep -E "Executed [0-9]+ tests" build/test.log | tail -1
