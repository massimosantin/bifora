# Updates and releases

## Purpose

An installed Bifora keeps itself up to date: it learns of new versions from
a list published with the project, shows them with their notes, and
installs only what carries Bifora's own signature. This area also covers
the first installation of a downloaded copy, which macOS blocks once, and
what the project must do to publish a version, since every update the users
receive comes out of that process.

## Concepts

- **Feed**: the list of the versions installed copies can update to
  (`appcast.xml` of the repository), read over HTTPS from the `main` branch
  on GitHub.
- **Version**: the number users see (`0.7.0`) and a **build number** that
  only grows (`19`).
- **Bifora's signature**: an EdDSA signature of each release's zip, made
  with a private key only the author holds; the app carries the public
  half.
- **Bifora's certificate**: the self-signed certificate ("Bifora Code
  Signing", made by `Scripts/make-signing-identity.sh`) that signs the app's
  code instead of a Developer ID one; the app is not notarized by Apple.
- **Ad hoc signature**: the code signature of a copy built where that
  certificate is missing; it changes at every build.
- **Quarantine**: the mark macOS puts on what is downloaded, which makes it
  check an app before its first launch.

## Requirements

### Checking for updates

- **UPD-01** Bifora → Check for Updates… must look at once. With nothing
  newer it says "You're up to date"; a newer version must be shown with its
  notes (the GitHub release of that version), and Install Update must
  download it, check it (UPD-10), install it and relaunch Bifora on it.
- **UPD-02** At the second launch Bifora must ask whether to look for new
  versions by itself from then on; it must not look by itself before the
  user allows it (constitution, principle 11).
- **UPD-03** Settings → Updates must show the version of Bifora, whether it
  looks for new versions by itself, and whether it then downloads and
  installs them without asking (a choice available only when the first is
  on); Check Now looks at once, and the date of the last check is shown
  under it (or that there has been none). A note says where the list comes
  from and that a version without Bifora's signature is never installed.
- **UPD-04** With automatic installs on, a version found by a check in the
  background must be downloaded and checked without asking, and installed
  when Bifora quits; the next launch runs the new version.
- **UPD-05** A version that needs a newer macOS than the Mac's must not be
  offered.

### Signed updates

- **UPD-10** A version must be installed only when its zip carries a valid
  signature of Bifora's key. One with a wrong or missing signature must be
  refused with a message ("The update is improperly signed…") and nothing
  installed. Since the app has no Developer ID signature, this signature is
  what makes an update trusted.
- **UPD-11** Each entry of the feed must give the title, the date, the build
  number, the version, the oldest macOS it runs on, the address of its
  release notes, and the address of its zip with the zip's signature and
  length. The newest entry comes first.
- **UPD-12** Only a copy of the app whose information names the feed and the
  public key must update itself; that includes a copy built from source with
  the project's build script. A build run otherwise (from the terminal with
  `swift run`, or in a scripted check) must not: Check for Updates… is
  dimmed and Settings → Updates says that this copy does not update itself.
- **UPD-13** A copy built from source must update in the same way as a
  downloaded one, and is replaced by the version published.

### First installation

- **UPD-20** Each version must be published as `Bifora-<version>-macOS.zip`
  in the GitHub release `v<version>`, one app for Apple silicon and Intel,
  for macOS 14 or later; installing is unzipping it and moving `Bifora.app`
  to Applications.
- **UPD-21** Since the app is not notarized, macOS blocks its first launch.
  The README must say how to let it open: open it once, then System
  Settings → Privacy & Security → Open Anyway; or remove the quarantine with
  `xattr -dr com.apple.quarantine /Applications/Bifora.app`.
- **UPD-22** At the first launch macOS asks for access to Desktop,
  Documents, Downloads and the local network, with Bifora's explanations in
  the interface language; without that access the panels cannot list those
  folders. A copy signed with Bifora's certificate keeps that access
  across updates and rebuilds; one with an ad hoc signature is asked again
  after every rebuild.

### Releasing

- **UPD-30** A release must raise the version and the build number of the
  app, add the version with what it brings to CHANGELOG.md (constitution,
  principle 3) and commit them.
- **UPD-31** The release script must refuse a build number the feed already
  lists; otherwise build the app for Apple silicon and Intel, zip it as
  `Bifora-<version>-macOS.zip`, sign the zip with the private key kept in
  the author's login Keychain, and add the version's entry at the top of
  the feed.
- **UPD-32** The GitHub release `v<version>` must be created with the zip and
  the PDFs of the two manuals, and notes for that version.
- **UPD-33** The feed must be committed and pushed only after the release
  holds the zip: from then on installed copies see the new version.
- **UPD-34** The private key must never be in the repository; a copy of it
  must be kept somewhere safe, since without it no update can be published
  to the installed copies.
- **UPD-35** GitHub and the feed must keep the two latest releases only. An
  older one must leave the feed, and the feed be pushed, before its release
  is deleted, and only once the author has confirmed it, since it cannot be
  undone. Its tag, with the source, and its entry in CHANGELOG.md stay.

## Limits

- The app is signed with a self-signed certificate and not notarized: the first launch of a
  downloaded copy needs the user's leave (UPD-21).
- The feed is served by GitHub with a cache: a version just published may
  take a few minutes (up to five) to be seen by Check for Updates.
- Updates replace the whole app; there are no partial updates, no other
  channels (betas) and no way back to an older version from inside Bifora.
- Bifora updates only while it can reach GitHub.

## Acceptance

- Manual cases: 12l3 U-01 to U-07.
- I-05 (15) for the explanations of UPD-22.
- Not covered: UPD-02, UPD-05, UPD-13, UPD-20, UPD-21, the rest of UPD-22,
  UPD-30, UPD-32 to UPD-35 (checked at each release by following README.md,
  not by a case).

## In Bifora

Updates use Sparkle: `Updates` in `Updates.swift` starts its updater only
when `Resources/Info.plist` holds `SUFeedURL` (the feed) and `SUPublicEDKey`
(the public key), and `UpdatesSettingsViewController` in the same file is
Settings → Updates. The version and build number are
`CFBundleShortVersionString` and `CFBundleVersion`, the oldest macOS
`LSMinimumSystemVersion`, in `Resources/Info.plist`. The feed is
`appcast.xml`; `Scripts/release.sh` makes a release with
`Scripts/build-app.sh release --universal` and Sparkle's `sign_update`; the
steps are in the Releasing section of README.md.
