#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="ZeRwN"
BUILD_CONFIG="${1:-release}"
APP_BUNDLE="${ROOT_DIR}/dist/${APP_NAME}.app"

cd "${ROOT_DIR}"

echo "Building ${APP_NAME} (${BUILD_CONFIG})..."
SDK_ARGS=()
# Command Line Tools on macOS 27 ships without SwiftUIMacros; fall back to MacOSX26.5.sdk when present
if [[ "$(xcode-select -p 2>/dev/null)" == "/Library/Developer/CommandLineTools" && -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
  SDK_ARGS=(--sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk)
fi
swift build -c "${BUILD_CONFIG}" "${SDK_ARGS[@]}"

BIN_PATH="${ROOT_DIR}/.build/${BUILD_CONFIG}/${APP_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
  echo "ERROR: Built binary not found at ${BIN_PATH}"
  exit 1
fi

echo "Assembling app bundle at ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "${ROOT_DIR}/Resources/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
printf "APPL????" > "${APP_BUNDLE}/Contents/PkgInfo"

# Generate a simple iconset if Swift/AppKit can render a quick PNG icon (optional)
echo "Signing app bundle (ad-hoc)..."
codesign --force --deep --sign - "${APP_BUNDLE}"

echo "Done! Launch with: open \"${APP_BUNDLE}\""
