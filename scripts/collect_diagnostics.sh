#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
source "$ROOT_DIR/scripts/release_config.sh"

APP_PATH="${1:-$ROOT_DIR/build/$INKSTONE_APP_NAME.app}"
OUTPUT_DIR="${2:-$ROOT_DIR/build/diagnostics}"
TIMESTAMP="$(date -u '+%Y%m%dT%H%M%SZ')"
REPORT_DIR="$OUTPUT_DIR/$INKSTONE_APP_NAME-diagnostics-$TIMESTAMP"
REPORT_PATH="$REPORT_DIR/report.txt"
ARCHIVE_PATH="$OUTPUT_DIR/$INKSTONE_APP_NAME-diagnostics-$TIMESTAMP.zip"

mkdir -p "$REPORT_DIR"

{
  echo "$INKSTONE_APP_NAME diagnostics"
  echo "Generated (UTC): $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  echo
  echo "System"
  sw_vers
  echo "Architecture: $(uname -m)"
  echo "Locale: ${LANG:-unknown}"
  echo
  echo "Application"
  if [[ -d "$APP_PATH" ]]; then
    INFO_PLIST="$APP_PATH/Contents/Info.plist"
    echo "Version: $(plutil -extract CFBundleShortVersionString raw "$INFO_PLIST")"
    echo "Build: $(plutil -extract CFBundleVersion raw "$INFO_PLIST")"
    echo "Bundle identifier: $(plutil -extract CFBundleIdentifier raw "$INFO_PLIST")"
    echo "Minimum macOS: $(plutil -extract LSMinimumSystemVersion raw "$INFO_PLIST")"
    echo "Executable architecture: $(lipo -archs "$APP_PATH/Contents/MacOS/$INKSTONE_APP_NAME")"
    echo
    echo "Code signature"
    codesign -dv --verbose=2 "$APP_PATH" 2>&1 || true
    codesign --verify --deep --strict --verbose=2 "$APP_PATH" 2>&1 || true
    echo
    echo "Gatekeeper assessment"
    spctl --assess --type execute --verbose=2 "$APP_PATH" 2>&1 || true
  else
    echo "App bundle not found. Pass its path as the first argument."
  fi
} > "$REPORT_PATH"

ditto -c -k --sequesterRsrc --keepParent "$REPORT_DIR" "$ARCHIVE_PATH"

echo "Created privacy-safe diagnostics archive: $ARCHIVE_PATH"
echo "It contains system/release/signature metadata, not document contents or paths."
