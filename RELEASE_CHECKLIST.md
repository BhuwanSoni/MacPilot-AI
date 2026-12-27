# MacPilot AI — Release Readiness Checklist

Updated: 2026-12-27  
Target: `v0.1.0-beta`, source-only public beta

## Current Publication State

- Local repository exists on branch `main` with **no commits** and **no remote**.
- `gh 2.108.0` is installed but not authenticated (`gh auth status` reports no login).
- Public repository and release URLs do not exist yet.
- The packaged `MacPilot.app` is **ad-hoc signed** (`TeamIdentifier=not set`) and must not be uploaded as a consumer-ready binary or DMG.

## Blocking Owner Gates

- [x] **Revoke and rotate the exposed `AGENTROUTER_API_KEY`** (owner confirmed done).
- [x] **Remove only `.zshrc` line 6**, preserving Java `PATH` and `JAVA_HOME` lines 1–5 (5 lines remain; `.zshrc` stays gitignored).
- [ ] Run `gh auth login` interactively in the terminal and confirm `gh auth status` succeeds.
- [ ] Confirm the authenticated GitHub account and verify repository name `MacPilot-AI` is available; do not overwrite an existing repository.
- [ ] Explicitly approve creating the public repository, initial commit, push to `main`, and source-only `v0.1.0-beta` release.

## Security and Repository Hygiene

- [x] No credentials, keys, tokens, databases, logs, certificates, app bundles, or personal absolute paths found in repository source/content.
- [x] No Git commits exist, so there is no secret to remove from repository history.
- [x] `.zshrc`, `.credentials.json`, `.agent-token`, `.env*`, private keys, databases, logs, build artifacts, and `.app` bundles are ignored.
- [x] Owner-only atomic storage (`0600` files, `0700` private directories) implemented for settings, credentials, SQLite, widget state, and logs.
- [x] Clipboard history is memory-only and monitored only when its widget exists.
- [x] Local agent binds to `127.0.0.1`, requires constant-time bearer authentication, validates Host/Origin, and gates sensitive tools.
- [x] Outbound URL validation fails closed on DNS error and blocks local/private/reserved IPv4 and IPv6 ranges; redirects are checked.
- [x] Remote AI providers require HTTPS; HTTP is limited to loopback.
- [x] Internal browser-extension `tabs` permission removed; only `storage` and loopback host permission remain.
- [ ] Final value-safe scan after `.zshrc` approval and final `git add -A`; confirm output lists only paths/line numbers and no secret values.
- [ ] Run `git diff --cached --check` and inspect the complete staged file list.

## Documentation and Licensing

- [x] Official MIT `LICENSE` present with `Copyright 2026 Bhuwan Soni` and unmodified legal text.
- [x] `README.md`, `FEATURES.md`, `ARCHITECTURE.md`, `INSTALLATION.md`, `MACOS_COMPATIBILITY.md`, `SECURITY.md`, `PRIVACY.md`, `CONTRIBUTING.md`, `CHANGELOG.md`, `SIGNING_NOTARIZATION.md`, and `MACPILOT_AUDIT.md` added or corrected.
- [x] Feature claims use explicit **Verified / Partially implemented / Experimental / Planned / Unsupported** status labels.
- [x] `config.example.json`, issue templates, pull-request template, and `.gitignore` present.
- [x] `docs/screenshots/README.md` records a capture plan without authoring fake screenshots.
- [ ] Real screenshots captured from a running build, sanitized of personal data, and added to README before broad promotion. (Not required to fabricate; currently absent.)
- [ ] GitHub license recognition confirmed after publication.

## Automated Verification

