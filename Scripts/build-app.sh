#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIGURATION="${CONFIGURATION:-release}"
APP_NAME="MacPilot"
EXECUTABLE="MacPilotDesktop"
APP="$ROOT/$APP_NAME.app"
LEGACY_APP="$ROOT/dist/MacPilot Desktop.app"
LEGACY_BUILD_APP="$ROOT/.build/MacPilotDesktop.app"

mkdir -p "$ROOT/.build-cache/clang" "$ROOT/.build-cache/swift"
export CLANG_MODULE_CACHE_PATH="$ROOT/.build-cache/clang"
export SWIFT_MODULE_CACHE_PATH="$ROOT/.build-cache/swift"

cd "$ROOT"
swift build -c "$CONFIGURATION" --product "$EXECUTABLE" --disable-sandbox \
  -Xswiftc -module-cache-path -Xswiftc "$ROOT/.build-cache/swift"

BIN_PATH="$(swift build -c "$CONFIGURATION" --product "$EXECUTABLE" --show-bin-path --disable-sandbox)"
BIN="$BIN_PATH/$EXECUTABLE"

if [[ ! -x "$BIN" ]]; then
  echo "Missing built executable: $BIN" >&2
  exit 1
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$EXECUTABLE"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

ICON_SOURCE="$ROOT/Resources/AppIcon.png"
ICONSET="$ROOT/Resources/AppIcon.iconset"
if [[ ! -f "$ICON_SOURCE" ]]; then
  swift "$ROOT/Scripts/generate-icon.swift" "$ICON_SOURCE"
fi

rm -rf "$ICONSET"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$ICON_SOURCE" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  doubled=$((size * 2))
  sips -z "$doubled" "$doubled" "$ICON_SOURCE" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
swift "$ROOT/Scripts/make-icns.swift" "$ICONSET" "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

# Keep the designated requirement stable across local rebuilds so macOS TCC
# permissions remain attached to this app instead of the previous binary hash.
codesign --force --deep --sign - \
  --requirements '=designated => identifier "com.macpilot.desktop"' \
  "$APP"

# Keep one user-facing app bundle. Older builds were also copied into dist with
# a second display name, which could show up as a duplicate permission entry.
rm -rf "$LEGACY_APP"
rm -rf "$LEGACY_BUILD_APP"
rmdir "$ROOT/dist" 2>/dev/null || true
echo "Built $APP"
