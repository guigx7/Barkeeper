#!/bin/sh
# Generate the Xcode project and build Barkeeper (Debug). Usage: scripts/build.sh [--run]
set -e
cd "$(dirname "$0")/.."
xcodegen generate --quiet
xcodebuild -project Barkeeper.xcodeproj -scheme Barkeeper -configuration Debug \
  -derivedDataPath build build > build/xcodebuild.log 2>&1 || { grep -E ": error:" build/xcodebuild.log | sort -u; echo "BUILD FAILED"; exit 1; }
grep -E "\.swift:[0-9]+:[0-9]+: warning:" build/xcodebuild.log | sort -u || true
# Refresh Launch Services so Finder and the Dock pick up icon changes.
touch build/Build/Products/Debug/Barkeeper.app
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f build/Build/Products/Debug/Barkeeper.app >/dev/null 2>&1 || true
echo "BUILD SUCCEEDED"
if [ "$1" = "--run" ]; then
  pkill -x Barkeeper || true
  # `open` fails while the old copy is still quitting.
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x Barkeeper >/dev/null || break; sleep 0.3; done
  open build/Build/Products/Debug/Barkeeper.app
fi
