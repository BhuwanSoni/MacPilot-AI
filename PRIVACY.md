# MacPilot AI — Privacy Policy

Last updated: 2026-12-27.

MacPilot AI is designed as a local-first desktop application. There is no MacPilot-operated account service, analytics backend, advertising network, or telemetry endpoint in the source code. Features that need an external service send data only when the user configures and invokes those features.

## Data Stored on Your Mac

MacPilot stores runtime data in:

```text
~/Library/Application Support/MacPilotDesktop/
~/Library/Caches/MacPilotDesktop/
```

### Application Support

- `settings.json`: appearance, widget, weather location, market symbols, AI provider/model/base URL, agent port, and Dynamic Island preferences.
- `MacPilot.sqlite3` (+ SQLite WAL/SHM sidecars): conversations and messages, notes, tasks, focus sessions, media history, and agent activity.
- `widget-layouts.json`, `desktop-widgets-data.json`, `launcher.json`, `calculator-history.json`, `wallpaper-library.json`: widget state, layouts, habits/goals, launcher entries, calculator history, wallpaper metadata, and file paths you explicitly add.
- `.credentials.json`: user-entered OpenAI/DeepSeek/Brave/Tavily API keys and the generated local-agent bearer token. The file is `0600`, inside a `0700` directory, and excluded from backups, but it is **not encrypted at rest**.
- `Logs/MacPilot.log`: operational logs. Logging avoids intentionally recording full credentials, but logs can still contain file names, app/agent activity, and error details. Review and redact logs before sharing them.

### Caches

- `weather.json` and `stocks.json`: cached public weather/market responses. **Clear Caches** removes those cache files and media history.

### Browser Extension Storage

If you install `BrowserExtension/`, the local agent port and bearer token are saved in that browser profile's extension storage (`chrome.storage.local` or `browser.storage.local`). Remove the extension or clear its storage to delete them.

## Clipboard Data

- Clipboard History is memory-only and disappears when MacPilot quits.
- Polling occurs only while a Clipboard History widget is present.
- MacPilot skips pasteboard items marked concealed, transient, auto-generated, or by 1Password, but macOS cannot identify every password copy.
- Do not keep the Clipboard History widget active while copying highly sensitive data from applications that do not mark concealed pasteboard content.

## Network Destinations and What Is Sent

No outbound request occurs merely because the app is installed. The following destinations are contacted only when their feature is used.

| Feature | Destination | Data sent |
| --- | --- | --- |
| Weather, air quality, city lookup | Open-Meteo forecast, geocoding, and air-quality APIs | City name or selected coordinates, requested weather variables, and standard HTTP metadata such as IP address. |
| Markets and news | Yahoo Finance, Stooq, Frankfurter FX | Requested symbols/currency codes and standard HTTP metadata. |
| AI chat | User-configured OpenAI-compatible endpoint or local Ollama URL | Chat messages, model name, selected tool definitions/results, and any attachments or context you include. Cloud requests use HTTPS; local Ollama may use loopback HTTP. |
| Agent web search | DuckDuckGo HTML, Brave Search API, or Tavily API | Search query and API credential where applicable. |
| Agent web-page reader | URL you approve | Request to the target site; extracted page text can be returned to the configured AI provider as tool output. |
| Media artwork | YouTube thumbnail host (`i.ytimg.com`) or artwork URL supplied by a page/app | Thumbnail request for the active video/track. |
| Browser extension | `http://127.0.0.1:<port>` only | Active media title, artist, platform, page URL, artwork URL, playback position/duration/state, playback rate, mute/fullscreen state, browser name, and tab identifier. |

There are no MacPilot telemetry requests. Third-party destinations receive standard network information such as your IP address, TLS metadata, and request headers as part of normal internet communication. Their own privacy policies apply.

## AI Provider Transmission and Consent

MacPilot does not include a bundled AI model or a shared API key. You provide your own endpoint credentials or run Ollama locally.

When you send a chat request, the configured provider receives the conversation history and new message you submit. If a task uses tools:

- file paths/contents, directory listings, or web-page text are confirmed in the UI before being returned as tool output,
- screen-capture text and UI automation results can be sent back to the model,
- OpenAI-compatible cloud providers receive this data over HTTPS under their own terms.

Do not attach personal, confidential, regulated, or workplace data to a cloud provider unless you are authorized to share it with that provider. Ollama requests go only to the loopback URL you configure unless you deliberately point the app at another host.

## Speech Recognition

Voice input is optional and runs only after Microphone and Speech Recognition authorization. MacPilot uses Apple's Speech framework. Depending on macOS version, language, and device settings, Speech recognition may use on-device processing or Apple servers. Consult Apple's privacy documentation for the Speech feature on your system.

## macOS Permissions

MacPilot requests Calendar, Location, Microphone, Speech Recognition, Automation/Apple Events, Apple Music, Bluetooth, Accessibility, and Screen Recording only for the feature that needs them. See [README.md](README.md#macos-permissions) and [MACOS_COMPATIBILITY.md](MACOS_COMPATIBILITY.md).

## Data Retention and Deletion

Data remains on your Mac until you delete it. To remove local MacPilot data:

1. Quit MacPilot.
2. Remove the app's data directories:

```bash
rm -rf "$HOME/Library/Application Support/MacPilotDesktop"
rm -rf "$HOME/Library/Caches/MacPilotDesktop"
```

3. Remove the browser extension or clear its extension storage.
4. Revoke and rotate any cloud API keys used by MacPilot and, if needed, reset the local agent token by deleting `.credentials.json` before restarting the app.
5. Remove required permissions in **System Settings → Privacy & Security** if you no longer want MacPilot to appear there.

Conversations or content already sent to a third-party AI/search provider are subject to that provider's retention and deletion policies, not MacPilot.

## Security

See [SECURITY.md](SECURITY.md) for storage protections, local-agent authentication, residual risks, and vulnerability reporting.
