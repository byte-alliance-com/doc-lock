#!/bin/bash
# Copyright 2026 Byte Alliance
# SPDX-License-Identifier: Apache-2.0
#
# Builds build/Doc Lock.app.
#
#   ./build.sh            build the app
#   ./build.sh install    build, then copy it to /Applications
#   ./build.sh dist       build a notarized build/DocLock-<version>.dmg
#
# Set CODESIGN_IDENTITY to choose a signing identity. By default the first
# code-signing identity in your keychain is used, falling back to an ad-hoc
# signature. With an ad-hoc signature macOS asks for Accessibility access
# again after every rebuild.
#
# dist builds a universal binary, signs it with your "Developer ID Application"
# identity and has Apple notarize the disk image. It needs notarytool
# credentials saved in the keychain, once:
#
#   xcrun notarytool store-credentials doclock-notary \
#       --apple-id <apple-id> --team-id <team-id>
#
# Set NOTARY_PROFILE to use a profile saved under another name.
set -euo pipefail
cd "$(dirname "$0")"

MODE="${1:-}"
case "$MODE" in
    "" | install | dist) ;;
    *)
        echo "usage: ./build.sh [install|dist]" >&2
        exit 2
        ;;
esac

APP="build/Doc Lock.app"
ICON="build/AppIcon.icns"
NOTARY_PROFILE="${NOTARY_PROFILE:-doclock-notary}"

mkdir -p build

if [[ ! -f "$ICON" || icon.png -nt "$ICON" || Scripts/make-icon.swift -nt "$ICON" ]]; then
    echo "Preparing icon…"
    ICONSET="build/AppIcon.iconset"
    rm -rf "$ICONSET"
    mkdir -p "$ICONSET"
    swift Scripts/make-icon.swift icon.png build/icon-1024.png
    for size in 16 32 128 256 512; do
        sips -z "$size" "$size" build/icon-1024.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
        double=$((size * 2))
        sips -z "$double" "$double" build/icon-1024.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$ICON"
    rm -rf "$ICONSET"
fi

MENU_ICONS="build/menu-icons"
MENU_ART=(menu-locked.svg menu-unlocked.svg menu-attention.svg)
if [[ ! -f "$MENU_ICONS/.stamp" || -n "$(find "${MENU_ART[@]}" Scripts/make-menu-icons.swift -newer "$MENU_ICONS/.stamp")" ]]; then
    echo "Preparing menu bar icons…"
    rm -rf "$MENU_ICONS"
    mkdir -p "$MENU_ICONS"
    swift Scripts/make-menu-icons.swift "$MENU_ICONS" \
        MenuLocked=menu-locked.svg MenuUnlocked=menu-unlocked.svg MenuAttention=menu-attention.svg
    touch "$MENU_ICONS/.stamp"
fi

echo "Compiling…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
if [[ "$MODE" == "dist" ]]; then
    ARCHS=(arm64 x86_64)
else
    ARCHS=("$(uname -m)")
fi
SLICES=()
for arch in "${ARCHS[@]}"; do
    swiftc -O -swift-version 5 \
        -target "$arch-apple-macos14.0" \
        Sources/DocLock/*.swift \
        -o "build/DocLock-$arch"
    SLICES+=("build/DocLock-$arch")
done
lipo -create "${SLICES[@]}" -output "$APP/Contents/MacOS/DocLock"
rm -f "${SLICES[@]}"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp "$ICON" "$APP/Contents/Resources/AppIcon.icns"
cp "$MENU_ICONS"/*.png "$APP/Contents/Resources/"
cp LICENSE "$APP/Contents/Resources/LICENSE"

IDENTITY="${CODESIGN_IDENTITY:-}"
if [[ "$MODE" == "dist" ]]; then
    if [[ -z "$IDENTITY" ]]; then
        IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk '/"Developer ID Application:/ {print $2; exit}')"
    fi
    if [[ -z "$IDENTITY" ]]; then
        echo "No \"Developer ID Application\" identity in your keychain; set CODESIGN_IDENTITY." >&2
        exit 1
    fi
    echo "Signing for distribution…"
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
else
    if [[ -z "$IDENTITY" ]]; then
        IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk '/^ *1\)/ {print $2}')"
    fi
    if [[ -z "$IDENTITY" ]]; then
        IDENTITY="-"
        echo "Signing ad hoc (no signing identity found)…"
    else
        echo "Signing…"
    fi
    codesign --force --sign "$IDENTITY" "$APP"
fi

echo "Built $APP"

if [[ "$MODE" == "dist" ]]; then
    VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
    DMG="build/DocLock-$VERSION.dmg"
    STAGE="build/dmg"
    NOTARY_LOG="build/notary.log"

    echo "Packaging…"
    rm -rf "$STAGE" "$DMG"
    mkdir -p "$STAGE"
    cp -R "$APP" "$STAGE/"
    ln -s /Applications "$STAGE/Applications"
    hdiutil create -quiet -volname "Doc Lock" -srcfolder "$STAGE" -format UDZO -ov "$DMG"
    rm -rf "$STAGE"
    codesign --force --timestamp --sign "$IDENTITY" "$DMG"

    echo "Notarizing (usually a minute or two)…"
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait 2>&1 | tee "$NOTARY_LOG" || true
    if ! grep -q 'status: Accepted' "$NOTARY_LOG"; then
        SUBMISSION="$(awk '$1 == "id:" {print $2; exit}' "$NOTARY_LOG")"
        if [[ -n "$SUBMISSION" ]]; then
            xcrun notarytool log "$SUBMISSION" --keychain-profile "$NOTARY_PROFILE" >&2 || true
        fi
        echo "Notarization failed; $DMG is signed but not notarized." >&2
        exit 1
    fi
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature "$DMG"

    echo "Ready to distribute: $DMG"
fi

if [[ "$MODE" == "install" ]]; then
    pkill -x DocLock 2>/dev/null || true
    rm -rf "/Applications/Doc Lock.app"
    cp -R "$APP" "/Applications/Doc Lock.app"
    echo "Installed /Applications/Doc Lock.app"
fi
