# macOS Compatibility and Verification Matrix

Last updated: 2026-12-27.

## Verification Environment

- Local audit machine: macOS 27.3, Apple Silicon (`arm64`), Swift 6.4.4.
- Declared deployment target: macOS 14.0 in `Package.swift` and `Resources/Info.plist`.
- CI configuration: `macos-15` runner in `.github/workflows/ci.yml`. Results from GitHub Actions must be recorded after the repository is published; CI has not run remotely yet.
- Intel macOS and macOS 14/15/16 GUI behavior were not physically tested during this audit.

## Platform Matrix

| Environment or behavior | Status | Evidence and limits |
| --- | --- | --- |
| Apple Silicon macOS build | **Verified locally** | Swift build, packaging script, and 41 self-tests run on the audit machine. |
| macOS 14.0 deployment target | **Declared; not live-tested** | Package and plist declare 14.0; current machine runs macOS 27.3. |
| macOS 15 CI build | **Configured; not yet observed remotely** | Workflow targets `macos-15`; first GitHub Actions run is still required. |
| Intel Mac | **Unverified** | No Intel hardware was available; no claim of tested compatibility is made. |
| Built-in notch displays | **Partially implemented** | Notch geometry uses public `NSScreen.auxiliaryTopLeftArea` / `auxiliaryTopRightArea` APIs with fallback; geometry is unit-tested, live appearance needs manual QA. |
| External/non-notched displays | **Partially implemented** | Falls back to top-centered floating pill; live placement across monitors is unverified. |
| Multiple displays and Spaces | **Experimental** | Window collection behavior and screen-change observers exist. WindowServer, Spaces, Stage Manager, and full-screen ordering need live testing. |
| Sleep/wake | **Partially implemented** | Both widget and Island controllers observe wake/screen changes; live sleep/wake recovery was not verified. |
| Stage Manager and desktop-icon layer | **Experimental** | Desktop mode uses a CoreGraphics desktop window level; live behavior is not guaranteed across macOS versions. |
| Dynamic Island brightness control | **Experimental** | Loads private `DisplayServices.framework` symbols with `dlopen` and falls back when unavailable. Treat as non-public API and a distribution risk. |

## Communication App Matrix

There is no supported universal macOS call-control API. MacPilot providers use permitted Accessibility inspection and CoreAudio microphone activity where app UI elements are recognizable.

| App | Code presence | Live verification | Current limitation |
| --- | --- | --- | --- |
| WhatsApp Desktop | Snapshot classification and Accessibility controls | **Not verified end-to-end** | Snapshot parsing is tested; live incoming/active call Answer/Decline/Mute/End was not verified. Falls back to activating the app. |
| FaceTime | Accessibility/provider code | **Not live-verified** | Direct controls depend on Accessibility and app UI labels; fallback is app activation. |
| Microsoft Teams | Active-call provider code | **Unverified** | App was not installed on the audit machine. No public guarantee for call controls. |
| Zoom | Active-call provider code | **Unverified** | App was not installed on the audit machine. No public guarantee for call controls. |
| Discord | Active-call provider code | **Unverified** | App was not installed on the audit machine. No public guarantee for call controls. |
| Telegram | Call provider code | **Unverified** | App was not installed on the audit machine. No public guarantee for call controls. |

**MacPilot does not claim that WhatsApp or any other third-party app will be answered, declined, muted, or ended automatically.** Users should expect focus-app fallback whenever Accessibility labels do not match.

## Media and Streaming Matrix

| Source | Implementation status | Verification | Notes |
| --- | --- | --- | --- |
| YouTube / YouTube Music | **Partially implemented** | Parsing/classification tested; live control unverified | Uses browser AppleScript probes where enabled and/or the companion extension. |
| Chrome / Safari | **Partially implemented** | Logic tested; live Apple Events unverified | Requires Automation permission and JavaScript from Apple Events when reading tab state. |
| Firefox | **Experimental** | Static code only; not live-verified | Does not expose Chrome-style AppleScript JavaScript execution; browser extension is required. |
| Netflix / Prime Video / Disney+ | **Experimental** | DOM/Media Session parser tests only; live unverified | Operates on page media metadata/controls only; does not capture or bypass DRM. |
| JioHotstar / Kick / Twitch / Vimeo | **Experimental** | Manifest/JS syntax and localhost bridge tests only | Depends on the unpacked browser extension and matching page media elements. |
| Apple Music | **Partially implemented** | AppleScript parser exists; live GUI unverified | Requires Apple Events / Apple Music permission as applicable. |
| Spotify | **Partially implemented** | AppleScript integration code only; app not installed for live QA | Playback controls can change with Spotify updates. |
| QuickTime Player | **Partially implemented** | AppleScript parser code; live GUI unverified | Basic playback metadata/control support. |
| VLC | **Experimental** | AppleScript integration code only; app not installed for live QA | No compatibility guarantee across VLC versions. |

## Permission and Fallback Behavior

- Calendar, Location, Microphone, Speech, Automation, Apple Music, Bluetooth, Accessibility, and Screen Recording are requested only for their corresponding features.
- Denying Calendar, Location, Speech, or Screen Recording should leave unrelated local features usable.
- Without Accessibility, direct call controls and UI automation cannot run; communication UI falls back to activating the target app.
- Without Automation/Apple Events JavaScript, Chrome/Safari media metadata is limited and may rely on Audio-only or extension paths.
- The browser extension runs only on explicit Manifest V3 host patterns and sends media state only to `127.0.0.1`.

## What “Verified” Means in This Matrix

“Verified locally” means the behavior was built or exercised on the audit machine. It does not mean every permission prompt, third-party application version, display arrangement, or macOS release has been exercised. Live GUI QA remains a release checklist item before a broad consumer release.
