#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
source "$ROOT_DIR/scripts/release_config.sh"

DIST_DIR="${INKSTONE_DIST_DIR:-$ROOT_DIR/dist}"
APP_DIR="$ROOT_DIR/build/$INKSTONE_APP_NAME.app"
DMG_BASENAME="$INKSTONE_APP_NAME-$INKSTONE_VERSION"
DMG_PATH="$DIST_DIR/$DMG_BASENAME.dmg"
MANIFEST_PATH="$DIST_DIR/$DMG_BASENAME.release.json"
SIGNING_IDENTITY="${INKSTONE_SIGNING_IDENTITY:--}"
NOTARY_PROFILE="${INKSTONE_NOTARY_PROFILE:-}"
REQUIRE_CLEAN="${INKSTONE_REQUIRE_CLEAN:-1}"

for command in swift codesign git hdiutil plutil shasum ditto lipo stat awk; do
  if ! command -v "$command" >/dev/null 2>&1; then
    echo "Required command not found: $command" >&2
    exit 2
  fi
done

if [[ "$REQUIRE_CLEAN" == "1" ]] && [[ -n "$(git -C "$ROOT_DIR" status --porcelain)" ]]; then
  echo "Refusing to create an official release from a dirty working tree." >&2
  echo "Commit/stash changes, or use INKSTONE_REQUIRE_CLEAN=0 for a local rehearsal." >&2
  exit 2
fi

if [[ -n "$NOTARY_PROFILE" && "$SIGNING_IDENTITY" == "-" ]]; then
  echo "Notarization requires INKSTONE_SIGNING_IDENTITY to be a Developer ID Application identity." >&2
  exit 2
fi

if [[ -n "$NOTARY_PROFILE" ]]; then
  for command in xcrun spctl; do
    if ! command -v "$command" >/dev/null 2>&1; then
      echo "Required notarization command not found: $command" >&2
      exit 2
    fi
  done
fi

mkdir -p "$DIST_DIR" "$ROOT_DIR/build"
rm -f "$DMG_PATH" "$DMG_PATH.sha256" "$MANIFEST_PATH"

"$ROOT_DIR/scripts/build_app.sh"

STAGING_DIR="$(mktemp -d "$ROOT_DIR/build/release-stage.XXXXXX")"
cleanup() {
  rm -rf "$STAGING_DIR"
}
trap cleanup EXIT INT TERM

ditto "$APP_DIR" "$STAGING_DIR/$INKSTONE_APP_NAME.app"
ln -s /Applications "$STAGING_DIR/Applications"

hdiutil create \
  -volname "$INKSTONE_APP_NAME $INKSTONE_VERSION" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

if [[ "$SIGNING_IDENTITY" != "-" ]]; then
  codesign --force --timestamp --sign "$SIGNING_IDENTITY" "$DMG_PATH"
  codesign --verify --verbose=2 "$DMG_PATH"
fi

if [[ -n "$NOTARY_PROFILE" ]]; then
  xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG_PATH"
  xcrun stapler validate "$DMG_PATH"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG_PATH"
else
  echo "Notarization skipped. Set INKSTONE_NOTARY_PROFILE for an official release."
fi

hdiutil verify "$DMG_PATH"

ARCHITECTURE="$(lipo -archs "$APP_DIR/Contents/MacOS/$INKSTONE_APP_NAME")"
SHA256="$(shasum -a 256 "$DMG_PATH" | awk '{print $1}')"
FILE_SIZE="$(stat -f '%z' "$DMG_PATH")"
PUBLISHED_AT="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"

(
  cd "$DIST_DIR"
  shasum -a 256 "$DMG_BASENAME.dmg" > "$DMG_BASENAME.dmg.sha256"
)

plutil -create xml1 "$MANIFEST_PATH"
plutil -insert schemaVersion -integer 1 "$MANIFEST_PATH"
plutil -insert version -string "$INKSTONE_VERSION" "$MANIFEST_PATH"
plutil -insert build -integer "$INKSTONE_BUILD_NUMBER" "$MANIFEST_PATH"
plutil -insert minimumSystemVersion -string "$INKSTONE_MINIMUM_MACOS_VERSION" "$MANIFEST_PATH"
plutil -insert publishedAt -string "$PUBLISHED_AT" "$MANIFEST_PATH"
plutil -insert artifact -dictionary "$MANIFEST_PATH"
plutil -insert artifact.fileName -string "$DMG_BASENAME.dmg" "$MANIFEST_PATH"
plutil -insert artifact.sha256 -string "$SHA256" "$MANIFEST_PATH"
plutil -insert artifact.byteCount -integer "$FILE_SIZE" "$MANIFEST_PATH"
plutil -insert artifact.architecture -string "$ARCHITECTURE" "$MANIFEST_PATH"
plutil -convert json -r "$MANIFEST_PATH"

echo "Release artifacts:"
echo "  $DMG_PATH"
echo "  $DMG_PATH.sha256"
echo "  $MANIFEST_PATH"
