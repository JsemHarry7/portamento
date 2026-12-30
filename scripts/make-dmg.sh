#!/bin/bash
# Sign build/Portamento.app, have Apple notarize it, and pack it for a release:
# build/Portamento-<version>.dmg (first install) and .zip (the app's own updates).
# Works on a copy, build/Portamento.app stays as scripts/build-app.sh left it.
#
# Usage: PORTA_VERSION=0.3 scripts/build-app.sh && scripts/make-dmg.sh
# Env:   PORTA_SIGN    signing identity (default: the Developer ID Application one)
#        PORTA_NOTARY  notarytool keychain profile (default portamento; empty: don't
#                      notarize, for trying the script out). Made once with
#                      xcrun notarytool store-credentials portamento
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Portamento.app"
SIGN="${PORTA_SIGN:-Developer ID Application}"
NOTARY="${PORTA_NOTARY-portamento}"
[ -d "$APP" ] || { echo "no $APP, run scripts/build-app.sh first" >&2; exit 1; }
security find-identity -v -p codesigning | grep -qF "$SIGN" ||
    { echo "no signing identity \"$SIGN\" in the keychain" >&2; exit 1; }
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
OUT="$ROOT/build/Portamento-$VERSION"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir "$WORK/dmg"
ditto "$APP" "$WORK/dmg/Portamento.app"

notarize() {  # notarize <file to upload> <what to staple the ticket to>
    [ -n "$NOTARY" ] || return 0
    # notarytool can exit 0 for a rejected upload, so go by the status
    xcrun notarytool submit "$1" --keychain-profile "$NOTARY" --wait | tee "$WORK/notary.log"
    grep -q "status: Accepted" "$WORK/notary.log" ||
        { echo "not accepted; see xcrun notarytool log <id> --keychain-profile $NOTARY" >&2; exit 1; }
    xcrun stapler staple "$2"
}

codesign --force --options runtime --timestamp --sign "$SIGN" "$WORK/dmg/Portamento.app"
codesign --verify --deep --strict "$WORK/dmg/Portamento.app"
ditto -c -k --keepParent "$WORK/dmg/Portamento.app" "$WORK/app.zip"
notarize "$WORK/app.zip" "$WORK/dmg/Portamento.app"

rm -f "$OUT.zip" "$OUT.dmg"
ditto -c -k --keepParent "$WORK/dmg/Portamento.app" "$OUT.zip"
ln -s /Applications "$WORK/dmg/Applications"
hdiutil create -quiet -volname "Portamento $VERSION" -srcfolder "$WORK/dmg" -format ULFO "$OUT.dmg"
codesign --force --timestamp --sign "$SIGN" "$OUT.dmg"
notarize "$OUT.dmg" "$OUT.dmg"
echo "$OUT.dmg"
echo "$OUT.zip"
