#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./Scripts/bundle.sh [--debug] [--zip] [--help]

Build CapSnap and assemble dist/CapSnap.app.

Options:
  --debug     Build using the debug configuration instead of release
  --zip       Package dist/CapSnap.app into dist/CapSnap-<VERSION>.zip
  -h, --help  Show this help message

Environment variables:
  VERSION        CFBundleShortVersionString (default: 0.1.0)
  BUILD_NUMBER   CFBundleVersion (default: 1)
  SIGN_IDENTITY  Code signing identity for hardened runtime signing.
                 Falls back to ad-hoc signing (-) when unset.
EOF
}

BUILD_CONFIG="release"
CREATE_ZIP=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --debug)
      BUILD_CONFIG="debug"
      shift
      ;;
    --zip)
      CREATE_ZIP=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: Unknown option '$1'" >&2
      usage >&2
      exit 1
      ;;
  esac
done

VERSION="${VERSION:-0.1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
SIGN_IDENTITY="${SIGN_IDENTITY:-}"

if [[ ! "${VERSION}" =~ ^[0-9A-Za-z._-]+$ ]]; then
  echo "Error: Invalid VERSION '${VERSION}'. Use only ASCII letters, digits, dots, underscores, or hyphens." >&2
  exit 1
fi

if [[ ! "${BUILD_NUMBER}" =~ ^[0-9A-Za-z._-]+$ ]]; then
  echo "Error: Invalid BUILD_NUMBER '${BUILD_NUMBER}'. Use only ASCII letters, digits, dots, underscores, or hyphens." >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${REPO_ROOT}"

if [[ ! -f "Package.swift" ]]; then
  echo "Error: Package.swift not found in ${REPO_ROOT}" >&2
  exit 1
fi

if [[ -L "dist" ]]; then
  echo "Error: dist is a symbolic link. Refusing to use it." >&2
  exit 1
fi

if [[ -L "dist/CapSnap.app" ]]; then
  echo "Error: dist/CapSnap.app is a symbolic link. Refusing to replace it." >&2
  exit 1
fi

echo "==> Building CapSnap (${BUILD_CONFIG})..."
swift build -c "${BUILD_CONFIG}" --product CapSnap

BIN_DIR="$(swift build -c "${BUILD_CONFIG}" --show-bin-path)"
BIN_PATH="${BIN_DIR}/CapSnap"

if [[ ! -x "${BIN_PATH}" ]]; then
  echo "Error: Built executable not found at ${BIN_PATH}" >&2
  exit 1
fi

mkdir -p dist

STAGING_DIR="$(mktemp -d "${REPO_ROOT}/dist/.capsnap-bundle.XXXXXX")"
STAGING_APP="${STAGING_DIR}/CapSnap.app"

cleanup() {
  if [[ -n "${STAGING_DIR:-}" && -d "${STAGING_DIR}" && "${STAGING_DIR}" == "${REPO_ROOT}/dist/.capsnap-bundle."* ]]; then
    find "${STAGING_DIR}" -depth -delete 2>/dev/null || true
  fi
}
trap cleanup EXIT

echo "==> Assembling CapSnap.app in staging directory..."
mkdir -p "${STAGING_APP}/Contents/MacOS"
install -m 755 "${BIN_PATH}" "${STAGING_APP}/Contents/MacOS/CapSnap"

ICON_PLIST_ENTRY=""
if [[ -f "Assets/AppIcon.icns" ]]; then
  mkdir -p "${STAGING_APP}/Contents/Resources"
  install -m 644 "Assets/AppIcon.icns" "${STAGING_APP}/Contents/Resources/AppIcon.icns"
  ICON_PLIST_ENTRY='    <key>CFBundleIconFile</key>
    <string>AppIcon</string>'
fi

cat > "${STAGING_APP}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ko</string>
    <key>CFBundleDisplayName</key>
    <string>CapSnap</string>
    <key>CFBundleExecutable</key>
    <string>CapSnap</string>
    <key>CFBundleIdentifier</key>
    <string>app.sobalabs.capsnap</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>CapSnap</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright (c) 2026 sobamemil</string>
${ICON_PLIST_ENTRY}
</dict>
</plist>
EOF

plutil -lint "${STAGING_APP}/Contents/Info.plist" >/dev/null

if [[ -n "$SIGN_IDENTITY" ]]; then
  echo "==> Applying Developer ID signature..."
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "${STAGING_APP}"
else
  echo "==> Applying ad-hoc signature..."
  codesign --force --deep --sign - "${STAGING_APP}"
fi

codesign --verify --strict "${STAGING_APP}"

if ! swift -e 'import Foundation; _ = try FileManager.default.replaceItemAt(URL(fileURLWithPath: CommandLine.arguments[1]), withItemAt: URL(fileURLWithPath: CommandLine.arguments[2]))' "${REPO_ROOT}/dist/CapSnap.app" "${STAGING_APP}"; then
  echo "Error: Failed to atomically replace dist/CapSnap.app" >&2
  exit 1
fi

echo "==> Bundle ready: dist/CapSnap.app"

if [[ "${CREATE_ZIP}" -eq 1 ]]; then
  ZIP_PATH="dist/CapSnap-${VERSION}.zip"
  rm -f "${ZIP_PATH}"
  echo "==> Packaging ${ZIP_PATH}..."
  ditto -c -k --sequesterRsrc --keepParent dist/CapSnap.app "${ZIP_PATH}"
  echo "==> Archive ready: ${ZIP_PATH}"
fi
