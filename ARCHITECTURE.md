# MacPilot AI — Architecture

## Package and Build Layout

MacPilot AI is a native Swift Package with no external SwiftPM dependencies:

- `MacPilotCore`: application logic, SwiftUI/AppKit UI, services, widgets, persistence, integrations, and security helpers.
- `MacPilotDesktop`: executable entry point that launches the `NSApplication` lifecycle.
- `MacPilotSelfTests`: custom executable test runner in `Tests/MacPilotSelfTests/main.swift` (not an XCTest target).

`Scripts/build-app.sh` builds the release executable, generates the icon, assembles `MacPilot.app`, and applies an ad-hoc signature with a stable designated identifier for local TCC testing. It does not perform Developer ID signing or notarization.

## Application Composition

- `MacPilotApplication` owns the programmatic AppKit lifecycle, menu bar, main window, and termination hooks.
- `AppModel` is the shared composition root for settings, database, widget engine, Dynamic Island, media, communication, weather, stocks, AI, and local-agent services.
- `MainWindowView` hosts the Dashboard, AI workspace, Productivity, Media, Markets, Widgets, and Settings sections.
- `SettingsStore` persists Codable settings through `JSONFileStore` and `SecureFileIO`.

## Widget Runtime

- `WidgetKind` declares 37 widget kinds grouped into seven categories; `WidgetPanelView` maps each kind to its SwiftUI view.
- `WidgetEngine` owns active instances, layouts, visibility, import/export, preset selection, and Smart Desktop periods.
- `WidgetPanelController` hosts each SwiftUI widget in a borderless `NSPanel`.
- Floating mode uses `.floating`; desktop-style mode uses the CoreGraphics desktop-icon window level and has macOS WindowServer/Stage Manager constraints.
- `WidgetPanelController` handles drag/resize, snap-to-grid, magnetic alignment, locking, persistence, visible-screen clamping, and screen/wake refreshes.

## Dynamic Island

- `DynamicIslandController` places borderless non-activating `NSPanel` windows from current `NSScreen` geometry. On notched displays it reads auxiliary top areas; otherwise it uses a top-centered pill fallback.
- The four levels are Micro, Expanded, Command Centre, and Immersive. Visibility and sizing are driven by `IslandModels`, settings, calls, media, Bluetooth, volume, timers, and notifications.
- `VideoActivityManager` merges local media probes and browser-extension media sessions, deduplicating tabs and preferring active playback.
- Brightness control in `IslandLiveEnvironment` dynamically loads private `DisplayServices.framework` symbols with `dlopen` and falls back when unavailable. This is an experimental distribution risk, not a public API guarantee.

## Persistence and Local Data

Runtime data is created per user under `~/Library/Application Support/MacPilotDesktop/` with owner-only directory permissions where enforced:

- `settings.json`, `widget-layouts.json`, `launcher.json`, `calculator-history.json`, `wallpaper-library.json`, and `desktop-widgets-data.json` use atomic temp-file + rename writes with `0600` files.
- `MacPilot.sqlite3` stores conversations, messages, notes, tasks, focus sessions, media history, and agent activity. The database and existing `-wal`/`-shm` sidecars are reasserted to `0600`.
- `Logs/MacPilot.log` is opened/created with `0600` permissions and appended through a serial logging queue.
- `.credentials.json` is the owner-only credential store inside the `0700` support directory, marked excluded from backup. It stores OpenAI, DeepSeek, Brave, and Tavily keys plus the generated local-agent token.
- `AppPaths.cacheDirectory` stores weather and stock response caches under `~/Library/Caches/MacPilotDesktop/`.

The Swift type is still named `KeychainStore` for compatibility, but it does **not** use the macOS login Keychain. Credentials are plaintext JSON protected only by POSIX permissions, not encrypted at rest.

`SecureFileIO` creates temporary files with `open(..., O_CREAT | O_EXCL, 0600)`, writes with `write(2)`, enforces `fchmod(0600)`, and renames atomically. It also reasserts `0700` on MacPilot's support directory tree.

## SQLite Handling

- `SQLiteDatabase` wraps system `SQLite3`, uses prepared statements with bound values, and serializes access with a lock.
- `SQLiteDatabase.inMemory()` opens a true `:memory:` database for tests instead of creating a literal `:memory:` file on disk.
- The migration script creates the required tables and is exercised by `MacPilotSelfTests`.

## Clipboard Monitoring

