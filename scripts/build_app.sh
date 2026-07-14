#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
source "$ROOT_DIR/scripts/release_config.sh"

APP_NAME="$INKSTONE_APP_NAME"
BUILD_DIR="$ROOT_DIR/build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
CONFIGURATION="${INKSTONE_CONFIGURATION:-release}"
SIGNING_IDENTITY="${INKSTONE_SIGNING_IDENTITY:--}"

if [[ "$CONFIGURATION" != "debug" && "$CONFIGURATION" != "release" ]]; then
  echo "INKSTONE_CONFIGURATION must be 'debug' or 'release'." >&2
  exit 2
fi

if [[ ! "$INKSTONE_VERSION" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]]; then
  echo "INKSTONE_VERSION must be a release version such as 1.2.3." >&2
  exit 2
fi

if [[ ! "$INKSTONE_BUILD_NUMBER" =~ '^[1-9][0-9]*$' ]]; then
  echo "INKSTONE_BUILD_NUMBER must be a positive integer." >&2
  exit 2
fi

export CLANG_MODULE_CACHE_PATH="$ROOT_DIR/.build/clang-module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$ROOT_DIR/.build/swiftpm-module-cache"
if [[ -n "${INKSTONE_SDKROOT:-}" ]]; then
  export SDKROOT="$INKSTONE_SDKROOT"
fi

cd "$ROOT_DIR"
swift build -c "$CONFIGURATION" --disable-sandbox --build-system native
BIN_DIR="$(swift build -c "$CONFIGURATION" --show-bin-path)"

rm -rf "$APP_DIR"
mkdir -p "$CONTENTS_DIR/MacOS" "$CONTENTS_DIR/Resources"
cp "$BIN_DIR/$APP_NAME" "$CONTENTS_DIR/MacOS/$APP_NAME"

ICON_SOURCE="$ROOT_DIR/Resources/AppIcon.png"
if [[ -f "$ICON_SOURCE" ]]; then
  ICONSET="$ROOT_DIR/.build/AppIcon.iconset"
  rm -rf "$ICONSET"
  mkdir -p "$ICONSET"
  sips -z 16 16 "$ICON_SOURCE" --out "$ICONSET/icon_16x16.png" >/dev/null
  sips -z 32 32 "$ICON_SOURCE" --out "$ICONSET/icon_16x16@2x.png" >/dev/null
  sips -z 32 32 "$ICON_SOURCE" --out "$ICONSET/icon_32x32.png" >/dev/null
  sips -z 64 64 "$ICON_SOURCE" --out "$ICONSET/icon_32x32@2x.png" >/dev/null
  sips -z 128 128 "$ICON_SOURCE" --out "$ICONSET/icon_128x128.png" >/dev/null
  sips -z 256 256 "$ICON_SOURCE" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
  sips -z 256 256 "$ICON_SOURCE" --out "$ICONSET/icon_256x256.png" >/dev/null
  sips -z 512 512 "$ICON_SOURCE" --out "$ICONSET/icon_256x256@2x.png" >/dev/null
  sips -z 512 512 "$ICON_SOURCE" --out "$ICONSET/icon_512x512.png" >/dev/null
  sips -z 1024 1024 "$ICON_SOURCE" --out "$ICONSET/icon_512x512@2x.png" >/dev/null
  python3 "$ROOT_DIR/scripts/make_icns.py" "$ICONSET" "$CONTENTS_DIR/Resources/AppIcon.icns"
fi

plutil -create xml1 "$CONTENTS_DIR/Info.plist"
plutil -insert CFBundleName -string "$APP_NAME" "$CONTENTS_DIR/Info.plist"
plutil -insert CFBundleDisplayName -string "$APP_NAME" "$CONTENTS_DIR/Info.plist"
plutil -insert CFBundleExecutable -string "$APP_NAME" "$CONTENTS_DIR/Info.plist"
plutil -insert CFBundleIdentifier -string "$INKSTONE_BUNDLE_IDENTIFIER" "$CONTENTS_DIR/Info.plist"
plutil -insert CFBundleVersion -string "$INKSTONE_BUILD_NUMBER" "$CONTENTS_DIR/Info.plist"
plutil -insert CFBundleShortVersionString -string "$INKSTONE_VERSION" "$CONTENTS_DIR/Info.plist"
plutil -insert CFBundlePackageType -string "APPL" "$CONTENTS_DIR/Info.plist"
plutil -insert CFBundleInfoDictionaryVersion -string "6.0" "$CONTENTS_DIR/Info.plist"
plutil -insert CFBundleDevelopmentRegion -string "en" "$CONTENTS_DIR/Info.plist"
plutil -insert CFBundleIconFile -string "AppIcon" "$CONTENTS_DIR/Info.plist"
plutil -insert LSMinimumSystemVersion -string "$INKSTONE_MINIMUM_MACOS_VERSION" "$CONTENTS_DIR/Info.plist"
plutil -insert LSApplicationCategoryType -string "$INKSTONE_CATEGORY" "$CONTENTS_DIR/Info.plist"
plutil -insert NSHighResolutionCapable -bool true "$CONTENTS_DIR/Info.plist"
plutil -insert NSSupportsAutomaticGraphicsSwitching -bool true "$CONTENTS_DIR/Info.plist"
plutil -insert CFBundleDocumentTypes -json '[{"CFBundleTypeName":"Markdown Document","CFBundleTypeRole":"Editor","LSHandlerRank":"Alternate","LSItemContentTypes":["net.daringfireball.markdown","public.plain-text"]}]' "$CONTENTS_DIR/Info.plist"

codesign_args=(--force --sign "$SIGNING_IDENTITY")
if [[ "$SIGNING_IDENTITY" != "-" ]]; then
  codesign_args+=(--options runtime --timestamp)
fi
if [[ -n "${INKSTONE_ENTITLEMENTS:-}" ]]; then
  if [[ ! -f "$INKSTONE_ENTITLEMENTS" ]]; then
    echo "INKSTONE_ENTITLEMENTS does not exist: $INKSTONE_ENTITLEMENTS" >&2
    exit 2
  fi
  codesign_args+=(--entitlements "$INKSTONE_ENTITLEMENTS")
fi

codesign "${codesign_args[@]}" "$APP_DIR"
codesign --verify --deep --strict --verbose=2 "$APP_DIR"

echo "Built $APP_DIR"
echo "Version: $INKSTONE_VERSION ($INKSTONE_BUILD_NUMBER)"
if [[ "$SIGNING_IDENTITY" == "-" ]]; then
  echo "Signature: ad hoc (local use only)"
else
  echo "Signature: $SIGNING_IDENTITY"
fi
