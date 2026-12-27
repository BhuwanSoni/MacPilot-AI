# MacPilot AI — Security Audit and Open-Source Readiness Report

Audit date: 2026-12-27  
Project: MacPilot AI (`MacPilotDesktop`, bundle ID `com.macpilot.desktop`, release target `v0.1.0-beta`)  
Audit environment: macOS 27.3, Apple Silicon (`arm64`), Swift 6.4.4  
Scope: recursive inspection of source, tests, scripts, resources, browser extension, CI, packaging, permissions, storage, networking, local agent, and documentation.

## 1. Executive Summary

MacPilot AI is a functional native SwiftUI/AppKit prototype with no external SwiftPM dependencies and a substantial local feature set: 37 registered widgets, a four-level Dynamic Island, local AI workspace code, 16 agent tools, media/communication providers, and a Manifest V3 browser bridge.

The project was **not** ready to publish unchanged. This audit identified and fixed confirmed application security and reliability issues, replaced unsupported documentation claims with explicit status labels, added privacy/signing documentation, and strengthened CI. One credential-handling and publication matter remains open and requires the owner's explicit action and approval:

1. `.zshrc` line 6 (`AGENTROUTER_API_KEY`) was removed after owner confirmation of key revocation/rotation; lines 1–5 with the unrelated Java `PATH`/`JAVA_HOME` configuration remain preserved (`5` lines total). `.zshrc` remains gitignored and is not staged.
2. GitHub CLI is installed (`gh 2.108.0`) but **not authenticated**. The repository has no remote, published URL, or release yet; awaiting `gh auth login` in the owner's Terminal.

No exposed key or personal credential was found in tracked repository content. Because the repository has no commits, no secret has been committed to this repository's Git history.

## 2. Verification Results

| Check | Result | Notes |
| --- | --- | --- |
| Release packaging: `./Scripts/build-app.sh` | **PASS outside sandbox** | Built `MacPilot.app` in 45.47 seconds; ad-hoc signature verified. In the workspace sandbox the first attempt stopped at `dsymutil` with `Operation not permitted`; rerun outside sandbox succeeded, so this was a sandbox limitation rather than an app build failure. |
| Full self-tests outside sandbox | **41 passed, 0 skipped, 0 failed** | Includes the loopback TCP bind, bearer auth, tool catalog, denied/approved write, and session-lifecycle check. |
| Self-tests inside workspace sandbox | **40 passed, 1 skipped, 0 failed** | The local-agent listener test detects blocked TCP bind and reports `SKIP`, not a failure. |
| `swift build` / app bundle signature | **PASS** | `codesign --verify --deep --strict` passed. Signature is **ad-hoc**, `TeamIdentifier=not set`; this is not distribution signing. |
| `Resources/Info.plist` | **PASS** | `plutil -lint` passed; all required usage descriptions are present. |
| `Resources/MacPilot.entitlements` | **PASS (template only)** | `plutil -lint` passed; not yet used for a signed release. |
| `config.example.json` | **PASS** | Valid JSON; contains placeholders only. |
| Browser extension manifest | **PASS** | Manifest V3; permissions are exactly `storage`; host permission is `http://127.0.0.1/*`; `tabs` removed. |
| Browser extension JavaScript | **PASS** | `node --check` passed for `background.js`, `content.js`, and `popup.js`. |
| Secret scan of repository content | **PASS** | No secret-like values found in repository sources/resources outside ignored local files and test/example placeholders. Scan output is configured to list only path and line number. |
| Local shell configuration scan | **PASS** | `.zshrc` line 6 removed after revocation confirmation; 5 lines remain (Java 21 config). Ignored by `.gitignore`. |
| Git history check | **PASS / N/A** | No commits exist yet, so there is no repository history to scrub. Do not commit before line 6 is rotated and removed with approval. |
| MIT text | **PASS locally** | Complete standard MIT license text with `Copyright 2026 Bhuwan Soni`. GitHub license detection cannot be confirmed until the repository is published. |
| GitHub publication | **NOT STARTED** | `gh auth status`: not logged in. No remote, commit, public repository, or release exists. |

### 2.1 Previous `38 passed, 1 failed` Localhost Test

The reported failure was caused by the executing sandbox denying a localhost TCP bind (`Operation not permitted`), not by a bug in the test or server authentication. The test now explicitly detects the sandbox error and skips with a clear reason; outside the sandbox it runs and passes.

While retesting outside the sandbox, an independent application runtime bug was found: `LocalAgentServer` did not retain HTTP request sessions after routing, so a response could be lost and `/health` timed out. Server-owned session retention and cleanup were added. The complete loopback/auth/approval test now passes outside the sandbox.

