#!/bin/bash
# Copyright 2026 Byte Alliance
# SPDX-License-Identifier: Apache-2.0
#
# Builds build/Doc Lock.app.
#
#   ./build.sh            build the app
#   ./build.sh install    build, then copy it to /Applications
#   ./build.sh dist       build a notarized build/DocLock-<version>.dmg
#   ./build.sh test       run the tests in Tests/, which need no displays,
#                         and check the translations against the code
#   ./build.sh coverage   run the tests and report line and region coverage
#                         of every source file, tested or not; fails unless
#                         the logic, the fetcher of updates, and the views
#                         if they could be tested, are covered in full
#   ./build.sh mutate     change each condition in the logic in turn and
#                         check that a test notices (see Scripts/mutate.py);
#                         takes most of an hour, or minutes for the files
#                         named after it: ./build.sh mutate Zones DockKeeper
#   ./build.sh trial      try the installer of updates on made-up apps and
#                         disk images in build/trial, signed with no identity
#                         (see Scripts/update-trial.sh); opens disk images
#                         there, out of sight, and closes them again. Then
#                         try dist itself, in a checkout of its own in
#                         build/release-trial, with stand-ins for the tools
#                         that sign and notarize (see Scripts/release-trial.sh)
#
# What Doc Lock says in other languages is in Resources/<language>.lproj.
# Scripts/strings.py checks it against the English in the code before any
# build or test: a translation of words the code no longer says stops it,
# and so, for dist, do words a language has no translation for.
#
# Set CODESIGN_IDENTITY to choose a signing identity. By default the first
# code-signing identity in your keychain is used, falling back to an ad-hoc
# signature. With an ad-hoc signature macOS asks for Accessibility access
# again after every rebuild. The certificate used is named before signing.
# Every build is signed for the hardened runtime, so that no other program
# can put code of its own into Doc Lock and borrow its Accessibility access.
#
# dist builds a universal binary, signs it with your "Developer ID Application"
# identity and has Apple notarize the disk image. It needs notarytool
# credentials saved in the keychain, once:
#
#   xcrun notarytool store-credentials doclock-notary \
#       --apple-id <apple-id> --team-id <team-id>
#
# Set NOTARY_PROFILE to use a profile saved under another name.
#
# What dist makes is what the copies of Doc Lock already out there will take
# for the next one, so it is held to more than the other builds:
#
#   - Everything it is built from has to be committed. It stops if a file
#     that git follows has been changed, or if there is a file that git
#     does not follow among the sources, the resources or the scripts.
#   - It has to be signed with the Developer ID of the team named in
#     RELEASE_TEAM, which is set below, and stops before anything is built
#     if no team is named or the certificate is another's. Once signed, the
#     app and the disk image are held to what a copy of Doc Lock asks of an
#     update's signature before it takes it.
#   - The disk image is build/DocLock-<version>.unnotarized.dmg until Apple
#     has notarized it and macOS takes it, and gets its name only then. An
#     image under that name is one that can be given away.
set -euo pipefail
cd "$(dirname "$0")"

MODE="${1:-}"
case "$MODE" in
    "" | install | dist | test | coverage | mutate | trial) ;;
    *)
        echo "usage: ./build.sh [install|dist|test|coverage|mutate [File ...]|trial]" >&2
        exit 2
        ;;
esac

if [[ "$MODE" == "mutate" ]]; then
    shift
    exec /usr/bin/env python3 Scripts/mutate.py "$@"
fi

if [[ "$MODE" == "trial" ]]; then
    Scripts/update-trial.sh
    exec Scripts/release-trial.sh
fi

APP="build/Doc Lock.app"
ICON="build/AppIcon.icns"
NOTARY_PROFILE="${NOTARY_PROFILE:-doclock-notary}"
# The team whose Developer ID releases are signed with: the ten letters and
# digits in brackets at the end of its certificate's name, as in "Developer
# ID Application: Name (TEAM)". A copy of Doc Lock takes an update only from
# the team that signed the copy itself. So a release signed by another team
# is one that no copy out there would update to, and whose own copies would
# take updates from that team and no other. Name the team here, between the
# hyphen and the closing brace, and commit that. Or name it for one run:
#
#   RELEASE_TEAM=<team> ./build.sh dist
RELEASE_TEAM="${RELEASE_TEAM:-7ZG27VLRTS}"

