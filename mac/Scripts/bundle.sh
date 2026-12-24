#!/usr/bin/env bash
# Builds and signs .build/Priel.app for arm64 and x86_64: the menu bar app, the patched juist
# and juistd from juist/build (built by juist/build.sh when missing or older than juist/VERSION),
# and the two scripts root runs. Root never runs them from here: the app copies them into
# /Library/PrivilegedHelperTools and checks their signatures there (Helper.swift).
#
#   PRIEL_UPDATES=1           the app updates itself through Sparkle (release.sh sets it). Without
#                             it the app has no feed and no key, so a development build never
#                             replaces itself with a release
#   PRIEL_FEED_URL            another feed, and PRIEL_SPARKLE_PUBLIC_KEY another key, for trying an
#                             update; http://127.0.0.1:PORT/... serves one from this Mac
set -euo pipefail
cd "$(dirname "$0")/.."
# The public half of the key that signs updates (README.md, "The update key"). Installed copies
# take only what the private half signed.
sparkle_public_key="B7lQG4ldAQuUVph5PckRW1c0SCpLEKjjwv5tvsGdX+c="
identity="${JUIST_SIGN_IDENTITY:-Developer ID Application}"
go=juist/build
if [ ! -x "$go/juistd" ] || [ juist/VERSION -nt "$go/juistd" ]; then
    sh juist/build.sh
fi
version="${PRIEL_VERSION:-$(cat VERSION)}"

updates=""
if [ "${PRIEL_UPDATES:-}" = 1 ]; then
    feed="${PRIEL_FEED_URL:-https://github.com/0x23me/priel/releases/latest/download/appcast.xml}"
    key="${PRIEL_SPARKLE_PUBLIC_KEY:-$sparkle_public_key}"
    [ "$(printf '%s' "$key" | base64 -d 2>/dev/null | wc -c | tr -d ' ')" = 32 ] || {
        echo "no public key for updates: sparkle_public_key above, or PRIEL_SPARKLE_PUBLIC_KEY" >&2; exit 1; }
    pattern='^(https://|http://(127\.0\.0\.1|localhost)(:[0-9]+)?/)[^[:space:]<>&"]+$'
    [[ "$feed" =~ $pattern ]] || { echo "the update feed is not an HTTPS URL: $feed" >&2; exit 1; }
    local_feed=""
    [[ "$feed" != http://* ]] || local_feed="
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>"
    # An unsigned feed is never taken, and the zip is checked before it is unpacked. Sparkle asks
    # about automatic checks at the second launch, as SUEnableAutomaticChecks is left out.
    updates="<key>SUFeedURL</key><string>${feed}</string>
  <key>SUPublicEDKey</key><string>${key}</string>
  <key>SUVerifyUpdateBeforeExtraction</key><true/>
  <key>SURequireSignedFeed</key><true/>
  <key>SUSignedFeedFailureExpirationInterval</key><integer>0</integer>
  <key>SUAllowsPackageUpdates</key><false/>
  <key>SUEnableSystemProfiling</key><false/>${local_feed}"
fi

./Scripts/sparkle.sh
swift build -c release --arch arm64 --arch x86_64
bin="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
app=".build/Priel.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp "$bin/Priel" "$go/juist" "$go/juistd" Resources/juistd-launch Resources/priel-dns "$app/Contents/MacOS/"

# Sparkle's XPC services are for sandboxed apps, which this is not.
sparkle="$app/Contents/Frameworks/Sparkle.framework"
ditto .build/sparkle/Sparkle.framework "$sparkle"
sparkle_code="$sparkle/Versions/$(readlink "$sparkle/Versions/Current")"
rm -rf "$sparkle_code/XPCServices" "$sparkle/XPCServices"
cp .build/sparkle/LICENSE "$app/Contents/Resources/Sparkle-LICENSE"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>me.0x23.priel</string>
  <key>CFBundleName</key><string>Priel</string>
  <key>CFBundleExecutable</key><string>Priel</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>${version}</string>
  <key>CFBundleShortVersionString</key><string>${version}</string>
  <key>JuistVersion</key><string>$(cat juist/VERSION)</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>NSHumanReadableCopyright</key><string>BSD-3-Clause. juist is by henning mueller; Priel is not part of it.</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  ${updates}
</dict></plist>
PLIST

for tool in juist juistd juistd-launch priel-dns; do
    codesign --force --options runtime --timestamp --sign "$identity" -i "me.0x23.priel.$tool" "$app/Contents/MacOS/$tool"
done
for code in "$sparkle_code/Autoupdate" "$sparkle_code/Updater.app" "$sparkle"; do
    codesign --force --options runtime --timestamp --sign "$identity" "$code"
done
codesign --force --options runtime --timestamp --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
echo "built $app"
