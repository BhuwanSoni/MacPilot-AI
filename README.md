# MacPilot AI

**Your Mac. Your Space. Your Intelligence.**

MacPilot AI is an open-source, native macOS desktop companion built with Swift, SwiftUI, and AppKit. It provides floating widgets, a notch-aware Dynamic Island, local system utilities, media metadata, communication-app companions, and an optional AI workspace backed by user-configured providers.

[![Download DMG: v0.1.0-beta](https://img.shields.io/badge/Download-DMG%20(Apple%20Silicon)-5E8BFF.svg)](https://github.com/BhuwanSoni/MacPilot-AI/releases/download/v0.1.0-beta/MacPilot-AI-v0.1.0-beta-arm64.dmg)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Target: macOS 14+](https://img.shields.io/badge/Target-macOS%2014%2B-black.svg)](MACOS_COMPATIBILITY.md)
[![Dependencies: SwiftPM external deps 0](https://img.shields.io/badge/SwiftPM%20dependencies-0-brightgreen.svg)](Package.swift)

> **Release status:** Public Beta (`v0.1.0-beta`) with a downloadable **Apple Silicon (`arm64`) `.dmg` installer** (ad-hoc signed, **not notarized by Apple**). See [Download & Install](#download--install-no-coding-required) below, plus [CHANGELOG.md](CHANGELOG.md), [MACPILOT_AUDIT.md](MACPILOT_AUDIT.md), and [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md).

## Download & Install (No Coding Required)

1. **Download the installer** (macOS 14+, Apple Silicon `arm64`, ~5.4 MB):
   - **[Download `MacPilot-AI-v0.1.0-beta-arm64.dmg`](https://github.com/BhuwanSoni/MacPilot-AI/releases/download/v0.1.0-beta/MacPilot-AI-v0.1.0-beta-arm64.dmg)**
   - Optional checksum: [`MacPilot-AI-v0.1.0-beta-arm64.dmg.sha256`](https://github.com/BhuwanSoni/MacPilot-AI/releases/download/v0.1.0-beta/MacPilot-AI-v0.1.0-beta-arm64.dmg.sha256)
2. **Open the `.dmg`** and drag **`MacPilot.app`** onto the **`Applications`** folder shortcut.
3. **Launch `MacPilot`** from Applications (first launch only):
   - Because this beta is **ad-hoc signed and not yet notarized by Apple**, macOS Gatekeeper may block the first open.
   - **Option A (System Settings):** Open **System Settings → Privacy & Security**, scroll to the bottom, and click **Open Anyway**.
   - **Option B (Terminal):** Run once, then open normally:
     ```bash
     xattr -cr /Applications/MacPilot.app
     open /Applications/MacPilot.app
     ```
4. *(Optional)* Verify your download matches the release checksum:
   ```bash
   cd ~/Downloads && shasum -a 256 -c MacPilot-AI-v0.1.0-beta-arm64.dmg.sha256
   ```

> On **Intel Macs** or if you prefer building yourself, follow [Build and Run](#build-and-run) below. Developer ID signing and Apple notarization are planned for the next distribution milestone.

## Feature Status

This project uses five labels consistently across its documentation:

- **Verified:** implemented and exercised by the local build, automated tests, or static validation in the current audit.
- **Partially implemented:** real code exists, but at least one live macOS/third-party integration remains unverified or depends on permissions.
- **Experimental:** available for testing, but depends on private APIs, browser-specific adaptation, or incomplete live QA.
- **Planned:** not implemented yet.
- **Unsupported:** intentionally not provided because of platform limitations or security boundaries.

| Area | Status | Current evidence and limits |
| --- | --- | --- |
| Dynamic Island geometry, four panel levels, settings, and sleep/wake screen refresh hooks | **Partially implemented** | Anchor/layout calculations and settings compatibility are automated-tested. Live notch, full-screen, multi-display, and sleep/wake behavior still needs manual GUI QA. |
| Desktop widgets and Widget Gallery | **Verified** | 37 registered widget kinds map to views; core calculators, parsers, storage, layout, and clamping behavior are automated-tested. Visual polish and every widget's live interaction need manual QA. |
| Aurora themes and layout presets | **Verified** | Ten themes, custom theme persistence, seven categories, size presets, and seven layout presets are covered by tests. |
| Clipboard History widget | **Verified** | Memory-only, starts only while the widget exists, and skips known concealed/transient/password-manager pasteboard types. Not every password manager is detectable. |
| Media detection and controls | **Partially implemented** | Parsers, deduplication, and platform classification are tested. Live controls for Chrome, Safari, Firefox, Spotify, Music, QuickTime, VLC, and streaming sites have not all been GUI-verified. |
| Communication and call companion UI | **Partially implemented** | Snapshot classification and duration formatting are tested. Direct Answer/Decline/Mute/End actions depend on macOS Accessibility and third-party UI labels; apps not installed on the development Mac were not live-tested. MacPilot does not provide universal call answering. |
| Browser media extension | **Experimental** | Manifest and JavaScript syntax are statically validated. Live pairing and control behavior across supported sites and browsers are not yet verified. |
| MacPilot AI chat | **Partially implemented** | OpenAI-compatible and Ollama request/validation code exists; no live provider call is exercised by automated tests because tests use no credentials. |
| Localhost agent server and approval flow | **Verified** | Loopback binding, bearer authentication, origin/host checks, approval-gated tool catalog, and write behavior are automated-tested. Desktop click/type/screen tools require manual permission and GUI QA. |
| Weather, markets, calendar, location, and system widgets | **Partially implemented** | Parsers, solar/timezone calculations, and local persistence have tests. Live EventKit, CoreLocation, public-feed, and visual widget behavior remain manual checks. |
| Brightness slider in Command Centre | **Experimental** | Uses Apple's private `DisplayServices.framework` through `dlopen` with a graceful fallback when unavailable. This is a distribution risk and is not suitable to treat as a supported public API. |
| Ad-hoc beta DMG (Apple Silicon) | **Partially implemented** | `MacPilot-AI-v0.1.0-beta-arm64.dmg` + SHA-256 published on `v0.1.0-beta` pre-release; ad-hoc signed (not notarized — requires one-time Gatekeeper approval). |
| Signed, notarized DMG, automatic updates, Homebrew Cask | **Planned** | Preparation is documented in [SIGNING_NOTARIZATION.md](SIGNING_NOTARIZATION.md); none of these distribution steps is complete. |

## Screenshots

No real screenshots are currently committed. No mockups or synthetic screenshots are presented as product captures. The capture plan is in [docs/screenshots/README.md](docs/screenshots/README.md); genuine captures should be added before a broad public announcement.

## Requirements

- macOS 14.0 or later as declared by `Package.swift` and `Resources/Info.plist`
- Apple Silicon or Intel Mac; this audit was run on an Apple Silicon Mac only
- Swift 6.0 or newer through Xcode or Command Line Tools
- Node.js only for optional browser-extension syntax validation

See [MACOS_COMPATIBILITY.md](MACOS_COMPATIBILITY.md) for exact verification limits.

## Build and Run

After the repository is published, use the clone URL shown on GitHub. From a local checkout:

```bash
mkdir -p .build-cache/clang .build-cache/swift
CLANG_MODULE_CACHE_PATH="$PWD/.build-cache/clang" \
SWIFT_MODULE_CACHE_PATH="$PWD/.build-cache/swift" \
swift build --disable-sandbox \
  -Xswiftc -module-cache-path \
  -Xswiftc "$PWD/.build-cache/swift"

./Scripts/build-app.sh
open ./MacPilot.app
```

Run the automated checks:

```bash
mkdir -p .build-cache/clang .build-cache/swift
CLANG_MODULE_CACHE_PATH="$PWD/.build-cache/clang" \
SWIFT_MODULE_CACHE_PATH="$PWD/.build-cache/swift" \
swift run --disable-sandbox \
  -Xswiftc -module-cache-path \
  -Xswiftc "$PWD/.build-cache/swift" \
  MacPilotSelfTests
```

Full setup, extension pairing, and troubleshooting are in [INSTALLATION.md](INSTALLATION.md).

## macOS Permissions

Permissions are requested only when a feature needs them. Denying an optional permission should leave unrelated local features usable.

| Permission | Use |
| --- | --- |
| Calendar | Displays Apple Calendar events in the Calendar and Agenda widgets. |
| Location | Optional weather lookup and sunrise/sunset calculations. |
| Microphone and Speech Recognition | Voice input in the AI workspace. |
| Automation / Apple Events | Media metadata and playback controls in supported apps and browsers. |
| Apple Music | Reads Music playback state when Media Detection is enabled. |
| Bluetooth | Displays connected Bluetooth devices and battery information where available. |
| Accessibility | Optional direct communication controls and approval-gated UI automation tools. |
| Screen Recording | Only for the approval-gated `capture_screen` agent tool. |

Desktop, Documents, and Downloads usage descriptions are also included for local storage widgets and user-requested file actions.

## Privacy and Security

- No telemetry, analytics SDK, ad SDK, or crash-upload service is present in the source.
- No API key or local agent token is embedded in the repository or app bundle.
- Each Mac generates a random local agent token and stores credentials in an owner-only `0600` file inside a `0700` Application Support directory.
- Credentials are **not encrypted at rest**; file permissions are the current protection boundary.
- The local agent server binds only to `127.0.0.1` and requires bearer authentication except for unauthenticated `/health`.
- Sensitive file, directory, web-page, shell, write, screen-capture, and UI-automation agent actions require explicit approval in the app.
- AI messages, approved tool output, file contents, web pages, or screenshots are sent only to the provider you configure when you invoke those features.

Read [SECURITY.md](SECURITY.md) and [PRIVACY.md](PRIVACY.md) before configuring cloud AI providers or exposing the local agent token to the browser extension.

## Architecture

```text
MacPilotDesktop (executable entry point)
└── MacPilotCore
    ├── App/            NSApplication lifecycle and AppModel composition
    ├── Core/           Settings, paths, SQLite, secure file I/O, logs, notifications
    ├── Island/         Dynamic Island panels, notch geometry, media/video activity
    ├── WidgetEngine/   Floating NSPanel runtime, snapping, persistence, schedules
    ├── Widgets/        37 widget views and pure calculation/parsing models
    ├── Views/          Dashboard, AI workspace, hubs, gallery, settings, themes
    ├── Productivity/   Calendar, timers, system metrics, desktop widget state
    ├── Weather/        Open-Meteo client, CoreLocation, solar calculations
    ├── Stocks/         Stooq, Yahoo chart, Frankfurter FX, Yahoo RSS parsing
    ├── Media/          AppleScript, Accessibility, CoreAudio, Chrome/Safari probes
    ├── Communication/  WhatsApp, FaceTime, Teams, Zoom, Discord, Telegram providers
    ├── AI/             OpenAI-compatible and Ollama streaming, speech, intents
    ├── Agent/          Authenticated localhost HTTP/WebSocket server and 16 tools
    └── Wallpaper/      Local image library and slideshow schedule
BrowserExtension/       Optional Manifest V3 media bridge
Tests/                  MacPilotSelfTests executable test runner
```

See [ARCHITECTURE.md](ARCHITECTURE.md) for storage, networking, agent, and browser-extension data flows.

## Known Limitations

- **No signed/notarized binary yet:** `./Scripts/build-app.sh` produces an ad-hoc-signed local app. Build locally until Developer ID signing and notarization are completed.
- **No universal call API:** Communication controls depend on Accessibility and app UI labels. When unavailable, MacPilot can only activate the app; it cannot guarantee that WhatsApp or another app will answer, decline, or mute a call.
- **No universal media API:** Media support is per-app and per-site, depends on Apple Events JavaScript or the browser extension, and can change when third-party apps change their UI or web players.
- **Live integration QA is incomplete:** Teams, Zoom, Discord, Telegram, Spotify, and VLC were not installed on the audit machine; browser extension pairing and streaming-site controls were not live-verified.
- **Private brightness API:** `DisplayServices.framework` is not a public SDK API; automatic fallback is implemented, but it should not be treated as guaranteed.
- **DNS rebinding window:** Outbound page-fetch validation resolves DNS before `URLSession` connects, but the resolved IP is not pinned to the connection. A malicious authoritative DNS server could still change the answer between validation and connection.
- **Weather alerts:** Not provided by the selected Open-Meteo endpoint.
- **Screenshots:** Real screenshots are not included yet.

## Roadmap

### Completed in v0.1.0-beta Preparation
- Owner-only atomic storage, private directory permissions, bounded subprocess capture, and sensitive clipboard helpers.
- Approval gating for directory listing, file reads, web-page fetches, explicit app-path opens, and other high-risk tools.
- Fail-closed outbound URL validation, loopback-only HTTP for local AI endpoints, and AppleScript bundle-ID validation/escaping.
- On-demand memory-only clipboard history.
- Corrected local-agent session lifecycle, SQLite in-memory handling, and browser-extension permissions.

### Next
- Manual GUI QA for Dynamic Island, display changes, sleep/wake, media, communication, and browser-extension flows.
- Real screenshots and a short demo recording.
- Live AI-provider tests using dedicated test accounts and no committed credentials.
- Swift concurrency warning cleanup and broader integration tests.
- Developer ID signing, Hardened Runtime, notarization, stapled DMG, clean-Mac Gatekeeper verification, automatic updates, and Homebrew Cask distribution.

## Contributing

Community contributions are welcome: widgets, themes, parsers, macOS reliability improvements, documentation, tests, and carefully verified provider integrations.

- Read [CONTRIBUTING.md](CONTRIBUTING.md).
- Use the GitHub issue and pull-request templates in `.github/`.
- Never include API keys, bearer tokens, `.zshrc`, `.env`, local databases, logs, or personal paths.
- Report vulnerabilities privately according to [SECURITY.md](SECURITY.md).

## License and Third-Party Notices

- Project source, scripts, browser extension, and the generated `Resources/AppIcon.png` are licensed under the [MIT License](LICENSE), copyright 2026 Bhuwan Soni.
- There are no external SwiftPM package dependencies.
- Public data services, AI providers, macOS frameworks, SF Symbols, and SF Pro fonts remain subject to their own terms. They are not relicensed under MIT.
- MacPilot includes no third-party app icons, media artwork, or DRM-bypass code in the repository.