## 3. Findings, Fixes, and Test Status

Severity reflects impact in the inspected codebase and current local threat model.

### F-01 — Exposed `AGENTROUTER_API_KEY` in local `.zshrc` — RESOLVED (LOCAL)

- **Location:** `.zshrc` line 6 (ignored local shell configuration, outside the repository).
- **Evidence:** Previously a six-line file where line 6 contained an `AGENTROUTER_API_KEY` assignment (redacted). Lines 1–5 contained unrelated Java `PATH`/`JAVA_HOME` configuration.
- **Resolution:** After owner confirmation of revocation/rotation, only line 6 was removed. `.zshrc` now has 5 lines (Java 21 exports preserved) and remains excluded via `.gitignore`.
- **Status:** **Resolved locally.** Never commit `.zshrc` or replacement credentials.

### F-02 — Outbound URL validation failed open and missed IPv6/reserved ranges — FIXED / HIGH

- **Location:** `Sources/MacPilotCore/Agent/WebSearchService.swift`, `URLSafetyValidator.isSafePublicWebURL`, `resolvesToPrivateOrReservedIP`, `isBlockedIPv4`, `isBlockedIPv6`, redirect delegate.
- **Evidence:** DNS resolution failure could previously allow a hostname through validation; IPv6 multicast/reserved forms and some IPv4 ranges were not covered comprehensively.
- **Actual impact:** An approved `fetch_webpage` call could reach local/private/metadata services, creating SSRF risk.
- **Fix:** Validation now fails closed on DNS failure, checks all resolved addresses, rejects loopback, private, link-local/metadata, CGNAT, multicast, documentation/reserved, and mapped IPv6 targets, and validates redirects.
- **Tested:** **Yes** — `Security hardening blocks SSRF...` self-test covers unsafe ranges, fail-closed behavior, and redirect protection. Residual DNS-rebinding risk remains (see section 4).

### F-03 — Sensitive agent tools could send data to the AI provider without approval — FIXED / HIGH

- **Location:** `Sources/MacPilotCore/Agent/AgentModels.swift`, `AgentOrchestrator.swift`, `LocalAgentServer.swift`; UI approval flow.
- **Evidence:** `list_directory`, `read_file`, and `fetch_webpage` were not consistently confirmation-gated; opening an explicit `.app` filesystem path used the generic low-risk application descriptor.
- **Actual impact:** File names, file contents, or fetched page text could be returned to a configured cloud provider without the user seeing an approval that explained the data flow.
- **Fix:** Added argument-aware `AgentToolCatalog.descriptor(for:arguments:)`, marked directory listing, file reads, and page fetches as confirmation-required with explicit provider-transmission warnings, and made explicit `.app` paths high-risk/confirmation-required.
- **Tested:** **Yes** — tool catalog, denied/approved write, and server execution tests pass; the catalog assertions cover confirmation-required entries.

### F-04 — Local agent sessions were dropped before response completion — FIXED / HIGH RELIABILITY

- **Location:** `Sources/MacPilotCore/Agent/LocalAgentServer.swift`, `accept` and `route`.
- **Evidence:** Outside-sandbox `/health` timed out because request/session lifetime was not retained independently of the temporary local routing reference.
- **Actual impact:** Local agent clients, diagnostics, and browser pairing could fail despite the server reporting running.
- **Fix:** Server now owns active sessions in a dictionary keyed by session ID, retains them until response completion or close, and cleans up tasks/WebSockets on `onClose`.
- **Tested:** **Yes outside sandbox** — local-agent test passes; inside sandbox it is skipped due denied TCP bind.

### F-05 — Remote Ollama endpoint allowed cleartext HTTP — FIXED / MEDIUM

- **Location:** `Sources/MacPilotCore/AI/AIProvider.swift`, `OpenAIProvider.init`, `OllamaProvider.init`.
- **Evidence:** Provider URL validation allowed `http://` more broadly than loopback for Ollama.
- **Actual impact:** A remote AI endpoint could receive prompts and credentials over unencrypted transport.
- **Fix:** Remote endpoints require HTTPS; plain HTTP is allowed only for loopback hosts (`127.0.0.1`, `localhost`, `::1`).
- **Tested:** **Yes** — provider URL validation assertions pass in the security self-test.

### F-06 — Media browser AppleScript lacked strict bundle-ID validation — FIXED / MEDIUM

