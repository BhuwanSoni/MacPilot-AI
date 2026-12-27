# Installation and Developer Setup

There are two ways to run **MacPilot AI**:
- **Quick install (recommended for Apple Silicon users):** Download the ready-to-install `.dmg` beta below — no Xcode or coding needed.
- **Build from source (developers & Intel Macs):** Build `MacPilot.app` locally via `./Scripts/build-app.sh`.

## Quick Install via `.dmg` (No Coding Required)

1. Download from the [`v0.1.0-beta` GitHub Release](https://github.com/BhuwanSoni/MacPilot-AI/releases/tag/v0.1.0-beta):
   - **`MacPilot-AI-v0.1.0-beta-arm64.dmg`** (macOS 14+, Apple Silicon `arm64`, ~5.4 MB)
   - **`MacPilot-AI-v0.1.0-beta-arm64.dmg.sha256`** (optional checksum verification)
2. Double-click the `.dmg` file and drag **`MacPilot.app`** onto **`Applications`**.
3. Open **MacPilot** from `/Applications`. Because this open-source beta is **ad-hoc signed and not notarized by Apple**, macOS Gatekeeper may show a warning on the first launch only:
   - **GUI:** Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.
   - **Terminal (alternative):**
     ```bash
     xattr -cr /Applications/MacPilot.app
     open /Applications/MacPilot.app
     ```
4. *(Optional)* Verify the `.dmg` checksum before opening:
   ```bash
   cd ~/Downloads && shasum -a 256 -c MacPilot-AI-v0.1.0-beta-arm64.dmg.sha256
   ```

To build your own `.dmg` from source later, run `./Scripts/build-dmg.sh` (outputs to `dist/`).

---

## Requirements (Building from Source)

- macOS 14.0 or later (the current audit was run on Apple Silicon macOS 27.3)
- Xcode or Command Line Tools with a Swift 6.0+ toolchain
- Git
- Node.js 18+ only if you want to validate the browser extension locally

Install Command Line Tools if needed:

```bash
xcode-select --install
swift --version
```

## 1. Clone the Repository

After the public repository is available, use the clone URL shown on GitHub:

```bash
git clone <repository-url> MacPilot-AI
cd MacPilot-AI
```

From an existing local checkout, start at step 2.

## 2. Build the App

Using repository-local Swift caches avoids permission issues with global cache directories:

```bash
mkdir -p .build-cache/clang .build-cache/swift
CLANG_MODULE_CACHE_PATH="$PWD/.build-cache/clang" \
SWIFT_MODULE_CACHE_PATH="$PWD/.build-cache/swift" \
swift build --disable-sandbox \
  -Xswiftc -module-cache-path \
  -Xswiftc "$PWD/.build-cache/swift"

./Scripts/build-app.sh
```

The script produces `./MacPilot.app`. It:

1. Builds `MacPilotDesktop` in release configuration.
2. Generates the app icon if `Resources/AppIcon.png` is missing.
3. Copies the executable and `Resources/Info.plist` into the app bundle.
4. Ad-hoc signs the bundle with a stable local designated identifier.
5. Removes legacy duplicate `.app` copies to avoid duplicate TCC entries.

Launch it:

```bash
open ./MacPilot.app
```

### Optional: Install to `/Applications`

Keep only one copy of the app so macOS permission entries stay consistent:

```bash
rm -rf /Applications/MacPilot.app
cp -R ./MacPilot.app /Applications/MacPilot.app
open /Applications/MacPilot.app
```

The `rm -rf` line is intentionally shown as an explicit replacement step. If you do not want to remove an existing copy, drag the new `MacPilot.app` to Applications and choose Replace in Finder.

## 3. Run the Test Suite and Validation

Full self-tests:

```bash
mkdir -p .build-cache/clang .build-cache/swift
CLANG_MODULE_CACHE_PATH="$PWD/.build-cache/clang" \
SWIFT_MODULE_CACHE_PATH="$PWD/.build-cache/swift" \
swift run --disable-sandbox \
  -Xswiftc -module-cache-path \
  -Xswiftc "$PWD/.build-cache/swift" \
  MacPilotSelfTests
```

Expected outside a sandbox: `41 passed, 0 skipped, 0 failed`.

Inside the Codex workspace sandbox, loopback TCP bind is blocked; the local-agent listener test is reported as skipped rather than failed: `40 passed, 1 skipped, 0 failed`. Run the tests outside the sandbox to exercise that check.

Static checks:

```bash
python3 -m json.tool config.example.json >/dev/null
python3 -m json.tool BrowserExtension/manifest.json >/dev/null
plutil -lint Resources/Info.plist
node --check BrowserExtension/background.js
node --check BrowserExtension/content.js
node --check BrowserExtension/popup.js
```

## 4. Configure MacPilot Locally

Every installation creates its own data under `~/Library/Application Support/MacPilotDesktop/`. No API keys, settings, token, or database are shipped in the repository.

### Weather and Markets

Open-Meteo, Yahoo Finance, Stooq, and Frankfurter FX work without API keys, subject to public service availability and rate limits.

### AI Provider

1. Open **Settings → MacPilot AI**.
2. Choose OpenAI-compatible, DeepSeek, or local Ollama.
3. Enter your own API key for a cloud provider, or use the loopback Ollama URL (for example `http://127.0.0.1:11434`).
4. Save the key. It is written to `.credentials.json` with owner-only permissions. It is not encrypted at rest.
5. Remote provider URLs must use HTTPS. Plain HTTP is permitted only for loopback hosts.

Cloud API usage is billed by your provider and is not included with MacPilot.

### Local Agent and Token

The local agent starts on `127.0.0.1:42877` when enabled. Each Mac gets its own random 64-hex-character bearer token. Copy it from **Settings → Local Agent → Copy Token**. The copy is marked concealed and transient for clipboard managers.

Do not post the token in issues, screenshots, logs, or chat. If it is exposed, quit MacPilot, delete `~/Library/Application Support/MacPilotDesktop/.credentials.json`, restart the app to generate a new token, re-enter API keys, and update any paired browser extension. Deleting that file also deletes saved cloud/search API keys.

## 5. Optional Browser Extension

The extension is experimental and has been statically validated, not live-tested across every supported website.

### Chromium Browsers (Chrome, Brave, Edge, Arc)

1. Open `chrome://extensions` (or `brave://extensions`, `edge://extensions`, or `arc://extensions`).
2. Enable **Developer mode**.
3. Choose **Load unpacked** and select the `BrowserExtension` directory in this repository.
4. Open **MacPilot → Settings → Local Agent** and confirm the server is running on port `42877`.
5. Click **Copy Token**.
6. Open the extension popup, keep port `42877`, paste the token, and click **Save & Test Connection**.
7. Open a supported media page and play media. The extension sends metadata only to `127.0.0.1`.

### Firefox

Firefox does not use the Chromium `background.service_worker` key. To test temporarily:

1. Copy `BrowserExtension/` to a temporary folder.
2. In its `manifest.json`, replace `"background": { "service_worker": "background.js" }` with `"background": { "scripts": ["background.js"] }`.
3. Open `about:debugging#/runtime/this-firefox`.
4. Choose **Load Temporary Add-on…** and select the modified `manifest.json`.
5. Pair the extension using the same local port and token.

This Firefox adaptation is experimental and not part of the statically validated Chromium manifest.

## 6. Permissions

Grant permissions only when the corresponding feature asks:

- **Calendar:** Calendar/Agenda widgets.
- **Location:** Current-location weather and solar calculations.
- **Microphone and Speech Recognition:** AI voice input.
- **Automation / Apple Events:** media metadata/control and browser page queries.
- **Apple Music:** Music playback metadata.
- **Bluetooth:** Dynamic Island Bluetooth device/battery display.
- **Accessibility:** optional direct call controls and approval-gated UI automation.
- **Screen Recording:** only the approval-gated `capture_screen` tool.
- **Desktop / Documents / Downloads:** local file widgets and user-requested file actions.

Open **System Settings → Privacy & Security** to review or revoke them at any time.

## 7. Troubleshooting

### `swift` cannot write its module cache

Use the local-cache commands shown above. Do not change ownership or permissions on system-wide cache directories.

### Gatekeeper blocks a downloaded copy

An ad-hoc build is not notarized. There is no supported download yet; build locally with `./Scripts/build-app.sh`. Do not disable Gatekeeper or use `xattr` to bypass verification. Signed/notarized distribution is tracked in [SIGNING_NOTARIZATION.md](SIGNING_NOTARIZATION.md).

### Chrome/Safari metadata is missing

- Confirm **System Settings → Privacy & Security → Automation** allows MacPilot to control the browser.
- In Chrome, enable **View → Developer → Allow JavaScript from Apple Events**.
- In Safari, enable **Develop → Allow JavaScript from Apple Events**.
- Alternatively, pair the browser extension for sites it supports.

### Call buttons only open the app

Direct controls require Accessibility permission and recognizable third-party UI labels. Without them, MacPilot intentionally falls back to activating the app instead of pretending a call was answered or ended.

### Local agent connection test fails

- Confirm the agent is enabled and listening on `127.0.0.1:42877`.
- Re-copy the token from Settings and paste it into the client/extension.
- Check that no other process owns the configured port, then choose another loopback port in Settings.
- Ensure the request uses `Authorization: Bearer <token>`; query-string tokens are intentionally rejected.

### Reset local data

Quit MacPilot first, then remove the data directories while the app is not running:

```bash
rm -rf "$HOME/Library/Application Support/MacPilotDesktop"
rm -rf "$HOME/Library/Caches/MacPilotDesktop"
```

You can also use **Settings → Delete Chats, Notes & History** for the database-backed content, or **Clear Caches** for cache files. See [PRIVACY.md](PRIVACY.md) for exactly what is stored.
