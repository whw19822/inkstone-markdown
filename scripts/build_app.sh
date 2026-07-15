#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
APP_NAME="Inkstone"
BUILD_DIR="$ROOT_DIR/build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"

export CLANG_MODULE_CACHE_PATH="$ROOT_DIR/.build/clang-module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$ROOT_DIR/.build/swiftpm-module-cache"
if [[ -n "${INKSTONE_SDKROOT:-}" ]]; then
  export SDKROOT="$INKSTONE_SDKROOT"
fi

cd "$ROOT_DIR"
swift build -c release --disable-sandbox --build-system native

rm -rf "$APP_DIR"
mkdir -p "$CONTENTS_DIR/MacOS" "$CONTENTS_DIR/Resources"
cp "$ROOT_DIR/.build/release/$APP_NAME" "$CONTENTS_DIR/MacOS/$APP_NAME"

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
plutil -insert CFBundleIdentifier -string "com.inkstone.markdown" "$CONTENTS_DIR/Info.plist"
plutil -insert CFBundleVersion -string "6" "$CONTENTS_DIR/Info.plist"
plutil -insert CFBundleShortVersionString -string "1.1.0" "$CONTENTS_DIR/Info.plist"
plutil -insert CFBundlePackageType -string "APPL" "$CONTENTS_DIR/Info.plist"
plutil -insert CFBundleIconFile -string "AppIcon" "$CONTENTS_DIR/Info.plist"
plutil -insert LSMinimumSystemVersion -string "14.0" "$CONTENTS_DIR/Info.plist"
plutil -insert NSHighResolutionCapable -bool true "$CONTENTS_DIR/Info.plist"
plutil -insert NSSupportsAutomaticGraphicsSwitching -bool true "$CONTENTS_DIR/Info.plist"
plutil -insert CFBundleDocumentTypes -json '[{"CFBundleTypeName":"Markdown Document","CFBundleTypeRole":"Editor","LSHandlerRank":"Alternate","LSItemContentTypes":["net.daringfireball.markdown","public.plain-text"]}]' "$CONTENTS_DIR/Info.plist"

codesign --force --deep --sign - "$APP_DIR"
echo "Built $APP_DIR"