- **Location:** `Sources/MacPilotCore/Media/MediaService.swift`, browser script builders; `AppleScriptRunner.swift`.
- **Evidence:** Browser application identifiers used in script generation were not consistently constrained to known safe bundle IDs, and string handling was spread across helpers.
- **Actual impact:** A malformed or attacker-influenced application identifier could alter generated AppleScript source.
- **Fix:** Added `safeAppleScriptBundleID` validation, rejected invalid identifiers, and used the shared AppleScript escaping helper.
- **Tested:** **Build and static verification passed.** Live AppleScript browser control was not GUI-verified in this environment.

### F-07 — Subprocess output could deadlock, grow unbounded, or survive timeout — FIXED / MEDIUM

- **Location:** `Sources/MacPilotCore/Agent/AgentToolExecutor.swift` (`runProcess`), `Sources/MacPilotCore/Media/AppleScriptRunner.swift`, new `Sources/MacPilotCore/Core/BoundedPipeReader.swift`.
- **Evidence:** Waiting for process exit before draining pipes can deadlock when output fills the pipe; retaining all output can consume large memory; `terminate()` alone does not guarantee termination.
- **Actual impact:** Agent terminal commands or media scripts could hang, exhaust memory, or leave child processes running.
- **Fix:** stdout/stderr are drained concurrently while the process runs, retained output is capped at 256 KiB, final returned agent output is additionally truncated, timeout sends `SIGTERM`, and a still-running process receives `SIGKILL` after 1.5 seconds. `AppleScriptRunner` also guards continuation resumption and drains pipes concurrently.
- **Tested:** **Bounded reader and build tests pass.** Timeout/escalation code paths are implemented and reviewed but not exercised with a deliberately hanging process in the automated suite.

### F-08 — Local file, database, and log permission handling was incomplete — FIXED / MEDIUM

- **Location:** `Sources/MacPilotCore/Core/JSONFileStore.swift`, `KeychainStore.swift`, `SQLiteDatabase.swift`, `AppLog.swift`; new `Sources/MacPilotCore/Core/SecureFileIO.swift`.
- **Evidence:** Several JSON/credential writes relied on Foundation's default file permissions; SQLite `-wal`/`-shm` sidecars were not reasserted to owner-only; log creation had a brief default-permission window before attribute changes.
- **Actual impact:** Sensitive settings, credentials, conversation history, or logs could be readable by other local users depending on umask and directory state.
- **Fix:** Added `SecureFileIO` using `open(..., O_CREAT | O_EXCL, 0600)`, `fchmod(0600)`, and atomic rename inside a `0700` support directory. `JSONFileStore` and `KeychainStore` use it; SQLite database/sidecars are reasserted to `0600`; `AppLog` creates/appends with `open(..., 0600)` and reasserts `fchmod(0600)`.
- **Tested:** **Yes** — credential permission and private-directory checks pass. Writes are not encrypted; see residual risk R-02.

### F-09 — In-memory SQLite fallback created a literal `:memory:` file — FIXED / MEDIUM

- **Location:** `Sources/MacPilotCore/Core/SQLiteDatabase.swift`, initialization and `inMemory()`.
- **Evidence:** Passing `URL(fileURLWithPath: ":memory:")` into file-path SQLite open logic could create/use a literal file named `:memory:` instead of a transient database.
- **Actual impact:** Tests or fallbacks could read/write an unintended local file and leak data between instances.
- **Fix:** Added a true `SQLiteDatabase.inMemory()` initializer using `sqlite3_open_v2(":memory:", ...)` and updated tests.
- **Tested:** **Yes** — SQLite migration and storage tests pass.

### F-10 — Clipboard polling/history and token copy exposed unnecessary privacy risk — FIXED / MEDIUM

- **Location:** `Sources/MacPilotCore/Productivity/DesktopWidgetsStore.swift`, `Sources/MacPilotCore/App/AppModel.swift`, `LocalAgentService.copyToken()`, new `SensitivePasteboard.swift`.
- **Evidence:** Clipboard history was previously included in persisted widget state and polling could run independently of whether a Clipboard History widget existed. Token copy used a plain general-pasteboard write without concealment markers.
- **Actual impact:** Clipboard text could persist on disk, be observed when no widget needed it, or sync through clipboard managers.
- **Fix:** Removed clipboard history from persisted state and legacy restore, made history memory-only and capped at 20 items, start/stop the 1.5-second timer based on `.clipboardHistory` widget presence, and copy the token with `org.nspasteboard.ConcealedType` and `TransientType`.
- **Tested:** **Yes** — memory-only persistence, directory permissions, and sensitive pasteboard helper behavior pass automated tests.

### F-11 — Browser extension requested unnecessary `tabs` permission — FIXED / LOW

