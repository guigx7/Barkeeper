#!/bin/sh
# Build and sign a release: build/release/Barkeeper.zip, its .sha256 and appcast.xml (updates).
# Usage: scripts/release.sh            build only
#        scripts/release.sh --publish  also tag the current commit and create the GitHub release
# Bump MARKETING_VERSION and CURRENT_PROJECT_VERSION in project.yml first: updates compare the
# second. Needs scripts/create-signing-cert.sh and scripts/create-update-key.sh run once.
set -eu
cd "$(dirname "$0")/.."
version=$(sed -n 's/^ *MARKETING_VERSION: *"\(.*\)"/\1/p' project.yml)
build=$(sed -n 's/^ *CURRENT_PROJECT_VERSION: *"\(.*\)"/\1/p' project.yml)
signing="${BARKEEPER_SIGNING_DIR:-$HOME/.config/barkeeper-signing}"
keychain="$signing/signing.keychain-db"
out=build/release
app="$out/Barkeeper.app"
[ -n "$version" ] && [ -n "$build" ] || { echo "No version in project.yml" >&2; exit 1; }
[ -f "$keychain" ] || { echo "No signing certificate; see scripts/create-signing-cert.sh" >&2; exit 1; }
[ -f "$signing/sparkle-private-key" ] || { echo "No update key; see scripts/create-update-key.sh" >&2; exit 1; }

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
sign() { codesign --force --options runtime --timestamp=none --sign "$identity" --keychain "$keychain" "$@" 2>/dev/null; }
# Inside out: Sparkle's helpers, Sparkle, the app.
sparkle="$app/Contents/Frameworks/Sparkle.framework"
sign "$sparkle/Versions/B/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$sparkle/Versions/B/XPCServices/Downloader.xpc"
sign "$sparkle/Versions/B/Autoupdate"
sign "$sparkle/Versions/B/Updater.app"
sign "$sparkle"
sign --entitlements Barkeeper/Resources/Barkeeper.entitlements "$app"
codesign --verify --deep --strict \
  -R="identifier \"br.tec.guigx.Barkeeper\" and certificate leaf = H\"$identity\"" "$app"

ditto -c -k --keepParent --norsrc "$app" "$out/Barkeeper.zip"
(cd "$out" && shasum -a 256 Barkeeper.zip > Barkeeper.zip.sha256)
# The update feed: just this version, signed with the update key.
sign_update=$(find build/release-derived/SourcePackages/artifacts -path '*/Sparkle/bin/sign_update' -not -path '*old_dsa*' | head -1)
signature=$("$sign_update" --ed-key-file "$signing/sparkle-private-key" -p "$out/Barkeeper.zip")
"$sign_update" --ed-key-file "$signing/sparkle-private-key" --verify "$out/Barkeeper.zip" "$signature"
cat > "$out/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Barkeeper</title>
    <item>
      <title>$version</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>https://github.com/guigx7/Barkeeper/releases/tag/v$version</sparkle:fullReleaseNotesLink>
      <enclosure url="https://github.com/guigx7/Barkeeper/releases/download/v$version/Barkeeper.zip"
                 length="$(stat -f %z "$out/Barkeeper.zip")" type="application/octet-stream" sparkle:edSignature="$signature"/>
    </item>
  </channel>
</rss>
XML
xmllint --noout "$out/appcast.xml"
echo "Barkeeper $version ($(lipo -archs "$app/Contents/MacOS/Barkeeper"))"
cat "$out/Barkeeper.zip.sha256"

if [ "${1:-}" = "--publish" ]; then
  gh release create "v$version" "$out/Barkeeper.zip" "$out/Barkeeper.zip.sha256" "$out/appcast.xml" \
    --target "$(git rev-parse HEAD)" --title "Barkeeper $version" --generate-notes
  echo "Now update version and sha256 in guigx7/homebrew-tap: Casks/barkeeper.rb"
fi
