#!/bin/bash
# Copyright 2026 Byte Alliance
# SPDX-License-Identifier: Apache-2.0
#
# Tries the build of a release, ./build.sh dist: what it will not build a
# release from, whose certificate it will not sign one with, and what becomes
# of the disk image when the release is refused further on. Run it as
# ./build.sh trial.
#
# The release is built in a checkout of its own in build/release-trial, made
# of the files git follows here, as they are now. First on its PATH are
# stand-ins for the tools that ask the keychain, sign, send to Apple and ask
# Gatekeeper. So no certificate of yours is used, or so much as looked for,
# and nothing is sent anywhere. Nor is Doc Lock itself built: a program of
# one line stands for it, to save the minutes.
#
# The stand-ins keep a list of what they were asked, which is most of what
# the trial goes by. The one for codesign signs with no identity, and
# verifies with the real codesign, held only to the identifier that was
# asked for. What the real one makes of the whole of what a release's
# signature is held to is tried at the end, on the image the trial made.
set -euo pipefail
cd "$(dirname "$0")/.."

TRIAL="$PWD/build/release-trial"
CHECKOUT="$TRIAL/checkout"
SAID="$TRIAL/said.txt"
export TRIAL_ASKED="$TRIAL/asked.txt"
export TRIAL_PROGRAM="$TRIAL/program.swift"

rm -rf "$TRIAL"
mkdir -p "$CHECKOUT" "$TRIAL/bin"

echo "Making a checkout to build a release in…"
if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "This folder is not a git checkout, and a release is built from one." >&2
    exit 1
fi
git ls-files -z | while IFS= read -r -d '' file; do
    if [[ -e "$file" ]]; then printf '%s\0' "$file"; fi
done | tar --null -T - -cf - | tar -xf - -C "$CHECKOUT"
# The script that is tried is the one here, committed or not.
cp build.sh "$CHECKOUT/build.sh"
(
    cd "$CHECKOUT"
    git -c init.defaultBranch=trial init -q .
    git add -A -f .
    git -c user.name="Release Trial" -c user.email=trial@example.invalid -c commit.gpgsign=false \
        -c core.hooksPath=/dev/null commit -q -m "What the trial builds a release from"
)
COMMIT="$(git -C "$CHECKOUT" rev-parse --short HEAD)"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' Resources/Info.plist)"

echo 'print("This stands for Doc Lock.")' > "$TRIAL_PROGRAM"

# The keychain: the made-up certificates in TRIAL_IDENTITIES, one to a line,
# each under a made-up hash that is its number in the list.
cat > "$TRIAL/bin/security" <<'EOF'
#!/bin/bash
echo "security $*" >> "$TRIAL_ASKED"
[[ "${1:-}" == "find-identity" ]] || exit 1
n=0
while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    n=$((n + 1))
    printf '  %d) %040d "%s"\n' "$n" "$n" "$line"
done <<< "${TRIAL_IDENTITIES:-}"
echo "     $n valid identities found"
EOF

# codesign: signs whatever it is asked to sign with no identity and asks for
# no timestamp. What it is asked to verify the real codesign verifies, held
# to the identifier asked for and not to whose certificate signed it, unless
# TRIAL_REFUSE names the app or the image: then it is refused.
cat > "$TRIAL/bin/codesign" <<'EOF'
#!/bin/bash
printf 'codesign' >> "$TRIAL_ASKED"
for word in "$@"; do printf ' [%s]' "$word" >> "$TRIAL_ASKED"; done
echo >> "$TRIAL_ASKED"
words=(); verify=""; requirement=""; target="${@: -1}"
i=1
while [[ $i -le $# ]]; do
    word="${!i}"
    case "$word" in
        --verify) verify=1; words+=("$word") ;;
        --test-requirement) i=$((i + 1)); requirement="${!i}" ;;
        --sign) i=$((i + 1)); words+=(--sign -) ;;
        --timestamp) ;;
        *) words+=("$word") ;;
    esac
    i=$((i + 1))
