# Contributing to MacPilot AI

Thank you for helping make MacPilot AI more reliable, private, and useful for macOS users worldwide.

## Code of Conduct

Be respectful, factual, and constructive. Do not pressure maintainers to bypass macOS security controls, commit credentials, publish unverified claims, or merge integrations without clear limitations.

## Development Environment

- macOS 14+ (current project verification was on Apple Silicon macOS 27.3)
- Swift 6.0+ through Xcode or Command Line Tools
- Node.js only for browser-extension syntax checks
- No external SwiftPM dependencies are currently used; discuss any proposed dependency before adding it

`Package.swift` uses Swift tools 6.0 with `.v5` language mode. Because Command Line Tools may not provide the SwiftUI macro plugin used by Xcode, this codebase uses explicit `State(initialValue:)` storage with computed bindings rather than `@State private var` macros.

## Local Setup

```bash
mkdir -p .build-cache/clang .build-cache/swift
CLANG_MODULE_CACHE_PATH="$PWD/.build-cache/clang" \
SWIFT_MODULE_CACHE_PATH="$PWD/.build-cache/swift" \
swift build --disable-sandbox \
  -Xswiftc -module-cache-path \
  -Xswiftc "$PWD/.build-cache/swift"

./Scripts/build-app.sh
```

Run the full suite outside a network-restricting sandbox:

```bash
mkdir -p .build-cache/clang .build-cache/swift
CLANG_MODULE_CACHE_PATH="$PWD/.build-cache/clang" \
SWIFT_MODULE_CACHE_PATH="$PWD/.build-cache/swift" \
swift run --disable-sandbox \
  -Xswiftc -module-cache-path \
  -Xswiftc "$PWD/.build-cache/swift" \
  MacPilotSelfTests
```

Expected outside a sandbox: `41 passed, 0 skipped, 0 failed`. If a sandbox prevents loopback TCP binding, the listener test is reported as skipped; report the exact environment and counts rather than hiding it.

## Validation for Changes

```bash
python3 -m json.tool config.example.json >/dev/null
python3 -m json.tool BrowserExtension/manifest.json >/dev/null
plutil -lint Resources/Info.plist
node --check BrowserExtension/background.js
node --check BrowserExtension/content.js
node --check BrowserExtension/popup.js
git diff --check
```

Run `plutil -lint` and the packaging script on macOS. The GitHub Actions workflow runs the same categories on Ubuntu and `macos-15`.

## Engineering Guidelines

- Prefer verified macOS APIs. If a private API is unavoidable, isolate it, use dynamic symbol lookup, provide a safe fallback, and label it experimental in docs and UI.
- Never fabricate metrics, screenshots, benchmarks, successful provider calls, test results, or third-party integration behavior.
- Keep credentials out of source, tests, logs, docs, issue comments, and screenshots. Use temporary test fixtures and `KeychainStore`'s injectable `storeURL` where needed.
- Use `SecureFileIO` for new local files containing settings, history, cached user data, or credentials.
- Avoid unbounded `Pipe` output and blocking reads. Use bounded concurrent draining and timeouts for subprocesses.
- Keep new local-agent routes authenticated by default. Any exception must have a documented reason, origin checks, request-size limits, and tests.
- Validate external URLs with `URLSafetyValidator`, follow redirects through the guarded delegate, and document residual DNS-rebinding limitations.
- Do not add telemetry, hidden network calls, credential collection, Gatekeeper bypass instructions, or DRM circumvention.
- Add tests for pure logic and security boundaries. Network and UI integrations that cannot be automated should be documented as unverified until manually tested.

## Adding a Widget

1. Add or reuse a `WidgetKind` case in `Sources/MacPilotCore/WidgetEngine/WidgetModels.swift` and keep category/size metadata accurate.
2. Render the widget in `Sources/MacPilotCore/Views/WidgetPanelView.swift`.
3. Persist only necessary non-sensitive state. Never persist clipboard history or credentials in widget state.
4. Add pure model/parsing tests where applicable and update `FEATURES.md`/counts.

## Adding a Provider or Agent Tool

- Follow the existing capability-provider abstraction for communication/media integrations and state clearly when a feature falls back to app activation.
- Give new tools an explicit risk level and confirmation behavior in `AgentToolCatalog`.
- Reuse symlink-resolved path guards, bounded process execution, URL validation, and visible approval text for data that can leave the Mac.
- Add tests for denied and approved execution paths.

## Adding Documentation or Screenshots

- Use only real captures from a running build. Remove notifications, usernames, file paths, emails, tokens, API keys, call participants, and personal media before committing.
- Label features **Verified**, **Partially implemented**, **Experimental**, **Planned**, or **Unsupported**.
- Do not change the MIT license text or claim third-party assets are MIT-licensed.

## Pull Request Process

1. Fork the repository and create a branch such as `feat/widget-name` or `fix/security-issue`.
2. Keep each pull request focused and avoid unrelated refactors.
3. Complete the pull-request template, including exact test counts and manual QA notes.
4. Confirm no secrets, `.zshrc`, `.env`, databases, logs, certificates, app bundles, or personal absolute paths are staged.
5. For security vulnerabilities, follow [SECURITY.md](SECURITY.md) instead of opening a public issue.

By contributing, you agree that your contribution is licensed under the repository's [MIT License](LICENSE).
