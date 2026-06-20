#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DERIVED="$(mktemp -d /tmp/boringNotch-derived.XXXXXX)"
DIST="$ROOT/dist"
APP_NAME="boringNotch.app"
APP="$DERIVED/Build/Products/Release/$APP_NAME"
STAGE="$(mktemp -d /tmp/boringNotch-package.XXXXXX)"
STAGED_APP="$STAGE/$APP_NAME"
MAIN_ENTITLEMENTS="$DERIVED/boringNotch-main.entitlements"
XPC_ENTITLEMENTS="$ROOT/BoringNotchXPCHelper/BoringNotchXPCHelper.entitlements"

trap 'rm -rf "$STAGE" "$DERIVED"' EXIT

cd "$ROOT"

rm -rf "$DIST"
mkdir -p "$DIST"

clear_metadata() {
  find "$1" -exec xattr -c {} + 2>/dev/null || true
}

xcodebuild \
  -project boringNotch.xcodeproj \
  -scheme boringNotch \
  -configuration Release \
  -derivedDataPath "$DERIVED" \
  build \
  CODE_SIGN_IDENTITY=- \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO

if [[ ! -d "$APP" ]]; then
  echo "Build did not produce $APP" >&2
  exit 1
fi

/usr/bin/sed 's/$(PRODUCT_BUNDLE_IDENTIFIER)/theboringteam.boringnotch/g' \
  "$ROOT/boringNotch/boringNotch.entitlements" > "$MAIN_ENTITLEMENTS"
/usr/libexec/PlistBuddy -c \
  "Add :com.apple.security.cs.disable-library-validation bool true" \
  "$MAIN_ENTITLEMENTS" 2>/dev/null || \
  /usr/libexec/PlistBuddy -c \
    "Set :com.apple.security.cs.disable-library-validation true" \
    "$MAIN_ENTITLEMENTS"
/usr/libexec/PlistBuddy -c \
  "Set :com.apple.security.app-sandbox false" \
  "$MAIN_ENTITLEMENTS"

ditto --norsrc --noextattr --noqtn --noacl "$APP" "$STAGED_APP"
clear_metadata "$STAGED_APP"

for item in \
  "$STAGED_APP/Contents/Frameworks/Lottie.framework" \
  "$STAGED_APP/Contents/Frameworks/MediaRemoteAdapter.framework" \
  "$STAGED_APP/Contents/Frameworks/Sparkle.framework"; do
  if [[ -e "$item" ]]; then
    /usr/bin/codesign --force --deep --sign - --timestamp=none "$item"
  fi
done

if [[ -e "$STAGED_APP/Contents/XPCServices/BoringNotchXPCHelper.xpc" ]]; then
  /usr/bin/codesign \
    --force \
    --sign - \
    --entitlements "$XPC_ENTITLEMENTS" \
    --timestamp=none \
    --generate-entitlement-der \
    "$STAGED_APP/Contents/XPCServices/BoringNotchXPCHelper.xpc"
fi

clear_metadata "$STAGED_APP"

/usr/bin/codesign \
    --force \
    --sign - \
    -o runtime \
    --entitlements "$MAIN_ENTITLEMENTS" \
    --timestamp=none \
    --generate-entitlement-der \
    "$STAGED_APP"

/usr/bin/codesign --verify --deep --strict --verbose=2 "$STAGED_APP"

ditto -c -k --keepParent --norsrc --noextattr --noqtn --noacl "$STAGED_APP" "$DIST/boringNotch.zip"

echo "Packaged staging app verified: $STAGED_APP"
echo "Archive: $DIST/boringNotch.zip"
