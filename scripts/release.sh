#!/bin/sh
# Build and sign a release: build/release/Barkeeper.zip and Barkeeper.zip.sha256.
# Usage: scripts/release.sh            build only
#        scripts/release.sh --publish  also tag the current commit and create the GitHub release
# The version is MARKETING_VERSION in project.yml. Needs scripts/create-signing-cert.sh run once.
set -eu
cd "$(dirname "$0")/.."
version=$(sed -n 's/^ *MARKETING_VERSION: *"\(.*\)"/\1/p' project.yml)
signing="${BARKEEPER_SIGNING_DIR:-$HOME/.config/barkeeper-signing}"
keychain="$signing/signing.keychain-db"
out=build/release
app="$out/Barkeeper.app"
[ -n "$version" ] || { echo "No MARKETING_VERSION in project.yml" >&2; exit 1; }
[ -f "$keychain" ] || { echo "No signing certificate; see scripts/create-signing-cert.sh" >&2; exit 1; }

# install.sh pins the certificate: releases signed with any other one would be refused.
identity=$(/usr/bin/openssl x509 -in "$signing/cert.pem" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')
grep -q "^CERTIFICATE=\"$identity\"" install.sh || { echo "install.sh pins another certificate than $identity" >&2; exit 1; }

if [ "${1:-}" = "--publish" ]; then
  [ -z "$(git status --porcelain)" ] || { echo "Commit your changes first" >&2; exit 1; }
  git fetch --quiet origin
  [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "HEAD is not origin/main; push first" >&2; exit 1; }
  if gh release view "v$version" >/dev/null 2>&1; then
    echo "v$version is already released; bump MARKETING_VERSION" >&2; exit 1
  fi
fi

rm -rf "$out"
mkdir -p "$out"
xcodegen generate --quiet
xcodebuild -project Barkeeper.xcodeproj -scheme Barkeeper -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath build/release-derived \
  ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO clean build > "$out/xcodebuild.log" 2>&1 \
  || { grep -E "error:" "$out/xcodebuild.log" | sort -u; echo "BUILD FAILED" >&2; exit 1; }
ditto build/release-derived/Build/Products/Release/Barkeeper.app "$app"

# codesign only finds identities in the keychain search list: add ours, then restore the list.
saved=$(security list-keychains -d user | sed 's/^ *"//; s/"$//')
restore() { printf '%s\n' "$saved" | tr '\n' '\0' | xargs -0 security list-keychains -d user -s; }
trap restore EXIT
trap 'exit 1' INT TERM
security unlock-keychain -p "$(cat "$signing/password")" "$keychain"
printf '%s\n' "$saved" "$keychain" | tr '\n' '\0' | xargs -0 security list-keychains -d user -s
codesign --force --options runtime --timestamp=none --sign "$identity" --keychain "$keychain" "$app"
codesign --verify --strict \
  -R="identifier \"br.tec.guigx.Barkeeper\" and certificate leaf = H\"$identity\"" "$app"

ditto -c -k --keepParent --norsrc "$app" "$out/Barkeeper.zip"
(cd "$out" && shasum -a 256 Barkeeper.zip > Barkeeper.zip.sha256)
echo "Barkeeper $version ($(lipo -archs "$app/Contents/MacOS/Barkeeper"))"
cat "$out/Barkeeper.zip.sha256"

if [ "${1:-}" = "--publish" ]; then
  gh release create "v$version" "$out/Barkeeper.zip" "$out/Barkeeper.zip.sha256" \
    --target "$(git rev-parse HEAD)" --title "Barkeeper $version" --generate-notes
  echo "Now update version and sha256 in guigx7/homebrew-tap: Casks/barkeeper.rb"
fi