- `AppModel` subscribes to `widgetEngine.$instances` and starts/stops clipboard polling only when a `.clipboardHistory` widget is present.
- `DesktopWidgetsStore` keeps at most 20 text items in memory and never persists clipboard history.
- Pasteboard changes with known concealment, transient, auto-generated, or 1Password markers are skipped.
- Copying the local agent token uses `SensitivePasteboard`, which adds `org.nspasteboard.ConcealedType` and `TransientType` markers.

## Media and Communication

### Media

- `MediaService` combines CoreAudio output clients, running-app detection, AppleScript probes, Accessibility readers, and browser-page probes.
- `AppleScriptRunner` runs `/usr/bin/osascript` with bounded concurrent stdout/stderr draining, a timeout, `SIGTERM`, and escalation to `SIGKILL` if the process remains alive.
- `MediaService` validates bundle identifiers before inserting them into AppleScript and applies the shared escaping helper.
- `VideoActivityManager` and `MediaProbeParser` normalize YouTube, streaming, music, and browser metadata.

### Communication

- `CommunicationManager` selects capability-declared providers for WhatsApp, FaceTime, Teams, Zoom, Discord, and Telegram.
- Providers combine allowed Accessibility inspection (`AXUIElement`), microphone activity from CoreAudio, and app activation fallbacks.
- Direct controls depend on third-party UI labels and permission state; no public universal macOS call-control API exists.

## AI and Local Agent Data Flow

1. The user configures an OpenAI-compatible endpoint or local Ollama endpoint in Settings.
2. `OpenAIProvider` and `OllamaProvider` accept HTTPS for remote hosts. Plain HTTP is accepted only for loopback hosts.
3. Chat messages, user-selected attachments, and tool results are sent to the configured provider. Provider credentials remain local.
4. When the model requests a desktop tool, `AgentOrchestrator` resolves an argument-aware descriptor from `AgentToolCatalog`.
5. Tools marked as confirmation-required pause for a visible approval request. Denial returns a failed tool result without executing the action.
6. Approved execution occurs in `AgentToolExecutor`, with symlink-resolved path checks, sensitive-file blocking, URL validation, bounded subprocess output, and timeouts.

`LocalAgentServer` exposes an authenticated loopback API on `127.0.0.1` (default `42877`) with HTTP, WebSocket, and SSE routes. It binds only to loopback, retains active sessions until completion, requires a constant-time bearer match on all routes except `/health` and extension preflight, rejects query-string tokens, validates `Host` and `Origin`, and restricts browser-extension origins to the media-state route.

## Browser Extension Flow

1. The user loads `BrowserExtension/` as an unpacked Manifest V3 extension and enters the local agent port/token in the popup.
2. The popup stores the port and token in `chrome.storage.local` (or `browser.storage.local`).
3. Content scripts detect `video`/`audio` elements and Media Session metadata on matched sites.
4. The background service worker posts bounded sessions to `http://127.0.0.1:<port>/v1/media/browser-state` with `Authorization: Bearer <token>`.
5. `LocalAgentServer` accepts extension-origin requests only on that route, and `VideoActivityManager` merges the sessions into Dynamic Island state.
6. Responses may include play/pause, seek, mute, playback-rate, fullscreen, or focus-tab commands, which the background worker forwards to the content script.

The extension does not request the `tabs` permission. The manifest and JavaScript syntax are statically validated; live browser behavior remains unverified.

## Outbound Network Destinations

Only features invoked by the user perform outbound requests:

- Open-Meteo forecast, geocoding, and air-quality endpoints
- Yahoo Finance chart/RSS, Stooq CSV, and Frankfurter FX
- User-configured OpenAI-compatible or Ollama API
- DuckDuckGo HTML results, Brave Search API, or Tavily Search API for agent web search
- `i.ytimg.com` for YouTube thumbnail artwork
- URLs explicitly fetched by the approved `fetch_webpage` tool

URL validation blocks non-HTTP(S), loopback, private, link-local/metadata, multicast, and reserved IPv4/IPv6 targets and fails closed on DNS failure. **Residual limit:** `URLSession` resolves and connects independently after validation, so IP pinning is not provided and a DNS-rebinding window remains.

## Testing Strategy

`Tests/MacPilotSelfTests/main.swift` is a dependency-free executable runner. It covers parsing and calculations, SQLite migration, persistence, widget and Dynamic Island models, theme/layout behavior, security helpers, clipboard privacy, browser-extension origin merging, and the local-agent server. The loopback listener check skips only when the executing sandbox forbids TCP bind; outside the sandbox it runs normally.

CI runs repository hygiene and browser-extension validation on Ubuntu, then plist/config validation, the app packaging script, and the full self-test runner on `macos-15`.
