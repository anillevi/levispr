#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Levispr"
BUNDLE_DIR="$ROOT_DIR/dist/${APP_NAME}.app"
CONTENTS_DIR="$BUNDLE_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "==> Building ${APP_NAME} (release, arm64)..."
cd "$ROOT_DIR"
swift build -c release --arch arm64

BIN_PATH="$(swift build -c release --arch arm64 --show-bin-path)/${APP_NAME}"
if [[ ! -f "$BIN_PATH" ]]; then
    echo "Error: Release binary not found at $BIN_PATH" >&2
    exit 1
fi

echo "==> Assembling ${BUNDLE_DIR}..."
rm -rf "$BUNDLE_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"
cp "$ROOT_DIR/Info.plist" "$CONTENTS_DIR/Info.plist"
printf "APPL????" > "$CONTENTS_DIR/PkgInfo"

# Bundle whisper-cli automatically if installed via Homebrew so offline fallback works out of the box
for candidate in "/opt/homebrew/bin/whisper-cli" "/usr/local/bin/whisper-cli"; do
    if [[ -x "$candidate" ]]; then
        echo "==> Bundling local Metal whisper-cli from $candidate..."
        cp "$candidate" "$RESOURCES_DIR/whisper-cli"
        chmod +x "$RESOURCES_DIR/whisper-cli"
        break
    fi
done

echo "==> Ad-hoc codesigning ${BUNDLE_DIR}..."
codesign --force --deep --sign - --identifier "com.levi.levispr" "$BUNDLE_DIR"

echo "==> Verifying codesign signature..."
codesign --verify --deep --strict --verbose=2 "$BUNDLE_DIR"

echo ""
echo "Success! Signed app bundle created at:"
echo "  $BUNDLE_DIR"
echo "Drag into /Applications or launch with:"
echo "  open \"$BUNDLE_DIR\""