- **Location:** `BrowserExtension/manifest.json`.
- **Evidence:** Manifest included `tabs` in `permissions` although the extension uses content scripts and host permissions for media pages.
- **Actual impact:** Broader browser permission prompt and privacy exposure than needed.
- **Fix:** Removed `tabs`; retained only `storage` and loopback host permission.
- **Tested:** **Yes** — manifest validation and CI assertion reject reintroduction of `tabs`.

### F-12 — File-folder usage descriptions were missing from `Info.plist` — FIXED / LOW

- **Location:** `Resources/Info.plist`.
- **Evidence:** The app reads Desktop/Documents/Downloads metadata, but those usage-description keys were absent.
- **Actual impact:** Unclear or noncompliant TCC prompts; potential access failure on newer macOS releases.
- **Fix:** Added `NSDesktopFolderUsageDescription`, `NSDocumentsFolderUsageDescription`, and `NSDownloadsFolderUsageDescription` with scoped explanations.
- **Tested:** **Yes** — `plutil -lint` and packaging build passed; live prompts were not manually exercised.

### F-13 — Stale Settings text said “36 widgets” — FIXED / LOW

- **Location:** `Sources/MacPilotCore/Views/SettingsView.swift`.
- **Evidence:** `WidgetKind` contains 37 cases, while the Settings footer told users the marketplace manages 36.
- **Actual impact:** Misleading UI copy.
- **Fix:** Corrected the text to 37.
- **Tested:** **Yes** — release build succeeded.

### F-14 — Swift concurrency / mutation diagnostics — FIXED / LOW

- **Location:** `Sources/MacPilotCore/Weather/LocationService.swift`, `Sources/MacPilotCore/Media/AccessibilityMediaReader.swift`, `Tests/MacPilotSelfTests/main.swift`.
- **Evidence:** Delegate conformance and async-usage diagnostics; a test theme variable and a keyboard Unicode buffer variable were never mutated.
- **Impact:** Warning noise and future Swift 6 language-mode breakage risk.
- **Fix:** Used `@preconcurrency CLLocationManagerDelegate`, changed immutable values to `let`, and corrected the custom test theme value.
- **Tested:** **Yes** — application release build emits no source diagnostic for these issues. Pre-existing `NSLock`/`DispatchSemaphore` warnings remain in the test runner under Swift 6 language mode (see R-05).

## 4. Residual Risks and Unresolved Work

### R-01 — DNS-rebinding race remains — HIGH for outbound fetch threat model

`URLSafetyValidator` resolves DNS before validation, but `URLSession` performs its own resolution/connection later. The validated IP is not pinned. A malicious authoritative DNS server could rebind between the two lookups. Mitigation requires a custom connection layer that connects to the validated IP while preserving the original TLS server name/HTTP Host, with tests.

### R-02 — Credentials are owner-only but not encrypted at rest — MEDIUM

`.credentials.json` is `0600` inside a `0700` directory and excluded from backup, but it is plaintext JSON. Same-user processes and administrators/root can read it. Future work should evaluate a properly signed Keychain/Data Protection design or explicit user choice without reintroducing repeated prompts.

### R-03 — Private `DisplayServices.framework` brightness control — MEDIUM distribution risk

`IslandLiveEnvironment` loads `/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices` with `dlopen` and has fallback logic. This is not a public macOS API and may be blocked by future macOS versions, Hardened Runtime, notarization, or App Review. Migrate to a public API or keep the feature explicitly experimental.

### R-04 — Live third-party and GUI QA is incomplete — MEDIUM release risk

- Not live-verified: WhatsApp/FaceTime direct call controls; Teams, Zoom, Discord, Telegram providers (apps were not installed); Spotify/VLC (not installed); browser extension pairing and streaming controls; multi-display drag; Stage Manager; full-screen Island; sleep/wake recovery; every widget's interactive behavior.
- Static/parser tests do not prove a third-party UI or provider will continue behaving as expected.

### R-05 — Test-runner Swift concurrency warnings remain — LOW

`Tests/MacPilotSelfTests/main.swift` still uses `NSLock` and `DispatchSemaphore.wait` in async contexts, which are warnings in Swift 5 language mode and errors in Swift 6 language mode. They do not fail the current build. Also, linker warnings mention missing Command Line Tools search paths on the current toolchain; they do not fail linking.

### R-06 — Real screenshots are absent — LOW documentation gap

No screenshots were fabricated. `docs/screenshots/README.md` contains a capture plan; genuine captures should be added before broad public promotion.

### R-07 — Key rotation and removal are unresolved publication blockers — OPEN / HIGH