done
if [[ -n "$verify" ]]; then
    case "$target" in
        *.app) what=app ;;
        *) what=image ;;
    esac
    if [[ "${TRIAL_REFUSE:-}" == "$what" ]]; then
        echo "test-requirement: code failed to satisfy specified code requirement(s)" >&2
        exit 3
    fi
    identifier='identifier "([^"]+)"'
    if [[ "$requirement" =~ $identifier ]]; then
        rest=$((${#words[@]} - 1))
        exec /usr/bin/codesign "${words[@]:0:$rest}" --test-requirement "=identifier \"${BASH_REMATCH[1]}\"" "$target"
    fi
fi
exec /usr/bin/codesign "${words[@]}"
EOF

# xcrun: Apple's notary service and the stapler, answering what TRIAL_NOTARY
# says without either being asked. Anything else goes to the real xcrun.
cat > "$TRIAL/bin/xcrun" <<'EOF'
#!/bin/bash
echo "xcrun $*" >> "$TRIAL_ASKED"
if [[ "${1:-}" == "notarytool" && "${2:-}" == "submit" ]]; then
    if [[ "${TRIAL_NOTARY:-Accepted}" == "unreachable" ]]; then
        echo "Error: The network connection was lost." >&2
        exit 1
    fi
    echo "Conducting pre-submission checks for $(basename "$3") and initiating connection to the Apple notary service..."
    echo "  id: 11111111-2222-3333-4444-555555555555"
    echo "Processing complete"
    echo "  id: 11111111-2222-3333-4444-555555555555"
    echo "  status: ${TRIAL_NOTARY:-Accepted}"
    exit 0
elif [[ "${1:-}" == "notarytool" && "${2:-}" == "log" ]]; then
    echo '{ "status": "Invalid", "issues": [ { "message": "A made-up reason." } ] }'
    exit 0
elif [[ "${1:-}" == "stapler" ]]; then
    echo "The staple and validate action worked!"
    exit 0
fi
exec /usr/bin/xcrun "$@"
EOF

# Gatekeeper, answering what TRIAL_GATEKEEPER says.
cat > "$TRIAL/bin/spctl" <<'EOF'
#!/bin/bash
echo "spctl $*" >> "$TRIAL_ASKED"
if [[ "${TRIAL_GATEKEEPER:-accepted}" == "accepted" ]]; then
    echo "${@: -1}: accepted"
    exit 0
fi
echo "${@: -1}: rejected" >&2
exit 3
EOF

# The compiler: the program of one line, for the kind of Mac asked for.
cat > "$TRIAL/bin/swiftc" <<'EOF'
#!/bin/bash
target=""; output=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        -target) target="$2"; shift ;;
        -o) output="$2"; shift ;;
    esac
    shift
done
echo "swiftc -target $target -o $output" >> "$TRIAL_ASKED"
exec /usr/bin/swiftc -target "$target" "$TRIAL_PROGRAM" -o "$output"
EOF
chmod +x "$TRIAL/bin/"*

PASSED=0
FAILED=0
STATUS=0
# check <what is expected> <something that is true if it is so>
check() {
    local what="$1"
    shift
    if "$@"; then
        PASSED=$((PASSED + 1))
    else
        FAILED=$((FAILED + 1))
        echo "FAIL: $what"
    fi
}
said() { grep -qF -- "$1" "$SAID"; }
unsaid() { ! grep -qF -- "$1" "$SAID"; }
asked() { grep -qF -- "$1" "$TRIAL_ASKED"; }
unasked() { ! grep -qF -- "$1" "$TRIAL_ASKED"; }
there() { [[ -e "$CHECKOUT/$1" ]]; }
gone() { [[ ! -e "$CHECKOUT/$1" ]]; }
stopped() { [[ "$STATUS" -ne 0 ]]; }
ended() { [[ "$STATUS" -eq "$1" ]]; }
is() { [[ "$1" == "$2" ]]; }
# Whether macOS can read $1 as a requirement.
reads() { csreq -r "$1" -t >/dev/null 2>&1; }
# Whether the first thing asked that says $1 came before the first that says $2.
sooner() {
    local first second
    first="$(grep -nF -- "$1" "$TRIAL_ASKED" | head -1 | cut -d: -f1)"
    second="$(grep -nF -- "$2" "$TRIAL_ASKED" | head -1 | cut -d: -f1)"
    [[ -n "$first" && -n "$second" && "$first" -lt "$second" ]]
}
# build <mode> <NAME=value>…: ./build.sh in the checkout, with those set and
# nothing of the kind taken from whoever runs the trial.
build() {
    local mode="$1"
    shift
    : > "$TRIAL_ASKED"
    STATUS=0
    (
        cd "$CHECKOUT"
        # shellcheck disable=SC2086
        env -u CODESIGN_IDENTITY -u RELEASE_TEAM -u NOTARY_PROFILE PATH="$TRIAL/bin:$PATH" "$@" ./build.sh $mode
    ) > "$SAID" 2>&1 || STATUS=$?
}
release() { build dist "$@"; }
restore() { git -C "$CHECKOUT" checkout -q -- "$@"; }

TEAM=ABCDE12345
OURS="Developer ID Application: Trial Team ($TEAM)"
THEIRS="Developer ID Application: Someone Else (ZZZZZ99999)"
DEVELOPMENT="Apple Development: Trial Person (QQQQQ11111)"
KEYCHAIN="$DEVELOPMENT"$'\n'"$THEIRS"$'\n'"$OURS"
# The made-up hash of the certificate that is that far down the keychain.
hash_of() { printf '%040d' "$1"; }
IMAGE="build/DocLock-$VERSION.dmg"
UNNOTARIZED="build/DocLock-$VERSION.unnotarized.dmg"
# What a release's signature is held to: the words of Signing.requirement in
# Sources/DocLock/Updates.swift, which the tests have by heart as well.
SIGNATURE="=anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists"
SIGNATURE+=" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
SIGNATURE+=" and certificate leaf[subject.OU] = \"$TEAM\""

echo "Trying what is not committed…"
echo "# changed" >> "$CHECKOUT/README.md"
release "RELEASE_TEAM=$TEAM" "TRIAL_IDENTITIES=$OURS"
check "a file that was changed stops the release" stopped
check "and is named" said " M README.md"
check "with what to do about it" said "dist builds a release from what is committed. Commit these first, or put them aside:"
check "before anything is built" gone build
check "or signed" unasked "codesign"
check "or the keychain is asked" unasked "security"
restore README.md

echo "// changed" >> "$CHECKOUT/Sources/DocLock/main.swift"
git -C "$CHECKOUT" add Sources/DocLock/main.swift
release "RELEASE_TEAM=$TEAM" "TRIAL_IDENTITIES=$OURS"
check "a change that is staged stops it" stopped
check "and is named" said "M  Sources/DocLock/main.swift"
git -C "$CHECKOUT" reset -q HEAD -- Sources/DocLock/main.swift
restore Sources/DocLock/main.swift

rm "$CHECKOUT/LICENSE"
release "RELEASE_TEAM=$TEAM" "TRIAL_IDENTITIES=$OURS"
check "a file that was deleted stops it" stopped
check "and is named" said " D LICENSE"
restore LICENSE

echo 'let stray = 1' > "$CHECKOUT/Sources/DocLock/Stray.swift"
release "RELEASE_TEAM=$TEAM" "TRIAL_IDENTITIES=$OURS"
check "a source that git does not follow stops it" stopped
check "and is named" said "?? Sources/DocLock/Stray.swift"
check "before anything is built" gone build
rm "$CHECKOUT/Sources/DocLock/Stray.swift"

mkdir -p "$CHECKOUT/Resources/zz.lproj"
echo '"a" = "b";' > "$CHECKOUT/Resources/zz.lproj/Localizable.strings"
cp "$CHECKOUT/.git/info/exclude" "$TRIAL/exclude"
echo "Resources/zz.lproj/" >> "$CHECKOUT/.git/info/exclude"
check "a language that git was told to ignore is not shown by git status" is "$(git -C "$CHECKOUT" status --porcelain)" ""
release "RELEASE_TEAM=$TEAM" "TRIAL_IDENTITIES=$OURS"
check "but stops the release all the same" stopped
check "and is named" said "?? Resources/zz.lproj/Localizable.strings"
rm -rf "$CHECKOUT/Resources/zz.lproj"
cp "$TRIAL/exclude" "$CHECKOUT/.git/info/exclude"

# Python looks beside a script for what the script imports.
echo 'raise SystemExit("This was run.")' > "$CHECKOUT/Scripts/json.py"
release "RELEASE_TEAM=$TEAM" "TRIAL_IDENTITIES=$OURS"
check "something put among the scripts stops it" stopped
check "and is named" said "?? Scripts/json.py"
check "and was not run" unsaid "This was run."
rm "$CHECKOUT/Scripts/json.py"

# What the build does not read is no reason to stop: these stay where they
# are for all that follows.
touch "$CHECKOUT/Sources/DocLock/.DS_Store" "$CHECKOUT/Resources/.DS_Store" "$CHECKOUT/.DS_Store"
echo "A draft." > "$CHECKOUT/a-draft.md"
release "TRIAL_IDENTITIES="
check "the Finder's files, and one at the top that git does not follow, are let be" unsaid "Commit these first"

echo "Trying whose certificate it signs with…"
check "with no team named it stops" stopped
check "and says so" said "No team is named for releases to be signed by."
check "and that there is no certificate either" said "none was found"
check "before anything is built" gone build
release "TRIAL_IDENTITIES=$KEYCHAIN"
check "with no team named it stops, whatever is in the keychain" stopped
check "and lists the team's certificate to copy it from" said "    $OURS"
check "and any other a release could be signed with" said "    $THEIRS"
check "but none that it could not" unsaid "Apple Development"
check "and says where to name the team" said "where RELEASE_TEAM is set in build.sh"
check "before anything is built" gone build
release "TRIAL_IDENTITIES=$DEVELOPMENT"
check "a certificate for development is none to copy a team from" said "none was found"
for team in abcde12345 ABCDE1234 ABCDE123456 "ABCDE 2345" 'ABCDE1234!' "$TEAM "; do
    release "RELEASE_TEAM=$team" "TRIAL_IDENTITIES=$KEYCHAIN" "LC_ALL=en_US.UTF-8"
    check "a team called \"$team\" stops it" stopped
    check "which says what a team is: \"$team\"" said "which is not the ten capital letters and digits of a team"
    check "before anything is built: \"$team\"" gone build
done
release "RELEASE_TEAM=$TEAM" "TRIAL_IDENTITIES="
check "an empty keychain stops it" stopped
check "and it says whose certificate is missing" said "No \"Developer ID Application\" identity of team $TEAM in your keychain"
release "RELEASE_TEAM=$TEAM" "TRIAL_IDENTITIES=$DEVELOPMENT"$'\n'"$THEIRS"
check "a keychain with only other certificates stops it" stopped
check "and it says whose is missing" said "No \"Developer ID Application\" identity of team $TEAM in your keychain"
check "before anything is built" gone build
release "RELEASE_TEAM=$TEAM" "TRIAL_IDENTITIES=$KEYCHAIN" "CODESIGN_IDENTITY=$(hash_of 2)"
check "another team's certificate, chosen by hand, stops it" stopped
check "and is named" said "\"$THEIRS\", is not the \"Developer ID Application\" certificate of team $TEAM"
check "before anything is built" gone build
release "RELEASE_TEAM=$TEAM" "TRIAL_IDENTITIES=$KEYCHAIN" "CODESIGN_IDENTITY=$(hash_of 1)"
check "a certificate for development, chosen by hand, stops it" stopped
check "and is named" said "\"$DEVELOPMENT\", is not the \"Developer ID Application\" certificate of team $TEAM"
# A certificate of the team's own, but of a kind that signs no release.
OTHER_KIND="Apple Distribution: Trial Team ($TEAM)"
release "RELEASE_TEAM=$TEAM" "TRIAL_IDENTITIES=$OTHER_KIND"
check "a certificate of the team's that is of another kind stops it" stopped
check "for it is none to sign a release with" said "No \"Developer ID Application\" identity of team $TEAM in your keychain"
check "before anything is built" gone build
release "RELEASE_TEAM=$TEAM" "TRIAL_IDENTITIES=$OTHER_KIND" "CODESIGN_IDENTITY=$(hash_of 1)"
check "and so it does when chosen by hand" stopped
check "and is named" said "\"$OTHER_KIND\", is not the \"Developer ID Application\" certificate of team $TEAM"
check "before anything is built" gone build
release "RELEASE_TEAM=$TEAM" "TRIAL_IDENTITIES=$KEYCHAIN" "CODESIGN_IDENTITY=-"
check "no identity at all, chosen by hand, stops it" stopped
check "and it says why" said "A release cannot be signed ad hoc"
check "before anything is built" gone build

echo "Trying a release that goes through…"
mkdir -p "$CHECKOUT/build"
echo "Left by an earlier run." > "$CHECKOUT/$IMAGE"
echo "Left by an earlier run." > "$CHECKOUT/$UNNOTARIZED"
release "RELEASE_TEAM=$TEAM" "TRIAL_IDENTITIES=$KEYCHAIN"
check "it goes through" ended 0
check "it says what it is built from" said "Building release $VERSION from commit $COMMIT, to be signed by team $TEAM."
check "the icon is made afresh" said "Preparing icon…"
check "and the menu bar icons" said "Preparing menu bar icons…"
check "it names the certificate" said "Signing with certificate: $OURS"
check "which is the team's own, though third in the keychain" asked "[--options] [runtime] [--timestamp] [--sign] [$(hash_of 3)] [build/Doc Lock.app]"
check "the app is held to a release's signature" asked "[--verify] [--deep] [--strict] [--test-requirement] [$SIGNATURE and identifier \"$BUNDLE_ID\"] [build/Doc Lock.app]"
check "the image is signed under the release's name" asked "[--force] [--timestamp] [--identifier] [DocLock-$VERSION] [--sign] [$(hash_of 3)] [$UNNOTARIZED]"
check "and held to a release's signature" asked "[--verify] [--strict] [--test-requirement] [$SIGNATURE] [$UNNOTARIZED]"
check "the app before the image is made" sooner "[--deep]" "[--identifier]"
check "and the image before it is sent to Apple" sooner "[$SIGNATURE] [$UNNOTARIZED]" "notarytool submit"
check "it is sent under the name that says what it is" asked "xcrun notarytool submit $UNNOTARIZED --keychain-profile doclock-notary --wait"
check "and stapled" asked "xcrun stapler staple $UNNOTARIZED"
check "and Gatekeeper is asked about it" asked "spctl --assess --type open --context context:primary-signature $UNNOTARIZED"
check "once it is stapled" sooner "stapler staple" "spctl --assess"
check "then the release is there" there "$IMAGE"
check "and nothing under the other name" gone "$UNNOTARIZED"
check "it is this run's, and not what an earlier one left" test "$(wc -c < "$CHECKOUT/$IMAGE")" -gt 10000
check "its signature is called after the release" is "$(/usr/bin/codesign -dv "$CHECKOUT/$IMAGE" 2>&1 | grep '^Identifier=')" "Identifier=DocLock-$VERSION"
check "it says the release is ready" said "Ready to distribute: $IMAGE"
check "and gives its SHA-256" said "SHA-256: $(shasum -a 256 "$CHECKOUT/$IMAGE" | awk '{print $1}')"
check "the app is for both kinds of Mac" is "$(lipo -archs "$CHECKOUT/build/Doc Lock.app/Contents/MacOS/DocLock" | tr ' ' '\n' | sort | tr '\n' ' ')" "arm64 x86_64 "
check "the build left nothing among the sources that would stop the next" is "$(git -C "$CHECKOUT" ls-files --others -- Sources Resources Scripts | grep -v '\.DS_Store$' || true)" ""
check "and changed nothing that git follows" is "$(git -C "$CHECKOUT" status --porcelain --untracked-files=no)" ""

# What the real codesign makes of the words a release's signature is held
# to, on the image just made, which no Developer ID signed: it understands
# them, and finds that the image does not meet them. Were they passed on
# wrongly, it would say it could not read them, which is another answer.
check "the words are a requirement, as macOS reads one" reads "$SIGNATURE and identifier \"$BUNDLE_ID\""
REAL=0
/usr/bin/codesign --verify --strict --test-requirement "$SIGNATURE" "$CHECKOUT/$IMAGE" 2>/dev/null || REAL=$?
check "the real codesign reads them, and refuses an image no Developer ID signed" is "$REAL" 3
REAL=0
/usr/bin/codesign --verify --deep --strict --test-requirement "$SIGNATURE and identifier \"$BUNDLE_ID\"" "$CHECKOUT/build/Doc Lock.app" 2>/dev/null || REAL=$?
check "and such an app" is "$REAL" 3

echo "Trying a release that is refused further on…"
release "RELEASE_TEAM=$TEAM" "TRIAL_IDENTITIES=$KEYCHAIN" "CODESIGN_IDENTITY=Trial Team" "TRIAL_NOTARY=Invalid"
check "one that Apple will not notarize stops" ended 1
check "a certificate chosen by part of its name was taken" asked "[--sign] [Trial Team] [build/Doc Lock.app]"
check "it says what became of the image" said "Notarization failed; $UNNOTARIZED is signed but not notarized, and is not to be given away."
check "the release of the run before is gone" gone "$IMAGE"
check "and the image has the name that says what it is" there "$UNNOTARIZED"
check "Apple's reasons are asked for" asked "xcrun notarytool log 11111111-2222-3333-4444-555555555555 --keychain-profile doclock-notary"
check "it is not stapled" unasked "stapler"
check "and Gatekeeper is not asked" unasked "spctl"
check "the icons were made afresh again" said "Preparing icon…"

release "RELEASE_TEAM=$TEAM" "TRIAL_IDENTITIES=$KEYCHAIN" "TRIAL_NOTARY=unreachable"
check "with Apple out of reach it stops" ended 1
check "and says so" said "Notarization failed; $UNNOTARIZED is signed but not notarized"
check "there is no release" gone "$IMAGE"
check "there are no reasons to ask for" unasked "notarytool log"
check "and it is not stapled" unasked "stapler"

release "RELEASE_TEAM=$TEAM" "TRIAL_IDENTITIES=$KEYCHAIN" "TRIAL_GATEKEEPER=rejected" "NOTARY_PROFILE=another"
check "one that Gatekeeper will not take stops" stopped
check "there is no release" gone "$IMAGE"
check "the image has the name that says what it is" there "$UNNOTARIZED"
check "and it is not called ready" unsaid "Ready to distribute"
check "notarization credentials kept under another name are used" asked "--keychain-profile another --wait"

release "RELEASE_TEAM=$TEAM" "TRIAL_IDENTITIES=$KEYCHAIN" "CODESIGN_IDENTITY=$(hash_of 9)" "TRIAL_REFUSE=app"
check "an app whose signature is not a release's stops it" ended 1
check "an identity the keychain does not show was left to the signature to settle" said "(not found in your keychain)"
check "it says what the app is not" said "build/Doc Lock.app is not $BUNDLE_ID signed with the Developer ID of team $TEAM, and is not a release."
check "no image is made" gone "$UNNOTARIZED"
check "under either name" gone "$IMAGE"
check "and nothing is sent" unasked "notarytool"

release "RELEASE_TEAM=$TEAM" "TRIAL_IDENTITIES=$KEYCHAIN" "TRIAL_REFUSE=image"
check "an image whose signature is not a release's stops it" ended 1
check "it says what the image is not" said "$UNNOTARIZED is not signed with the Developer ID of team $TEAM, and is not a release."
check "there is no release" gone "$IMAGE"
check "and nothing is sent" unasked "notarytool"

echo "Trying that the other builds are as they were…"
echo "# changed" >> "$CHECKOUT/README.md"
echo "x = 1" > "$CHECKOUT/Scripts/stray.txt"
build "" "CODESIGN_IDENTITY=-" "TRIAL_IDENTITIES=$KEYCHAIN"
check "a plain build goes through with changes about" ended 0
check "nobody is told to commit" unsaid "Commit these first"
check "no team is asked for" unsaid "RELEASE_TEAM"
check "it is signed with no identity, as asked" said "Signing ad hoc…"
check "for the hardened runtime, and without a timestamp" asked "[--force] [--options] [runtime] [--sign] [-] [build/Doc Lock.app]"
check "it is built" said "Built build/Doc Lock.app"
check "for this kind of Mac alone" is "$(lipo -archs "$CHECKOUT/build/Doc Lock.app/Contents/MacOS/DocLock" | tr -d ' ')" "$(uname -m)"
check "no image is made" unsaid "Packaging"
check "and the one the last release left is let be" there "$UNNOTARIZED"
build "" "TRIAL_IDENTITIES=$KEYCHAIN"
check "with no identity named, a plain build takes the first in the keychain" asked "[--sign] [$(hash_of 1)] [build/Doc Lock.app]"
check "and names it" said "Signing with certificate: $DEVELOPMENT"
build "" "TRIAL_IDENTITIES="
check "and with an empty keychain it signs with none" said "Signing ad hoc (no signing identity found)…"
build sideways
check "a mode there is not is turned away" ended 2

echo
if [[ "$FAILED" -gt 0 ]]; then
    echo "$FAILED of $((PASSED + FAILED)) checks of the release build failed. What the last build said is in $SAID."
    exit 1
fi
echo "All $PASSED checks of the release build passed."
