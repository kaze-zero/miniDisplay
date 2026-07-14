#!/bin/bash
# Build MiniDisplay and assemble a self-signed .app bundle (no Xcode required).
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="MiniDisplay"
CONFIG="release"
BUILD_DIR=".build/${CONFIG}"
APP_BUNDLE="${APP_NAME}.app"

echo "==> swift build -c ${CONFIG}"
swift build -c "${CONFIG}"

echo "==> assembling ${APP_BUNDLE}"
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"

cp "${BUILD_DIR}/${APP_NAME}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "Resources/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"

echo "==> ad-hoc code signing"
codesign --force --deep --sign - "${APP_BUNDLE}"
codesign -dv "${APP_BUNDLE}" 2>&1 | head -3 || true

echo "==> done: $(pwd)/${APP_BUNDLE}"
echo "    run with: open ${APP_BUNDLE}    (or ./${APP_BUNDLE}/Contents/MacOS/${APP_NAME} for logs)"