# Prints the name of the certificate behind a signing identity, which may be
# given as a hash or as part of a name. Prints nothing if it is not found.
certificate_name() {
    security find-identity -v -p codesigning 2>/dev/null |
        awk -v id="$1" -F'"' 'NF >= 3 && index($0, id) { print $2; exit }'
}

# Checked before a release is built, so that nothing is built in vain.
IDENTITY="${CODESIGN_IDENTITY:-}"
if [[ "$MODE" == "dist" ]]; then
    # What is given away is what is committed, and nothing else: it can be
    # built again from the commit, and what went into it can be read there.
    if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        echo "dist builds a release from what is committed, and this folder is not a git checkout." >&2
        exit 1
    fi
    # Changes to the files git follows, wherever they are. And files it
    # does not follow where the build takes whatever it finds: every Swift
    # file among the sources is compiled, every language among the
    # resources is put into the app, and a script looks beside itself for
    # what it is told to import. Ignored files count there too. The
    # Finder's own notes on a folder are nothing the build reads.
    CHANGED="$(git status --porcelain --untracked-files=no)"
    STRAY="$(git ls-files --others -- Sources Resources Scripts | grep -Ev '(^|/)\.DS_Store$' || true)"
    if [[ -n "$CHANGED" || -n "$STRAY" ]]; then
        echo "dist builds a release from what is committed. Commit these first, or put them aside:" >&2
        if [[ -n "$CHANGED" ]]; then echo "$CHANGED" >&2; fi
        if [[ -n "$STRAY" ]]; then echo "$STRAY" | sed 's/^/?? /' >&2; fi
        exit 1
    fi

    if [[ ! "$RELEASE_TEAM" =~ ^[A-Z0-9]{10}$ ]]; then
        if [[ -z "$RELEASE_TEAM" ]]; then
            echo "No team is named for releases to be signed by." >&2
        else
            echo "RELEASE_TEAM is \"$RELEASE_TEAM\", which is not the ten capital letters and digits of a team." >&2
        fi
        # The certificates a release can be signed with, to copy the team from.
        FOUND="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/"Developer ID Application:/ {print $2}')"
        if [[ -n "$FOUND" ]]; then
            echo "A team is the ten letters and digits in brackets at the end of its certificate's name." >&2
            echo "Your keychain has:" >&2
            echo "$FOUND" | sed 's/^/    /' >&2
            echo "Put the team's where RELEASE_TEAM is set in build.sh, commit that, and run this again." >&2
        else
            echo "Put the team's ten letters and digits where RELEASE_TEAM is set in build.sh, and commit" >&2
            echo "that. A release also needs the team's \"Developer ID Application\" certificate in your" >&2
            echo "keychain, and none was found." >&2
        fi
        exit 1
    fi
    if [[ "$IDENTITY" == "-" ]]; then
        echo "A release cannot be signed ad hoc: it needs the \"Developer ID Application\" certificate of team $RELEASE_TEAM." >&2
        exit 1
    fi
    if [[ -z "$IDENTITY" ]]; then
        # The team's own, should there be more than one in the keychain.
        IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null |
            awk -v team="($RELEASE_TEAM)\"" '/"Developer ID Application:/ && index($0, team) {print $2; exit}')"
        if [[ -z "$IDENTITY" ]]; then
            echo "No \"Developer ID Application\" identity of team $RELEASE_TEAM in your keychain; set CODESIGN_IDENTITY." >&2
            exit 1
        fi
    else
        # One chosen by hand is judged by its name here, so as to stop
        # before minutes are spent on building. What decides is the
        # signature itself, once there is one: see where the app is signed.
        CERTIFICATE="$(certificate_name "$IDENTITY" || true)"
        if [[ -n "$CERTIFICATE" && "$CERTIFICATE" != "Developer ID Application: "*" ($RELEASE_TEAM)" ]]; then
            echo "The certificate that would be used, \"$CERTIFICATE\", is not the \"Developer ID Application\" certificate of team $RELEASE_TEAM." >&2
            exit 1
        fi
    fi

    # Whatever is found under the release's name from here on is of this
    # run: an image of an earlier one is not left to be taken for it.
    VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
    DMG="build/DocLock-$VERSION.dmg"
    # What the disk image is called until Apple has notarized it.
    UNNOTARIZED="build/DocLock-$VERSION.unnotarized.dmg"
    rm -f "$DMG" "$UNNOTARIZED"
    echo "Building release $VERSION from commit $(git rev-parse --short HEAD), to be signed by team $RELEASE_TEAM."