- [x] Static validation: `config.example.json` and `BrowserExtension/manifest.json` are valid JSON; manifest permissions are limited as intended.
- [x] `Resources/Info.plist` and `Resources/MacPilot.entitlements` pass `plutil -lint`.
- [x] `node --check` passes for `BrowserExtension/background.js`, `content.js`, and `popup.js`.
- [x] `./Scripts/build-app.sh` passes outside sandbox and produces an ad-hoc-signed arm64 `MacPilot.app`.
- [x] Full self-tests outside sandbox: **41 passed, 0 skipped, 0 failed**.
- [x] Self-tests inside workspace sandbox: **40 passed, 1 skipped, 0 failed**; only the TCP listener check skips.
- [ ] CI workflow runs successfully on GitHub Actions (`ubuntu-latest` + `macos-15`) after publication; record the run URL and result.

## Manual macOS QA Still Required Before Consumer Release

- [ ] Launch, menu commands, app shutdown, and reopen behavior on a clean user account.
- [ ] Dynamic Island on notched MacBook, external/non-notched display, multiple displays, Spaces/full-screen, and Stage Manager.
- [ ] Sleep/wake recovery and screen reconfiguration.
- [ ] Widget drag/resize/snap/magnetic alignment and persistence across quit/relaunch.
- [ ] Calendar, Location, Microphone, Speech, Apple Music, Bluetooth, Automation, Accessibility, and Screen Recording prompts/denials.
- [ ] Two-way WhatsApp/FaceTime test calls with Accessibility granted; verify honest fallback when denied.
- [ ] Teams, Zoom, Discord, and Telegram installation-specific call tests.
- [ ] Spotify, Apple Music, QuickTime, VLC, Chrome, Safari, and Firefox media controls.
- [ ] Browser-extension pairing, metadata, focus, play/pause, seek, mute, speed, and fullscreen on each supported site/browser.
- [ ] Live OpenAI-compatible and Ollama chat requests using dedicated test credentials.
- [ ] Unsafe URL, redirect, denied-tool, approved-tool, timeout, and cancellation behavior in the running app.

## Publication Procedure (Only After Approval)

1. Confirm the key was rotated and remove only `.zshrc` line 6 with owner approval; show that lines 1–5 remain intact without printing any credential.
2. Confirm `gh auth status`.
3. Confirm no remote exists (`git remote -v`) and no local commit bypassed review.
4. Stage all intended files with `git add -A`.
5. Run `git diff --cached --name-status`, `git diff --cached --check`, forbidden-file scan, and value-safe secret scan over staged content.
6. Confirm repository `MacPilot-AI` is available and will not overwrite an existing repository.
7. Create the clean initial commit on `main` with no personal build artifacts or secrets.
8. Create the **public** repository using description:

   `An intelligent, customizable desktop companion for macOS featuring floating widgets, a notch-aware Dynamic Island, media controls, system intelligence, and AI-powered productivity.`

9. Add suggested topics: `macos`, `swift`, `swiftui`, `appkit`, `macos-app`, `desktop-widgets`, `dynamic-island`, `productivity`, `artificial-intelligence`, `open-source`.
10. Push `main` without force-pushing or overwriting an existing remote.
11. Verify GitHub recognizes the repository license as MIT.
12. Publish a **source-only** GitHub release `v0.1.0-beta` with accurate notes and known limitations. Do not attach an unsigned/ad-hoc DMG or `.app` archive.
13. Record the repository URL, release URL, and first CI run result.

## Signed Distribution Milestone — Not Complete

- [ ] Developer ID Application certificate obtained and protected.
- [ ] Hardened Runtime signing with reviewed `Resources/MacPilot.entitlements`.
- [ ] Private `DisplayServices.framework` risk resolved or explicitly accepted.
- [ ] App notarization accepted and stapled.
- [ ] Versioned DMG created, signed, notarized, stapled, and hashed.
- [ ] Gatekeeper verification on a clean Mac/VM.
- [ ] Automatic update framework and signed update feed implemented and tested.
- [ ] Homebrew Cask submitted after DMG verification.

See [SIGNING_NOTARIZATION.md](SIGNING_NOTARIZATION.md) for commands and evidence requirements.
