# How Doc Lock verifies an update

An update is installed only if it is signed with the Developer ID of the team
that signed the running copy and notarized by Apple. Neither GitHub nor the
network connection is trusted to vouch for it. Everything runs as the
logged-in user, with no admin prompt or privileged helper, and nothing is
fetched to install until someone chooses **Update Now**. Unless it is set to
**Never**, Doc Lock asks GitHub by itself, daily at first, whether there is a
newer release; that reads the release's description and nothing more.

## What is checked, in order

Any failure stops the update and leaves the running copy untouched.

1. **Where it comes from.** The addresses are fixed in `Info.plist` at build
   time and must be HTTPS. The download address is built from that fixed
   prefix plus the version number, so GitHub's answer cannot name a different
   one. Redirects are followed only for the file, only to `github.com` or
   `*.githubusercontent.com`, and three at most.
2. **What the release is.** The tag must be a plain version number, newer
   than the running one, and not a draft or pre-release. Answers over 1 MB
   and images over 64 MB are refused.
3. **What arrives.** The byte count and SHA-256 must match what GitHub's API
   listed. This catches a corrupted or swapped file, but the checksum comes
   from the same place as the file, so it says nothing about who made it.
4. **The disk image's signature.** Before it is mounted, the image must be
   signed with a Developer ID certificate that Apple issued to the same team
   that signed the running copy, and the signature must cover the whole file.
   Gatekeeper (`spctl`) must also accept it, which it does only for a
   notarized image. If Gatekeeper is switched off, notarization is checked
   directly instead.
5. **The app inside.** It must be a real folder (not a link), signed with
   that same Developer ID across every file and architecture, carry Doc
   Lock's bundle identifier, and be exactly the version that was offered.
   That last check stops an old, genuinely signed release from being passed
   off under a new version number. It must also be able to run on this Mac.
6. **The copy that is installed.** The app is copied to a private per-user
   folder and all of step 5 is repeated on the copy, so what was checked is
   what gets installed. It is then swapped in, in one step where the disk
   allows.

A copy with no team signature (ad hoc) refuses to update itself, because it
has nothing to compare an update against. Release notes are shown as plain
text with links stripped.

## What this does not protect against

- **A stolen signing key:** someone holding the Developer ID certificate who
  can get a build notarized and publish it on the repo could ship a malicious
  update. The scheme rests on protecting the certificate, the notarization
  credentials and the GitHub account. If Apple revokes the certificate,
  Gatekeeper's check in step 4 is what would refuse the build.
- **Withheld updates:** someone controlling the repo or the connection can
  hide a new release, and Doc Lock cannot tell.
- **What the source was:** the checks establish who signed a build, not what
  code went into it. `./build.sh dist` narrows that on the publisher's side:
  it builds only when everything it is built from is committed, signs only
  with the Developer ID of the team named in `build.sh`, and gives the disk
  image its name only once Apple has notarized it. That guards against a
  release made by mistake from uncommitted files or with the wrong
  certificate. It proves nothing to anyone else: the release does not record
  which commit it was built from.

## What hasn't been proven

As of version 2.0, which has not been released, the real path has never run:
no Developer ID-signed, notarized release has been through the updater. The
installer trial (the first half of `./build.sh trial`, 56 checks) uses
stand-in signatures and made-up disk images, its second half tries the build
of a release with stand-ins for the tools that sign and notarize, and the
parsing and address rules are covered by the unit and mutation tests. The
words an update's signature is held to have been tried with the real
`codesign` on eight apps signed with other teams' Developer IDs: each was
accepted under its own team and identifier and refused under another team or
another identifier, and a copy of Doc Lock signed for development was refused.
The missing test is publishing one real release and updating to it from an
older build.