fi

mkdir -p build

# A release's icons are made afresh from the drawings that are committed,
# and not taken from an earlier build because they look new enough.
if [[ "$MODE" == "dist" ]]; then
    rm -rf build/AppIcon.icns build/menu-icons
fi

# A build to be given away says nothing in English to someone who was
# promised their own language.
if [[ "$MODE" == "dist" ]]; then
    /usr/bin/env python3 Scripts/strings.py --complete
else
    /usr/bin/env python3 Scripts/strings.py
fi

# Everything but the app's entry point is compiled into the tests.
TESTED=()
for source in Sources/DocLock/*.swift; do
    [[ "$source" == */main.swift ]] || TESTED+=("$source")
done

# What the tests are held to. The logic has no AppKit in it and can be run
# anywhere, so every line and region of it is to be covered. The views draw,
# and are tested without being shown wherever there is a login session to
# draw in. The rest is the thin layer that talks to macOS: the event tap,
# other apps' windows, the menu bar. Only a running app exercises that,
# but for what of it can be given something made up in place of the real
# thing: the fetcher of updates, which is tried against made-up answers in
# place of the network, and so is covered in full too. The installer of
# updates is tried by ./build.sh trial.
# Scripts/mutate.py has the same list of logic.
LOGIC=(Geometry RetryPolicy Zones ZoneLayoutStore TapPolicy DockGuard Preferences
       DockKeeper MenuModel SnapTracker SnapMemory WindowSnapper ZoneCanvasModel ZoneEditorModel
       Words Updates Updater Diagnostics SetupModel SettingsModel)
VIEWS=(ZoneEditor ZoneOverlay MenuRenderer SetupWindow UpdateWindow SettingsWindow)
STUBBED=(UpdateFetcher)
SYSTEM=(AppDelegate Displays DockLocator EventTap SnapSurface UpdateInstaller)

