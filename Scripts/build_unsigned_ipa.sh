#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

DERIVED="$ROOT/build/DerivedData"
PAYLOAD="$ROOT/build/Payload"
IPA="$ROOT/build/RixxMusic_1.0.10_unsigned.ipa"

rm -rf "$ROOT/build/DerivedData" "$PAYLOAD" "$IPA"
mkdir -p "$PAYLOAD"

xcodebuild \
  -project RixxMusic.xcodeproj \
  -scheme RixxMusic \
  -configuration Release \
  -derivedDataPath "$DERIVED" \
  -destination "generic/platform=iOS" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  build

APP="$(find "$DERIVED/Build/Products/Release-iphoneos" -maxdepth 1 -name 'RixxMusic.app' -type d | head -n 1)"
if [ -z "$APP" ]; then
  echo "No se encontro RixxMusic.app" >&2
  exit 1
fi

cp -R "$APP" "$PAYLOAD/RixxMusic.app"
bash Scripts/sing.sh
cp -R build/sing/Sing.mlmodelc "$PAYLOAD/RixxMusic.app/"
test "$(plutil -extract CFBundleVersion raw "$PAYLOAD/RixxMusic.app/Info.plist")" = 191
rm -rf "$PAYLOAD/RixxMusic.app/_CodeSignature"
rm -f "$PAYLOAD/RixxMusic.app/CodeResources" 2>/dev/null || true

echo "APP_BUNDLE_FILES:"
find "$PAYLOAD/RixxMusic.app" -maxdepth 3 -type f | sort

(cd "$ROOT/build" && zip -qry "$IPA" Payload)

echo "IPA=$IPA"
ls -lh "$IPA"
shasum -a 256 "$IPA"
