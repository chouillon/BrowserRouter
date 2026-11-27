#!/bin/bash
# Builds Browser Picker and installs it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Browser Picker.app"
BUILD_APP="build/${APP_NAME}"
INSTALL_DIR="${HOME}/Applications"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

echo "-> Compiling..."
rm -rf build
mkdir -p "${BUILD_APP}/Contents/MacOS" "${BUILD_APP}/Contents/Resources"
swiftc -O -swift-version 5 -target arm64-apple-macos13.0 \
  -framework AppKit -framework SwiftUI \
  Sources/*.swift -o "${BUILD_APP}/Contents/MacOS/BrowserPicker"
cp Info.plist "${BUILD_APP}/Contents/Info.plist"

echo "-> Signing (ad-hoc)..."
codesign --force --sign - "${BUILD_APP}"

echo "-> Installing to ${INSTALL_DIR}..."
pkill -x BrowserPicker 2>/dev/null || true
mkdir -p "${INSTALL_DIR}"
rm -rf "${INSTALL_DIR}/${APP_NAME}"
cp -R "${BUILD_APP}" "${INSTALL_DIR}/"
"${LSREGISTER}" -f "${INSTALL_DIR}/${APP_NAME}"

echo "-> Launching..."
open "${INSTALL_DIR}/${APP_NAME}"

echo "Installed: ${INSTALL_DIR}/${APP_NAME}"