if [[ "$MODE" == "coverage" ]]; then
    COVERAGE="build/coverage"
    rm -rf "$COVERAGE"
    mkdir -p "$COVERAGE"
    echo "Compiling tests with coverage…"
    swiftc -swift-version 5 \
        -target "$(uname -m)-apple-macos14.0" \
        -profile-generate -profile-coverage-mapping \
        "${TESTED[@]}" Tests/*.swift \
        -o "$COVERAGE/tests"
    # Coverage is reported even when a check fails, and the failure kept.
    STATUS=0
    LLVM_PROFILE_FILE="$COVERAGE/tests.profraw" "$COVERAGE/tests" | tee "$COVERAGE/tests.log" || STATUS=$?
    xcrun llvm-profdata merge "$COVERAGE/tests.profraw" -o "$COVERAGE/tests.profdata"
    xcrun llvm-cov report "$COVERAGE/tests" -instr-profile="$COVERAGE/tests.profdata" "${TESTED[@]}" \
        | tee "$COVERAGE/report.txt"
    xcrun llvm-cov show "$COVERAGE/tests" -instr-profile="$COVERAGE/tests.profdata" \
        -format=html -output-dir="$COVERAGE/html" "${TESTED[@]}"
    echo "Line by line: $COVERAGE/html/index.html"

    # The report's columns: file, regions, regions missed, their cover,
    # functions, functions missed, their cover, lines, lines missed.
    missed() {
        awk -v file="$1.swift" '$1 == file { print $3 + 0, $9 + 0; found = 1 } END { if (!found) print "? ?" }' \
            "$COVERAGE/report.txt"
    }
    # Whether the files named are covered in full, saying which are not.
    covered() {
        local name regions lines whole=0
        for name in "$@"; do
            read -r regions lines <<<"$(missed "$name")"
            if [[ "$regions" != 0 || "$lines" != 0 ]]; then
                echo "  $name.swift: $lines lines and $regions regions are not covered" >&2
                whole=1
            fi
        done
        return "$whole"
    }
    echo
    for source in "${TESTED[@]}"; do
        name="$(basename "$source" .swift)"
        case " ${LOGIC[*]} ${VIEWS[*]} ${STUBBED[*]} ${SYSTEM[*]} " in
            *" $name "*) ;;
            *)
                echo "$name.swift is not listed in build.sh as logic, a view or part of the system layer." >&2
                STATUS=1
                ;;
        esac
    done
    if covered "${LOGIC[@]}"; then
        echo "Logic: every line and region of ${#LOGIC[@]} files is covered."
    else
        echo "The logic is to be covered in full." >&2
        STATUS=1
    fi
    if covered "${STUBBED[@]}"; then
        echo "Tried against made-up answers: every line and region of ${#STUBBED[@]} file is covered."
    else
        echo "What is tried against made-up answers is to be covered in full." >&2
        STATUS=1
    fi
    if ! grep -q '^View tests ran' "$COVERAGE/tests.log"; then
        echo "Views: not tested here, there being no login session to draw in."
    elif covered "${VIEWS[@]}"; then
        echo "Views: every line and region of ${#VIEWS[@]} files is covered."
    else
        echo "The views are to be covered in full." >&2
        STATUS=1
    fi
    echo "System layer: ${#SYSTEM[@]} files and main.swift, which only a running app exercises."
    exit "$STATUS"
fi

if [[ "$MODE" == "test" ]]; then
    echo "Compiling tests…"
    swiftc -swift-version 5 \
        -target "$(uname -m)-apple-macos14.0" \
        "${TESTED[@]}" Tests/*.swift \
        -o build/tests
    exec build/tests
fi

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
# Without this a drawing that has gone missing would leave the icons made
# from it earlier in use, and nothing would say so.
for art in "${MENU_ART[@]}" Scripts/make-menu-icons.swift; do
    if [[ ! -f "$art" ]]; then
        echo "$art is missing; the menu bar icons are made from it." >&2
        exit 1
    fi
done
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
# The words in other languages, as the property lists Xcode would make of
# them: read without the leniency of the format they are written in.
for table in Resources/*.lproj/Localizable.strings; do
    language="$(basename "$(dirname "$table")")"
    mkdir -p "$APP/Contents/Resources/$language"
    plutil -convert binary1 -o "$APP/Contents/Resources/$language/Localizable.strings" "$table"
done

if [[ "$MODE" == "dist" ]]; then
    # Which identity was settled before anything was built.
    SIGN_OPTIONS=(--options runtime --timestamp)
else
    if [[ -z "$IDENTITY" ]]; then
        IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk '/^ *1\)/ {print $2}')"
    fi
    # The hardened runtime for every build, not only the ones given away.
    # Doc Lock has Accessibility access, and without the hardened runtime
    # any program of this user's could have it load a library of its own
    # (DYLD_INSERT_LIBRARIES) and use that access.
    SIGN_OPTIONS=(--options runtime)
fi
# Say which certificate is about to be used, so the wrong one cannot slip by.
if [[ -z "$IDENTITY" ]]; then
    IDENTITY="-"
    echo "Signing ad hoc (no signing identity found)…"
elif [[ "$IDENTITY" == "-" ]]; then
    echo "Signing ad hoc…"
else
    # Naming it is a courtesy; failing to must not stop the build.
    CERTIFICATE="$(certificate_name "$IDENTITY" || true)"
    echo "Signing with certificate: ${CERTIFICATE:-$IDENTITY (not found in your keychain)}"
fi
codesign --force "${SIGN_OPTIONS[@]}" --sign "$IDENTITY" "$APP"

echo "Built $APP"

if [[ "$MODE" == "dist" ]]; then
    BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' Resources/Info.plist)"
    STAGE="build/dmg"
    NOTARY_LOG="build/notary.log"
    rm -rf "$STAGE" "$NOTARY_LOG"

    # What a copy of Doc Lock asks of an update's signature before it takes
    # it, in the words of Signing in Sources/DocLock/Updates.swift: Apple's
    # root, its certificate for Developer IDs, a certificate for signing
    # apps with one, and the team it was issued to. A release that is not
    # that is one no copy would update to, and is found out here and not
    # by them.
    RELEASE_SIGNATURE="anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists"
    RELEASE_SIGNATURE+=" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
    RELEASE_SIGNATURE+=" and certificate leaf[subject.OU] = \"$RELEASE_TEAM\""
    # The equals sign is how codesign is told that these are the words of a
    # requirement, and not the name of a file that holds one.
    if ! codesign --verify --deep --strict --test-requirement "=$RELEASE_SIGNATURE and identifier \"$BUNDLE_ID\"" "$APP"; then
        echo "$APP is not $BUNDLE_ID signed with the Developer ID of team $RELEASE_TEAM, and is not a release." >&2
        exit 1
    fi

    echo "Packaging…"
    mkdir -p "$STAGE"
    cp -R "$APP" "$STAGE/"
    ln -s /Applications "$STAGE/Applications"
    hdiutil create -quiet -volname "Doc Lock" -srcfolder "$STAGE" -format UDZO -ov "$UNNOTARIZED"
    rm -rf "$STAGE"
    # A signature names what it signs after the file, unless it is told what
    # to call it: without this the release would go on saying "unnotarized".
    codesign --force --timestamp --identifier "DocLock-$VERSION" --sign "$IDENTITY" "$UNNOTARIZED"
    if ! codesign --verify --strict --test-requirement "=$RELEASE_SIGNATURE" "$UNNOTARIZED"; then
        echo "$UNNOTARIZED is not signed with the Developer ID of team $RELEASE_TEAM, and is not a release." >&2
        exit 1
    fi

    echo "Notarizing (usually a minute or two)…"
    xcrun notarytool submit "$UNNOTARIZED" --keychain-profile "$NOTARY_PROFILE" --wait 2>&1 | tee "$NOTARY_LOG" || true
    if ! grep -q 'status: Accepted' "$NOTARY_LOG"; then
        SUBMISSION="$(awk '$1 == "id:" {print $2; exit}' "$NOTARY_LOG")"
        if [[ -n "$SUBMISSION" ]]; then
            xcrun notarytool log "$SUBMISSION" --keychain-profile "$NOTARY_PROFILE" >&2 || true
        fi
        echo "Notarization failed; $UNNOTARIZED is signed but not notarized, and is not to be given away." >&2
        exit 1
    fi
    xcrun stapler staple "$UNNOTARIZED"
    spctl --assess --type open --context context:primary-signature "$UNNOTARIZED"
    # Notarized, and macOS takes it: only now is it the release.
    mv "$UNNOTARIZED" "$DMG"

    echo "Ready to distribute: $DMG"
    echo "SHA-256: $(shasum -a 256 "$DMG" | awk '{print $1}')"
fi

if [[ "$MODE" == "install" ]]; then
    pkill -x DocLock 2>/dev/null || true
    rm -rf "/Applications/Doc Lock.app"
    cp -R "$APP" "/Applications/Doc Lock.app"
    echo "Installed /Applications/Doc Lock.app"
fi
