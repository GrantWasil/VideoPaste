#!/bin/zsh

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="VideoPaste"
VOLUME_NAME="${VIDEOPASTE_DMG_VOLUME_NAME:-$APP_NAME}"

if (( $# >= 1 )) && [[ -n "$1" ]]; then
  APP_PATH="$1"
else
  "$PROJECT_DIR/scripts/build-app.sh" >/dev/null
  APP_PATH="$PROJECT_DIR/dist/$APP_NAME.app"
fi

if [[ ! -d "$APP_PATH" ]]; then
  echo "App bundle not found: $APP_PATH" >&2
  exit 1
fi

INFO_PLIST="$APP_PATH/Contents/Info.plist"
if [[ ! -f "$INFO_PLIST" ]]; then
  echo "Info.plist not found in app bundle: $INFO_PLIST" >&2
  exit 1
fi

VERSION="${VIDEOPASTE_VERSION:-$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$INFO_PLIST")}"
if [[ -z "$VERSION" ]]; then
  echo "Unable to determine CFBundleShortVersionString from $INFO_PLIST" >&2
  exit 1
fi

DIST_DIR="$PROJECT_DIR/dist"
DMG_PATH="$DIST_DIR/$APP_NAME-$VERSION.dmg"
STAGING_DIR="$(/usr/bin/mktemp -d "/tmp/videopaste-dmg.XXXXXX")"
TEMP_DMG_PATH="$STAGING_DIR/$APP_NAME-$VERSION.tmp.dmg"
DMG_CONTENT_DIR="$STAGING_DIR/content"
STAGED_APP_PATH="$DMG_CONTENT_DIR/$APP_NAME.app"

cleanup() {
  /bin/rm -rf "$STAGING_DIR"
}
trap cleanup EXIT

/bin/mkdir -p "$DMG_CONTENT_DIR" "$DIST_DIR"
/usr/bin/ditto "$APP_PATH" "$STAGED_APP_PATH"
/bin/ln -s /Applications "$DMG_CONTENT_DIR/Applications"

# Optional Developer ID signing hook; skips cleanly when unsigned.
if [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]]; then
  /usr/bin/xattr -cr "$STAGED_APP_PATH"
  if [[ -x "$STAGED_APP_PATH/Contents/MacOS/VideoPasteNativeHost" ]]; then
    /usr/bin/codesign \
      --force \
      --options runtime \
      --timestamp \
      --sign "$DEVELOPER_ID_APPLICATION" \
      "$STAGED_APP_PATH/Contents/MacOS/VideoPasteNativeHost"
  fi
  /usr/bin/codesign \
    --force \
    --deep \
    --options runtime \
    --timestamp \
    --sign "$DEVELOPER_ID_APPLICATION" \
    "$STAGED_APP_PATH"
  /usr/bin/codesign --verify --deep --strict "$STAGED_APP_PATH"
fi

/usr/bin/hdiutil create \
  -volname "$VOLUME_NAME" \
  -srcfolder "$DMG_CONTENT_DIR" \
  -ov \
  -format UDZO \
  "$TEMP_DMG_PATH" >/dev/null

if [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]]; then
  /usr/bin/codesign \
    --force \
    --timestamp \
    --sign "$DEVELOPER_ID_APPLICATION" \
    "$TEMP_DMG_PATH"
fi

# Optional notarization hook; skips cleanly when credentials are not configured.
if [[ -n "${NOTARYTOOL_KEYCHAIN_PROFILE:-}" ]]; then
  /usr/bin/xcrun notarytool submit "$TEMP_DMG_PATH" \
    --keychain-profile "$NOTARYTOOL_KEYCHAIN_PROFILE" \
    --wait
  /usr/bin/xcrun stapler staple "$TEMP_DMG_PATH"
elif [[ -n "${APPLE_ID:-}" && -n "${APPLE_TEAM_ID:-}" && -n "${APPLE_APP_SPECIFIC_PASSWORD:-}" ]]; then
  /usr/bin/xcrun notarytool submit "$TEMP_DMG_PATH" \
    --apple-id "$APPLE_ID" \
    --team-id "$APPLE_TEAM_ID" \
    --password "$APPLE_APP_SPECIFIC_PASSWORD" \
    --wait
  /usr/bin/xcrun stapler staple "$TEMP_DMG_PATH"
fi

/bin/mv -f "$TEMP_DMG_PATH" "$DMG_PATH"
echo "$DMG_PATH"
