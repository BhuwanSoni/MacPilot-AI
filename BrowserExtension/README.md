# MacPilot AI Media Bridge (Browser Extension)

**Status: Experimental.** The Manifest V3 structure and JavaScript syntax are validated by local checks and CI. Live pairing, metadata, and playback controls have not yet been verified across all supported browsers and websites.

The extension reports active page media metadata to MacPilot AI on loopback and forwards requested playback commands to matching `video`/`audio` elements. Supported content-script host patterns cover YouTube, YouTube Music, Netflix, Prime Video, Disney+, JioHotstar, Kick, Twitch, Spotify Web, and Vimeo.

It communicates **only** with `http://127.0.0.1:<port>/v1/media/browser-state` using the local MacPilot bearer token. It does not capture video frames, audio streams, or DRM-protected content.

## Permissions and Data

- `storage`: stores the local agent port and bearer token in the browser profile's extension storage.
- `http://127.0.0.1/*`: permits requests only to the loopback MacPilot agent.
- Content scripts: restricted to the explicit media-site patterns in `manifest.json`.
- No `tabs` permission is requested.

Media state sent to MacPilot includes the page URL, title, artist, platform, artwork URL, playback position/duration/state, playback rate, mute/fullscreen state, browser name, and tab identifier. This data stays on `127.0.0.1`; MacPilot may display it in Dynamic Island and keep media history locally according to app settings.

Anyone with access to the browser profile may read the stored bearer token. Remove the extension or clear its storage to delete the port/token. If a token is exposed, rotate it as described in [INSTALLATION.md](../INSTALLATION.md).

## Install for Chromium Browsers (Chrome, Brave, Edge, Arc)

1. Open `chrome://extensions` (or the browser's equivalent extensions page).
2. Enable **Developer mode**.
3. Click **Load unpacked** and select this `BrowserExtension` folder.
4. In MacPilot, open **Settings → Local Agent** and confirm the server is running on port `42877`.
5. Click **Copy Token** in MacPilot.
6. Open the extension toolbar popup, enter port `42877`, paste the bearer token, and click **Save & Test Connection**.
7. Open a supported media page and start playback. A successful connection shows the active session count.

## Firefox (Experimental)

The committed manifest uses Chromium's `background.service_worker` format. For a temporary Firefox test:

1. Copy this folder to a temporary location.
2. In the copied `manifest.json`, replace:

```json
"background": { "service_worker": "background.js" }
```

with:

```json
"background": { "scripts": ["background.js"] }
```

3. Open `about:debugging#/runtime/this-firefox`.
4. Choose **Load Temporary Add-on…** and select the modified `manifest.json`.
5. Pair it with the same loopback port and token.

Firefox behavior has not been live-verified. Do not treat this manual adaptation as a supported release artifact.

## Static Validation

```bash
python3 -m json.tool manifest.json >/dev/null
node --check background.js
node --check content.js
node --check popup.js
```

## Security Boundaries

- Only loopback requests are made by the extension.
- `LocalAgentServer` accepts extension origins only on token-authenticated `POST`/`OPTIONS /v1/media/browser-state`.
- All other agent endpoints reject extension origins.
- The extension reads visible page/DOM media metadata and controls only matching page media elements; it performs no screen recording or DRM bypass.
