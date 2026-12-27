# Changelog

All notable changes to MacPilot AI are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [0.1.0-beta] — 2026-12-27

Initial source-only public beta preparation. This release target is not a notarized binary and does not include a DMG.

### Added

- Native SwiftUI/AppKit macOS companion with 37 widgets across seven categories, ten Aurora themes, layout presets, snap/magnetic alignment, and Smart Desktop periods.
- Four-level Dynamic Island with notch-aware geometry, notched/non-notched fallback, media/video/call cards, Command Centre, and Immersive view.
- MacPilot AI workspace for user-configured OpenAI-compatible or local Ollama providers, plus voice input and local widget-command routing.
- Authenticated loopback agent server, WebSocket/SSE streaming, 16 tools, visible approval flow, and argument-aware risk descriptions.
- Capability-declared communication providers for WhatsApp, FaceTime, Teams, Zoom, Discord, and Telegram; live third-party behavior remains partially implemented/unverified.
- Per-app/browser media detection and an optional Manifest V3 browser media bridge.
- Public repository documentation: `README.md`, `FEATURES.md`, `ARCHITECTURE.md`, `INSTALLATION.md`, `MACOS_COMPATIBILITY.md`, `PRIVACY.md`, `SECURITY.md`, `CONTRIBUTING.md`, `SIGNING_NOTARIZATION.md`, `RELEASE_CHECKLIST.md`, and `MACPILOT_AUDIT.md`.
- Official MIT `LICENSE` (`Copyright 2026 Bhuwan Soni`), `config.example.json`, GitHub issue/PR templates, and CI workflow.

### Security

- Added `SecureFileIO` for `0600` atomic file writes and `0700` private-directory enforcement.
- Updated settings, credentials, widget state, and log creation to use restrictive owner-only permissions.
- Added `SensitivePasteboard` so copying the local agent token uses concealed and transient pasteboard markers.
- Removed persisted clipboard history; clipboard polling now starts only while a Clipboard History widget exists.
- Set SQLite database and WAL/SHM sidecars to `0600` and replaced the dangerous literal `:memory:` fallback with `SQLiteDatabase.inMemory()`.
- Made outbound URL validation fail closed when DNS resolution fails; added IPv4/IPv6 multicast and reserved-range blocking and redirect checks.
- Required HTTPS for remote AI endpoints; HTTP is allowed only for loopback hosts.
- Added strict bundle-ID validation and shared AppleScript escaping for media browser scripts.
- Added confirmation warnings for `list_directory`, `read_file`, `fetch_webpage`, and explicit `.app` path launches because their output or target can leave the local machine.
- Bounded subprocess output at 256 KiB while draining stdout/stderr concurrently; added timeout escalation to `SIGKILL` for agent processes and AppleScript runners.
- Removed the unnecessary `tabs` permission from the browser extension manifest.
- Added Desktop, Documents, and Downloads usage descriptions to `Resources/Info.plist`.

### Fixed

- Fixed local-agent HTTP request sessions being released before response completion, which caused `/health` timeouts outside the sandbox.
- Fixed `SQLiteDatabase` test/fallback behavior so an in-memory request no longer creates a literal `:memory:` file.
- Fixed duplicate `Cmd+W` shortcut by assigning **Show Widgets** to `Cmd+Shift+W`.
- Fixed stale “36 widgets” Settings copy to match the 37 registered widget kinds.
- Added wake/screen-change refresh hooks to Dynamic Island and widget controllers.
- Fixed Swift concurrency diagnostics in `LocationService` and reduced related build warnings.

### Documentation and Testing

- Expanded `MacPilotSelfTests` to 41 checks covering calculator/solar/parser logic, persistence, widget/Island models, security guards, clipboard privacy, browser-bridge origin rules, and local-agent auth/approval behavior.
- CI validates forbidden files and secret patterns without printing matched values, JSON config/manifest validity, browser JavaScript syntax, `Info.plist`, Git hygiene, app packaging, and the full Swift test suite on `macos-15`.
- Corrected documentation to separate verified behavior, partial integrations, experimental APIs, planned distribution work, and unsupported capabilities.

### Remaining Before Consumer Distribution

- Live manual GUI QA for display/sleep-wake behavior, communication apps, media apps, streaming sites, and browser extension pairing.
- Real product screenshots.
- Developer ID signing, Hardened Runtime, notarization, DMG packaging, Gatekeeper testing, automatic updates, and Homebrew Cask distribution.

## [0.1.0] — Initial Native Prototype

- Core SwiftUI/AppKit shell, SQLite persistence, settings, Weather, Markets, Calendar, Focus Timer, System Monitor, initial widgets, and AI chat workspace.
