# Signing, Notarization, and Distribution Plan

**Status: Planned — not complete.**

Current `./Scripts/build-app.sh` output is ad-hoc signed and intended for local development only. Do not publish an unsigned or ad-hoc DMG as a consumer-ready release.

## Prerequisites

- Active Apple Developer Program membership
- A valid **Developer ID Application** certificate in the login Keychain
- Xcode command-line tools (`codesign`, `xcrun`, `notarytool`, `stapler`, `hdiutil`, `spctl`)
- An app-specific password or App Store Connect API key stored in a local `notarytool` Keychain profile
- A clean Mac VM or spare Mac for Gatekeeper testing

Verify the signing identity:

```bash
security find-identity -v -p codesigning
```

Store notarization credentials interactively using `xcrun notarytool store-credentials`; never place Apple ID passwords, app-specific passwords, API private keys, or Keychain profiles in this repository.

## Entitlements Template

`Resources/MacPilot.entitlements` is a starting template for Hardened Runtime resources used by the app:

- Apple Events automation
- Audio input for speech recognition
- Calendars
- Location
- Bluetooth

Before release, verify each entitlement against the current macOS toolchain and notarization results. Remove any entitlement the final app no longer needs. Do not add `com.apple.security.cs.disable-library-validation`, `com.apple.security.cs.allow-unsigned-executable-memory`, or `com.apple.security.cs.allow-jit` unless a concrete, reviewed requirement exists; none is currently needed.

`DisplayServices.framework` loaded through `dlopen` is a private framework and must be treated as a release risk. Test whether Hardened Runtime, notarization, or a future macOS blocks it. The app has a fallback when brightness symbols are unavailable, but public distribution should preferably migrate to a public display API or disable that control.

## Build and Sign a Release Candidate

Build the app with the normal packaging script, then sign the complete bundle:

```bash
./Scripts/build-app.sh

export DEVELOPER_ID_APPLICATION="Developer ID Application: Your Name (TEAMID)"

codesign --force --options runtime --timestamp \
  --sign "$DEVELOPER_ID_APPLICATION" \
  --entitlements Resources/MacPilot.entitlements \
  MacPilot.app

codesign --verify --deep --strict --verbose=2 MacPilot.app
codesign -dvvv MacPilot.app
codesign -d --entitlements :- MacPilot.app
```

Do not replace the trusted Developer ID signature with an ad-hoc signature after this step.

## Notarize the App

Create a temporary ZIP for notarization:

```bash
export NOTARY_PROFILE="macpilot-notary"

ditto -c -k --keepParent MacPilot.app MacPilot-notarization.zip
xcrun notarytool submit MacPilot-notarization.zip \
  --keychain-profile "$NOTARY_PROFILE" \
  --wait
xcrun stapler staple MacPilot.app
xcrun stapler validate MacPilot.app
spctl -a -vv --type execute MacPilot.app
```

If notarization rejects the app, inspect the submission log:

```bash
xcrun notarytool log <submission-id> --keychain-profile "$NOTARY_PROFILE"
```

Fix the reported issue and repeat; do not request a waiver for an avoidable entitlement.

## Package and Notarize the DMG

After the app is signed, notarized, and stapled:

```bash
VERSION="0.1.0-beta"
DMG="MacPilot-${VERSION}.dmg"

rm -f "$DMG"
hdiutil create \
  -volname "MacPilot ${VERSION}" \
  -srcfolder MacPilot.app \
  -ov -format UDZO \
  "$DMG"

codesign --force --timestamp --sign "$DEVELOPER_ID_APPLICATION" "$DMG"

xcrun notarytool submit "$DMG" \
  --keychain-profile "$NOTARY_PROFILE" \
  --wait
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"
spctl -a -vv --type open "$DMG"
```

Calculate checksums for the release notes:

```bash
shasum -a 256 "$DMG"
```

## Gatekeeper and Clean-Mac Verification

Test the downloaded DMG on a clean macOS VM or Mac without the development certificate:

1. Download the exact asset that will be published.
2. Verify the SHA-256 checksum shown in the release notes.
3. Open the DMG and confirm Gatekeeper identifies the Developer ID publisher.
4. Copy the app to `/Applications`, launch it, and confirm it is not quarantined or blocked.
5. Exercise startup, quit, permissions, local agent startup, and update-critical resources.
6. Confirm the app does not request a private Keychain unlock caused by ad-hoc rebuilds.

Record macOS version, hardware architecture, checksum, notarization ID, and result before publishing.

## Automatic Updates

Automatic updates are **not implemented**. A future implementation should:

- use a maintained, reviewed update framework such as Sparkle;
- sign the appcast and update archive with a separate EdDSA update key;
- store the private update key outside the repository and CI logs;
- publish updates over HTTPS with pinned feed URLs and signature verification;
- support rollback and staged rollout;
- test updates from the previous signed version on a clean Mac.

Do not add an unsigned update feed or an updater that disables code-signature checks.

## Homebrew Cask

Homebrew Cask is **not complete**. After a notarized DMG is publicly hosted and its checksum is verified, submit a cask pointing to the versioned DMG URL with:

- `sha256` of the notarized DMG,
- app name `MacPilot`,
- app bundle `MacPilot.app`,
- `zap` paths only after confirming exact user data locations,
- livecheck settings compatible with GitHub Releases.

Opening a cask pull request is a distribution step separate from this source-only beta.

## Release Evidence Checklist

- [ ] Developer ID signature verified with `codesign`
- [ ] Hardened Runtime enabled with reviewed entitlements
- [ ] App notarization accepted and stapled
- [ ] DMG signed, notarized, stapled, and checksum recorded
- [ ] Gatekeeper verified on a clean Mac/VM
- [ ] Private `DisplayServices` risk resolved or explicitly accepted and documented
- [ ] Automatic update system implemented and tested, or release notes clearly state manual updates
- [ ] Homebrew Cask submitted only after DMG verification