See F-01. Publication must not proceed until the owner confirms revocation/rotation and explicitly authorizes removal of only `.zshrc` line 6.

### R-08 — Signing, notarization, DMG, updates, and Cask are not complete — PLANNED

`MacPilot.app` is ad-hoc signed (`Signature=adhoc`, `TeamIdentifier=not set`). `SIGNING_NOTARIZATION.md` and `Resources/MacPilot.entitlements` prepare the next milestone only. No unsigned DMG may be presented as a consumer-ready app.

### R-09 — Git publication is not complete — WAITING FOR APPROVAL

- Git repository exists locally on `main`, with files staged as initial additions but **no commit**.
- No remote is configured.
- `gh` is installed but not authenticated.
- Repository name availability and GitHub MIT recognition cannot be checked until `gh auth login` is completed and publication is approved.

## 5. Files Changed in This Preparation

### New Files

- `PRIVACY.md`
- `SIGNING_NOTARIZATION.md`
- `Resources/MacPilot.entitlements`
- `Sources/MacPilotCore/Core/BoundedPipeReader.swift`
- `Sources/MacPilotCore/Core/SecureFileIO.swift`
- `Sources/MacPilotCore/Core/SensitivePasteboard.swift`

### Security, Reliability, UI, and Test Code

- `Sources/MacPilotCore/AI/AIProvider.swift`
- `Sources/MacPilotCore/Agent/AgentModels.swift`
- `Sources/MacPilotCore/Agent/AgentOrchestrator.swift`
- `Sources/MacPilotCore/Agent/AgentToolExecutor.swift`
- `Sources/MacPilotCore/Agent/LocalAgentServer.swift`
- `Sources/MacPilotCore/Agent/LocalAgentService.swift`
- `Sources/MacPilotCore/Agent/WebSearchService.swift`
- `Sources/MacPilotCore/App/AppModel.swift`
- `Sources/MacPilotCore/Core/AppLog.swift`
- `Sources/MacPilotCore/Core/JSONFileStore.swift`
- `Sources/MacPilotCore/Core/KeychainStore.swift`
- `Sources/MacPilotCore/Core/SQLiteDatabase.swift`
- `Sources/MacPilotCore/Media/AccessibilityMediaReader.swift`
- `Sources/MacPilotCore/Media/AppleScriptRunner.swift`
- `Sources/MacPilotCore/Media/MediaService.swift`
- `Sources/MacPilotCore/Productivity/DesktopWidgetsStore.swift`
- `Sources/MacPilotCore/Views/SettingsView.swift`
- `Sources/MacPilotCore/Weather/LocationService.swift`
- `Tests/MacPilotSelfTests/main.swift`

### Resources, Extension, CI, and Documentation

- `Resources/Info.plist`
- `BrowserExtension/manifest.json`
- `BrowserExtension/README.md`
- `.github/workflows/ci.yml`
- `README.md`
- `FEATURES.md`
- `ARCHITECTURE.md`
- `MACOS_COMPATIBILITY.md`
- `SECURITY.md`
- `INSTALLATION.md`
- `CONTRIBUTING.md`
- `CHANGELOG.md`
- `MACPILOT_AUDIT.md`
- `RELEASE_CHECKLIST.md`
- `docs/screenshots/README.md`

## 6. License and Third-Party Review

- `LICENSE` contains the complete standard MIT License text with `Copyright 2026 Bhuwan Soni`; no custom clause was added.
- `Package.swift` has no external SwiftPM package dependencies.
- `Resources/AppIcon.png` is generated from `Scripts/generate-icon.swift` in this project.
- macOS frameworks, SF Symbols, SF Pro, public data feeds, AI providers, and third-party application names/logos remain subject to their own terms and are not relicensed under MIT.
- No third-party image assets, media artwork, app icons, or vendor SDKs were found bundled in the repository.
- GitHub's automated MIT recognition can only be verified after the repository is published.

## 7. Publication Verdict

**Code and repository preparation:** complete enough for owner review, with all automated checks currently passing outside the sandbox.

**Public publication is blocked** until the owner explicitly:

1. Confirms the exposed AgentRouter key has been revoked/rotated and authorizes removing **only `.zshrc` line 6** while preserving lines 1–5.
2. Completes `gh auth login` locally (never by pasting credentials into chat).
3. Authorizes creating public repository `MacPilot-AI`, making the initial commit, pushing `main`, and publishing source-only release `v0.1.0-beta`.

Before those approvals, no commit, remote, public repository, or release should be created, and no unsigned DMG should be uploaded.
