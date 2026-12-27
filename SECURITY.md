# Security Policy

MacPilot AI is a local-first macOS application, but it can read local files, send approved data to an AI provider, and expose a loopback agent endpoint for local automation. This document describes the current protections and the risks that remain.

## Supported Versions

Security fixes target the `main` branch and the latest published beta. The project has not yet published a signed or notarized binary; source builds are ad-hoc signed.

## Local Data and Credential Protection

Runtime data is stored under `~/Library/Application Support/MacPilotDesktop/` with owner-only permissions enforced by `SecureFileIO` and `SQLiteDatabase`:

- Support directory and `Logs/` use `0700` where enforced; newly written files use `0600` through temporary-file creation and atomic rename.
- `.credentials.json` contains OpenAI, DeepSeek, Brave, and Tavily keys plus a randomly generated 64-hex-character per-install local-agent token. It is `0600`, inside the `0700` support directory, and marked excluded from backups.
- Credentials are **not encrypted at rest**. Any process running as the same macOS user, or an administrator/root compromise, can potentially read them.
- `MacPilot.sqlite3` and existing `-wal`/`-shm` sidecars are reasserted to `0600`.
- `Logs/MacPilot.log` is created with `0600` using `open(2)` and reasserted with `fchmod(2)` on append.

The Swift type `KeychainStore` is a historical name. It uses the owner-only JSON credential file, not the macOS login Keychain. The application does not embed credentials in the source tree or app bundle.

## Clipboard Privacy

- Clipboard history is in-memory only and is not written to JSON or SQLite.
- Polling starts only when a `.clipboardHistory` widget exists and stops when it is removed.
- Known concealed (`org.nspasteboard.ConcealedType`), transient, auto-generated, and 1Password pasteboard markers are skipped.
- Copying the local agent token in Settings uses concealed and transient pasteboard markers.

**Limitation:** macOS does not provide a universal way to identify passwords. If an app copies a password without a recognized concealment marker, the clipboard widget can capture it while active.

## Local Agent Server

`LocalAgentServer` is the highest-impact local surface because it can run approved desktop actions.

- Binds only to `127.0.0.1`; it is not configured as a LAN or public server.
- Every route except `/health` and the extension preflight requires `Authorization: Bearer <token>`.
- Token verification uses a constant-time comparison over UTF-8 bytes.
- Query-string authentication is disabled, including on `/ws`.
- `Host` headers are restricted to `127.0.0.1`, `localhost`, and loopback IPv6 forms.
- Cross-origin browser requests are rejected. `chrome-extension://` and `moz-extension://` origins are accepted only on token-authenticated `POST`/`OPTIONS /v1/media/browser-state` and matching CORS preflight responses.
- Response headers include `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, and `Content-Security-Policy: default-src 'none'`.
- Request sessions are retained by the server until response completion, and cleanup cancels active work and removes WebSocket/session state.

### Agent Approval Boundaries

The following tools require explicit UI confirmation before execution:

- `list_directory`, `read_file`, `write_file`, `create_directory`, and `move_file`
- `run_terminal`
- `fetch_webpage`
- `capture_screen`
- `click_at`, `type_text`, and `press_key`
- `open_application` when the requested target is an explicit `.app` filesystem path

Directory listing and file reading warn that paths or contents are sent to the configured AI provider. Web-page fetching warns that extracted page text is sent to the provider. Denied requests return failure without executing the tool.

`open_url`, `list_applications`, `web_search`, `wait`, and normal application-name launch requests are not confirmation-gated. Review the model's activity and approval prompts before granting broad desktop access.

### File and Process Guards

- File paths are resolved through symlinks before sensitive-file checks.
- Sensitive shell configuration, credential files, SSH material, and `.git/config` are blocked as agent file targets where identified by the executor.
- Shell and helper subprocesses drain stdout/stderr concurrently while retaining at most 256 KiB. Timed-out processes receive `SIGTERM`, then `SIGKILL` if still running after the grace period.
- AppleScript execution uses bounded concurrent output handling and timeout termination.
- Media browser scripts validate bundle identifiers and use the shared AppleScript escaping helper before invocation.

## Network and SSRF Defense

- Remote AI endpoints must use HTTPS. Plain HTTP is allowed only for loopback hosts (`127.0.0.1`, `localhost`, or `::1`), such as a local Ollama server.
- `URLSafetyValidator` accepts only `http`/`https`, rejects loopback/private/link-local/metadata/CGNAT/multicast/reserved IPv4 and IPv6 addresses, checks all returned addresses from `getaddrinfo`, and fails closed if DNS resolution fails.
- Redirects are checked by `PublicRedirectGuardDelegate` before following.
- `fetch_webpage` validates the initial URL and each redirect target.

**Residual DNS-rebinding risk:** validation resolves a hostname before `URLSession` performs its own DNS lookup and connection. The two lookups are not pinned to the same IP address. A malicious authoritative DNS server could answer with a public address for validation and a private address for the subsequent connection. Current mitigation reduces common SSRF paths but does not eliminate this race. A future fix should connect to a validated IP with the original `Host`/TLS server name through a custom connection layer.

## Browser Extension

- `BrowserExtension/manifest.json` requests only `storage` plus host permission for `http://127.0.0.1/*`; it no longer requests `tabs`.
- Content scripts run only on explicit media-site host patterns and send page media metadata to the background worker.
- The background worker sends media sessions only to the configured loopback port with the bearer token.
- The port and token are stored in browser extension local storage. Anyone with access to that browser profile can read them; treat the token like a local password.
- The extension does not capture video frames, audio streams, or DRM-protected content.

## macOS Permissions

`Resources/Info.plist` declares usage descriptions for Calendar, Desktop, Documents, Downloads, Location, Microphone, Speech Recognition, Apple Events, Apple Music, and Bluetooth. Accessibility and Screen Recording have no Info.plist usage-description keys; macOS manages them through runtime TCC prompts/System Settings.

MacPilot does not disable SIP, Gatekeeper, TCC, or sandbox protections. Do not advise users to run `xattr` bypass commands to make an unsigned build look trusted; build locally or wait for notarized distribution.

## Known Residual Security Risks

1. **Unencrypted credentials at rest:** `0600` permissions do not protect against same-user malware or administrator access.
2. **DNS-rebinding window:** described above; IP pinning is not implemented.
3. **Third-party UI automation:** Accessibility controls and media AppleScripts depend on app-specific labels/scripts and can break or target the wrong control if an app changes.
4. **Private DisplayServices API:** `dlopen` of `/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices` is a compatibility and distribution risk, even with fallback behavior.
5. **No signed/notarized binary:** downloaded ad-hoc builds cannot be trusted by Gatekeeper as publisher-verified software.
6. **Live integration coverage is incomplete:** browser extension, third-party media apps, call controls, multi-display behavior, and permission flows need manual testing before broad release.

## Reporting a Vulnerability

Please do not open a public issue containing exploit details, secrets, tokens, or personal data.

After the repository is published, report privately through GitHub Security Advisories for the repository. Include:

- affected file/function and commit,
- macOS version and hardware,
- reproduction steps,
- observed security impact,
- suggested mitigation if known.

Do not include live API keys or bearer tokens. Rotate any credential that may have been exposed before sharing logs.

## Pre-Release Contributor Checks

Never commit `.zshrc`, shell history, `.env`, `.credentials.json`, `.agent-token`, `*.pem`, `*.key`, `*.p12`, SQLite databases, logs, app bundles, or screenshots containing personal information. Run the checks in [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request.
