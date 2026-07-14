#!/bin/zsh

# Default release metadata. CI and one-off builds may override any value by
# exporting the corresponding variable before invoking a release script.
: "${INKSTONE_APP_NAME:=Inkstone}"
: "${INKSTONE_BUNDLE_IDENTIFIER:=com.inkstone.markdown}"
: "${INKSTONE_VERSION:=1.0.4}"
: "${INKSTONE_BUILD_NUMBER:=5}"
: "${INKSTONE_MINIMUM_MACOS_VERSION:=14.0}"
: "${INKSTONE_CATEGORY:=public.app-category.productivity}"
