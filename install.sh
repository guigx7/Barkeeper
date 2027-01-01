#!/bin/sh
# Install or update Barkeeper from the latest GitHub release:
#   curl -fsSL https://raw.githubusercontent.com/guigx7/Barkeeper/main/install.sh | sh
#
# Downloads the app, checks its checksum and signature, and puts it in /Applications.
# No sudo. Set BARKEEPER_DIR to install elsewhere, BARKEEPER_NO_OPEN=1 to not open it.
set -eu

CERTIFICATE="54032D31AA0EC897F37B832DB53DAB5290210F10"
BASE_URL="${BARKEEPER_BASE_URL:-https://github.com/guigx7/Barkeeper/releases/latest/download}"

fail() { echo "Error: $*" >&2; exit 1; }

main() {
  [ "$(uname -s)" = "Darwin" ] || fail "Barkeeper only runs on macOS."
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || fail "Barkeeper needs macOS 14 or later."

  dir="${BARKEEPER_DIR:-/Applications}"
  [ -d "$dir" ] && [ -w "$dir" ] || fail "Can't write to $dir. Set BARKEEPER_DIR to another folder, such as \$HOME/Applications (create it first)."
  dir=$(cd "$dir" && pwd -P)
  app="$dir/Barkeeper.app"

  # Staged next to the destination, so putting the app in place is a rename.
  tmp=$(mktemp -d "$dir/.barkeeper-install.XXXXXX")
  trap cleanup EXIT
  trap 'exit 1' INT TERM

  echo "Downloading Barkeeper…"
  curl -fsSL "$BASE_URL/Barkeeper.zip" -o "$tmp/Barkeeper.zip" || fail "Download failed."
  curl -fsSL "$BASE_URL/Barkeeper.zip.sha256" -o "$tmp/Barkeeper.zip.sha256" || fail "Download failed."
  (cd "$tmp" && shasum -a 256 -c Barkeeper.zip.sha256 >/dev/null 2>&1) || fail "The download is corrupted (wrong checksum)."
  ditto -x -k "$tmp/Barkeeper.zip" "$tmp/new"
  codesign --verify --strict \
    -R="identifier \"br.tec.guigx.Barkeeper\" and certificate leaf = H\"$CERTIFICATE\"" \
    "$tmp/new/Barkeeper.app" 2>/dev/null || fail "The app's signature is not Barkeeper's."

  # Quit the copy being replaced, and only that one. It may need a moment to let the Mac sleep again.
  if pkill -f "^$app/Contents/MacOS/Barkeeper" 2>/dev/null; then
    tries=0
    while [ "$tries" -lt 10 ] && pgrep -f "^$app/Contents/MacOS/Barkeeper" >/dev/null 2>&1; do
      sleep 0.5
      tries=$((tries + 1))
    done
    if pgrep -f "^$app/Contents/MacOS/Barkeeper" >/dev/null 2>&1; then
      fail "Barkeeper is still open. Quit it from its icon and run this again."
    fi
  fi
  if [ -e "$app" ]; then mv "$app" "$tmp/old.app"; fi
  mv "$tmp/new/Barkeeper.app" "$app"

  echo "Installed $app"
  if [ -z "${BARKEEPER_NO_OPEN:-}" ]; then
    open "$app"
    echo "Barkeeper is open. Grant the permissions it asks for to get started."
  fi
}

cleanup() {
  # Interrupted between the two renames: put the previous version back.
  if [ -e "$tmp/old.app" ] && [ ! -e "$app" ]; then mv "$tmp/old.app" "$app"; fi
  rm -rf "$tmp"
}

main
