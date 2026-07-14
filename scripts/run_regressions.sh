#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
SDKROOT="${INKSTONE_SDKROOT:-/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk}"

if [[ ! -d "$SDKROOT" ]]; then
  echo "Compatible SDK not found: $SDKROOT" >&2
  echo "Set INKSTONE_SDKROOT to an installed macOS SDK path." >&2
  exit 2
fi

if ! command -v swiftc >/dev/null 2>&1; then
  echo "Required command not found: swiftc" >&2
  exit 2
fi

BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/inkstone-regressions.XXXXXX")"
MODULE_CACHE="$BUILD_DIR/module-cache"
mkdir -p "$MODULE_CACHE"

cleanup() {
  if [[ "${INKSTONE_KEEP_REGRESSION_BUILD:-0}" == "1" ]]; then
    echo "Kept regression build directory: $BUILD_DIR"
  else
    rm -rf "$BUILD_DIR"
  fi
}
trap cleanup EXIT INT TERM

compile_and_run() {
  local name="$1"
  shift
  local executable="$BUILD_DIR/$name"

  echo "==> $name"
  SDKROOT="$SDKROOT" swiftc \
    -sdk "$SDKROOT" \
    -module-cache-path "$MODULE_CACHE" \
    -parse-as-library \
    -swift-version 5 \
    -framework AppKit \
    -framework WebKit \
    "$@" \
    -o "$executable"
  "$executable"
}

core_sources=(
  "$ROOT_DIR/Sources/Inkstone/Models/EditorPreferences.swift"
  "$ROOT_DIR/Sources/Inkstone/Models/MarkdownDocument.swift"
  "$ROOT_DIR/Sources/Inkstone/Models/WorkspaceModel.swift"
  "$ROOT_DIR/Sources/Inkstone/Services/DocumentSafetyService.swift"
  "$ROOT_DIR/Sources/Inkstone/Services/MarkdownRenderer.swift"
  "$ROOT_DIR/Sources/Inkstone/Services/PDFExporter.swift"
  "$ROOT_DIR/Sources/Inkstone/Services/WorkspaceIndexService.swift"
)

echo "Regression note: NSFileCoordinator checks require normal local filesystem access."
echo "If a managed sandbox blocks a coordinated read/write, rerun this same script outside that sandbox."

compile_and_run \
  document-safety \
  "$ROOT_DIR/Sources/Inkstone/Services/DocumentSafetyService.swift" \
  "$ROOT_DIR/Tests/DocumentSafetyServiceRegression.swift"

compile_and_run \
  new-document-persistence \
  "${core_sources[@]}" \
  "$ROOT_DIR/Tests/NewDocumentPersistenceRegression.swift"

compile_and_run \
  workspace-scalability \
  "${core_sources[@]}" \
  "$ROOT_DIR/Tests/WorkspaceScalabilityRegression.swift"

compile_and_run \
  release-readiness \
  "$ROOT_DIR/Sources/Inkstone/Services/ReleaseReadiness.swift" \
  "$ROOT_DIR/scripts/release_readiness_regression.swift"

compile_and_run \
  renderer \
  "$ROOT_DIR/Sources/Inkstone/Services/MarkdownRenderer.swift" \
  "$ROOT_DIR/scripts/renderer_smoke.swift"

compile_and_run \
  ime \
  "$ROOT_DIR/Sources/Inkstone/Models/EditorPreferences.swift" \
  "$ROOT_DIR/Sources/Inkstone/Models/MarkdownDocument.swift" \
  "$ROOT_DIR/Sources/Inkstone/Models/MarkdownScrollSync.swift" \
  "$ROOT_DIR/Sources/Inkstone/Editor/SyntaxHighlighter.swift" \
  "$ROOT_DIR/Sources/Inkstone/Editor/MarkdownTextView.swift" \
  "$ROOT_DIR/scripts/ime_regression.swift"

compile_and_run \
  workspace \
  "${core_sources[@]}" \
  "$ROOT_DIR/scripts/workspace_regression.swift"

echo "All Inkstone regressions passed."
