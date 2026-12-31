#!/bin/bash
# Copyright 2026 Byte Alliance
# SPDX-License-Identifier: Apache-2.0
#
# Tries the installer of updates on made-up apps and disk images: see
# Tests/Trial/main.swift, which this builds and runs. Run it as
# ./build.sh trial.
#
# Everything is made in build/trial and signed with no identity, so nothing
# of yours is used: an app that stands for the copy in place, in a folder
# that stands for Applications, and disk images that hold a newer one, or
# something that is to be refused. The installer does its own work where it
# always does, in a folder macOS gives it among your temporary files, and
# clears that away. Disk images are opened in both places, out of sight, and
# closed again. Doc Lock itself is not started or replaced.
set -euo pipefail
cd "$(dirname "$0")/.."

TRIAL="$PWD/build/trial"
DISK="$TRIAL/disk"
# What the trial's program is called. macOS names the folder the installer
# works in after it, which is how what a trial left behind is found.
PROGRAM="doclock-trial"

# Whatever happens, no image of the trial's is left open, and nothing of it
# is left that the next trial could not clear away: also after a trial that
# was stopped half way.
tidy() {
    hdiutil detach "$DISK" -force >/dev/null 2>&1 || true
    hdiutil info 2>/dev/null | awk -v made="$TRIAL/" -v work="/TemporaryItems/NSIRD_${PROGRAM}_" '
        $1 == "image-path" { found = index($0, made) || index($0, work) }
        found && /^\/dev\/disk/ { print $1; found = 0 }' |
        while read -r device; do hdiutil detach "$device" -force >/dev/null 2>&1 || true; done
    if [[ -n "${TMPDIR:-}" ]]; then
        rm -rf "${TMPDIR%/}/TemporaryItems/NSIRD_${PROGRAM}_"* 2>/dev/null || true
    fi
    # One of the apps is made read-only for a moment.
    [[ -d "$TRIAL" ]] && chmod -R u+w "$TRIAL" 2>/dev/null || true
}
trap tidy EXIT
tidy
rm -rf "$TRIAL"
mkdir -p "$TRIAL" "$DISK"

echo "Making apps and disk images to try…"
NATIVE="$(uname -m)"
if [[ "$NATIVE" == arm64 ]]; then OTHER=x86_64; else OTHER=arm64; fi
: > "$TRIAL/empty.swift"
# A program that does nothing: for this kind of Mac, for the other kind, and
# for both.
swiftc -O -target "$NATIVE-apple-macos14.0" "$TRIAL/empty.swift" -o "$TRIAL/executable"
swiftc -O -target "$OTHER-apple-macos14.0" "$TRIAL/empty.swift" -o "$TRIAL/executable-other"
lipo -create "$TRIAL/executable" "$TRIAL/executable-other" -output "$TRIAL/executable-both"

# An app in a folder: the folder, its version, its bundle identifier, the
# program in it (the one for this Mac if none is named), and what more its
# Info.plist is to say.
app() {
    local bundle="$TRIAL/$1/Doc Lock.app"
    rm -rf "${TRIAL:?}/$1"
    mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
    cp "$TRIAL/${4:-executable}" "$bundle/Contents/MacOS/DocLock"
    echo "A resource of version $2" > "$bundle/Contents/Resources/note.txt"
    /usr/libexec/PlistBuddy -c "Add :CFBundleExecutable string DocLock" -c "Add :CFBundleIdentifier string $3" \
        -c "Add :CFBundlePackageType string APPL" -c "Add :CFBundleShortVersionString string $2" \
        -c "Add :CFBundleVersion string 1" "$bundle/Contents/Info.plist" >/dev/null
    if [[ -n "${5:-}" ]]; then
        /usr/libexec/PlistBuddy -c "$5" "$bundle/Contents/Info.plist" >/dev/null
    fi
    codesign --force --sign - --identifier "$3" "$bundle" 2>/dev/null
}
# A disk image of a folder: the folder, the image, and "unsigned" to leave it so.
image() {
    hdiutil create -quiet -volname "Doc Lock" -srcfolder "$TRIAL/$1" -format UDZO -ov "$TRIAL/$2"
    [[ "${3:-}" == unsigned ]] || codesign --force --sign - --identifier trial-image "$TRIAL/$2" 2>/dev/null
}

app Applications 1.0 com.example.trial
app locked 1.0 com.example.trial
app new 2.0 com.example.trial
image new good.dmg
# What is given away is for both kinds of Mac, as this one is.
app universal 2.1 com.example.trial executable-both
image universal universal.dmg
image new unsigned.dmg unsigned
# Changed after it was signed, where every look at a signature notices.
app tampered 2.0 com.example.trial
echo "Changed after signing" > "$TRIAL/tampered/Doc Lock.app/Contents/Resources/note.txt"
image tampered tampered.dmg
# And where only a thorough one does: something put beside what was signed,
app rooted 2.0 com.example.trial
echo "Put here after signing" > "$TRIAL/rooted/Doc Lock.app/extra.txt"
image rooted rooted.dmg
# and the program for the other kind of Mac changed, in an app for both.
app slice 2.0 com.example.trial executable-both
read -r OFFSET <<<"$(lipo -detailed_info "$TRIAL/slice/Doc Lock.app/Contents/MacOS/DocLock" |
    awk -v other="$OTHER" '$1 == "architecture" { arch = $2 } $1 == "offset" && arch == other { print $2 }')"
printf '\377' | dd of="$TRIAL/slice/Doc Lock.app/Contents/MacOS/DocLock" bs=1 seek=$((OFFSET + 1024)) conv=notrunc 2>/dev/null
image slice slice.dmg
app other 2.0 com.example.other
image other other.dmg
mkdir -p "$TRIAL/link"
ln -s /System/Applications/Calculator.app "$TRIAL/link/Doc Lock.app"
image link link.dmg
mkdir -p "$TRIAL/empty"
echo "No app here" > "$TRIAL/empty/readme.txt"
image empty empty.dmg
app old 0.9 com.example.trial
image old old.dmg
# Nothing this Mac can run: one that needs a macOS there is not yet, and one
# for the other kind of Mac alone.
app future 2.0 com.example.trial executable "Add :LSMinimumSystemVersion string 99.0"
image future future.dmg
app foreign 2.0 com.example.trial executable-other
image foreign foreign.dmg
# A program signed as a disk image would be, for the trial to put a disk
# image nobody signed after.
cp "$TRIAL/executable" "$TRIAL/program"
codesign --force --sign - --identifier trial-image "$TRIAL/program" 2>/dev/null

# A disk that cannot exchange two things in one step, as few can not.
hdiutil create -quiet -size 8m -fs ExFAT -volname Trial -ov "$TRIAL/disk.dmg"
hdiutil attach "$TRIAL/disk.dmg" -nobrowse -noautoopen -mountpoint "$DISK" >/dev/null 2>&1

echo "Compiling the trial…"
SOURCES=()
for source in Sources/DocLock/*.swift; do
    [[ "$source" == */main.swift ]] || SOURCES+=("$source")
done
swiftc -swift-version 5 -target "$NATIVE-apple-macos14.0" "${SOURCES[@]}" Tests/Trial/main.swift -o "$TRIAL/$PROGRAM"
"$TRIAL/$PROGRAM" "$TRIAL" "$DISK"
