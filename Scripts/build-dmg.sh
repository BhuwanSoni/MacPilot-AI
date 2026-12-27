#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${VERSION:-0.1.0-beta}"
ARCH="$(uname -m)"
APP_NAME="MacPilot"
APP="$ROOT/$APP_NAME.app"
OUT_DIR="$ROOT/dist"
DMG_NAME="MacPilot-AI-v${VERSION}-${ARCH}.dmg"
DMG_PATH="$OUT_DIR/$DMG_NAME"
SHA_PATH="$OUT_DIR/${DMG_NAME}.sha256"
STAGING="$(mktemp -d "${TMPDIR:-/tmp}/macpilot-dmg.XXXXXX")"

cleanup() {
  rm -rf "$STAGING"
}
trap cleanup EXIT

if [[ ! -d "$APP" || "${REBUILD:-1}" == "1" ]]; then
  "$ROOT/Scripts/build-app.sh"
fi

if [[ ! -x "$APP/Contents/MacOS/MacPilotDesktop" ]]; then
  echo "Missing executable inside $APP" >&2
  exit 1
fi

codesign --verify --deep --strict "$APP"

mkdir -p "$OUT_DIR"
rm -f "$DMG_PATH" "$SHA_PATH"

cp -R "$APP" "$STAGING/$APP_NAME.app"
ln -s /Applications "$STAGING/Applications"

cat > "$STAGING/READ ME FIRST.txt" <<'EOF'
MacPilot AI (macOS 14+ · Apple Silicon Beta)

How to install:
1. Drag MacPilot.app onto the Applications folder icon in this window.
2. Open Applications and launch MacPilot.

First-launch notice (ad-hoc signed open-source beta, not notarized by Apple):
If macOS says the app cannot be opened or is from an unidentified developer:
- Option A (GUI): Open System Settings -> Privacy & Security, scroll down, and click "Open Anyway".
- Option B (Terminal): run:
    xattr -cr /Applications/MacPilot.app
  then open MacPilot from Applications.

Optional Browser Extension (JioHotstar, Kick, Twitch & Firefox):
See https://github.com/BhuwanSoni/MacPilot-AI/blob/main/BrowserExtension/README.md

Privacy:
All settings, databases, and API keys stay locally on your Mac inside:
~/Library/Application Support/MacPilotDesktop/
EOF

hdiutil create \
  -volname "MacPilot AI" \
  -srcfolder "$STAGING" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_PATH"

(
  cd "$OUT_DIR"
  shasum -a 256 "$DMG_NAME" > "${DMG_NAME}.sha256"
)

echo "Built DMG: $DMG_PATH"
echo "Checksum:  $SHA_PATH"
cat "$SHA_PATH"
ls -lh "$DMG_PATH"
