#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

DERIVED="$ROOT/build/DerivedData"
PAYLOAD="$ROOT/build/Payload"
IPA="$ROOT/build/PetalMusic_1.0.0_unsigned.ipa"

rm -rf "$ROOT/build/DerivedData" "$PAYLOAD" "$IPA"
mkdir -p "$PAYLOAD"

xcodebuild \
  -project PetalMusic.xcodeproj \
  -scheme PetalMusic \
  -configuration Release \
  -derivedDataPath "$DERIVED" \
  -destination "generic/platform=iOS" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  build

APP="$(find "$DERIVED/Build/Products/Release-iphoneos" -maxdepth 1 -name 'PetalMusic.app' -type d | head -n 1)"
if [ -z "$APP" ]; then
  echo "No se encontro PetalMusic.app" >&2
  exit 1
fi

cp -R "$APP" "$PAYLOAD/PetalMusic.app"
rm -rf "$PAYLOAD/PetalMusic.app/_CodeSignature"
rm -f "$PAYLOAD/PetalMusic.app/CodeResources" 2>/dev/null || true

echo "APP_BUNDLE_FILES:"
find "$PAYLOAD/PetalMusic.app" -maxdepth 3 -type f | sort

(cd "$ROOT/build" && zip -qry "$IPA" Payload)

echo "IPA=$IPA"
ls -lh "$IPA"
shasum -a 256 "$IPA"
