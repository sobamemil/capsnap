#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./Scripts/release.sh [options]

Build, sign, package, notarize, and verify a CapSnap release.

Options:
  --version <ver>             CFBundleShortVersionString (default: 1.0)
  --identity <identity>       Developer ID Application signing identity.
                              Auto-detected when omitted.
  --notary-profile <profile>  notarytool keychain profile (default: capsnap-notary)
  --skip-notarize             Skip notarization, stapling, and Gatekeeper checks
  -h, --help                  Show this help message

Environment variables:
  VERSION         CFBundleShortVersionString (default: 1.0)
  SIGN_IDENTITY   Developer ID Application signing identity.
                  Auto-detected when unset.
  NOTARY_PROFILE  notarytool keychain profile (default: capsnap-notary)

Outputs:
  dist/CapSnap.app
  dist/CapSnap-<VERSION>.dmg
EOF
}

VERSION="${VERSION:-1.0}"
SIGN_IDENTITY="${SIGN_IDENTITY:-}"
NOTARY_PROFILE="${NOTARY_PROFILE:-capsnap-notary}"
SKIP_NOTARIZE=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version)
      if [[ $# -lt 2 ]]; then
        echo "Error: --version requires a value." >&2
        exit 1
      fi
      VERSION="$2"
      shift 2
      ;;
    --identity)
      if [[ $# -lt 2 ]]; then
        echo "Error: --identity requires a value." >&2
        exit 1
      fi
      SIGN_IDENTITY="$2"
      shift 2
      ;;
    --notary-profile)
      if [[ $# -lt 2 ]]; then
        echo "Error: --notary-profile requires a value." >&2
        exit 1
      fi
      NOTARY_PROFILE="$2"
      shift 2
      ;;
    --skip-notarize)
      SKIP_NOTARIZE=1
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

if [[ ! "${VERSION}" =~ ^[0-9A-Za-z._-]+$ ]]; then
  echo "Error: Invalid VERSION '${VERSION}'. Use only ASCII letters, digits, dots, underscores, or hyphens." >&2
  exit 1
fi

if [[ -z "${NOTARY_PROFILE}" ]]; then
  echo "Error: NOTARY_PROFILE must not be empty." >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${REPO_ROOT}"

STAGING_DIR=""
cleanup() {
  if [[ -n "${STAGING_DIR:-}" && -d "${STAGING_DIR}" && "${STAGING_DIR}" == "${REPO_ROOT}/dist/.capsnap-release."* ]]; then
    find "${STAGING_DIR}" -depth -delete 2>/dev/null || true
  fi
}
trap cleanup EXIT

resolve_identity() {
  local identities count selected found hash name
  identities="$(security find-identity -v -p codesigning 2>/dev/null | grep '"Developer ID Application: ' || true)"
  count="$(printf '%s\n' "${identities}" | sed '/^$/d' | wc -l | tr -d ' ')"

  if [[ "${count}" -eq 0 ]]; then
    echo "Error: No valid 'Developer ID Application' signing identity found in the keychain." >&2
    exit 1
  fi

  if [[ -z "${SIGN_IDENTITY}" ]]; then
    if [[ "${count}" -gt 1 ]]; then
      echo "Error: Multiple Developer ID Application identities found. Select one with --identity or SIGN_IDENTITY:" >&2
      printf '%s\n' "${identities}" >&2
      exit 1
    fi
    selected="$(printf '%s\n' "${identities}" | grep -oE '[0-9A-F]{40}' | head -n 1 || true)"
    if [[ ! "${selected}" =~ ^[0-9A-F]{40}$ ]]; then
      echo "Error: Failed to extract a 40-character SHA-1 identity hash from the 'Developer ID Application' identity." >&2
      printf '%s\n' "${identities}" >&2
      exit 1
    fi
    SIGN_IDENTITY="${selected}"
    echo "==> Detected signing identity: ${SIGN_IDENTITY}"
    return
  fi

  found=0
  while IFS= read -r line; do
    [[ -z "${line}" ]] && continue
    hash="$(printf '%s\n' "${line}" | awk '{print $2}')"
    name="$(printf '%s\n' "${line}" | sed -E 's/^[^"]*"(.*)"[[:space:]]*$/\1/')"
    if [[ "${SIGN_IDENTITY}" == "${hash}" || "${SIGN_IDENTITY}" == "${name}" ]]; then
      found=1
      break
    fi
  done <<< "${identities}"

  if [[ "${found}" -ne 1 ]]; then
    echo "Error: '${SIGN_IDENTITY}' is not a valid 'Developer ID Application' signing identity in the keychain." >&2
    printf '%s\n' "${identities}" >&2
    exit 1
  fi
}

resolve_identity

if [[ ! -x "${SCRIPT_DIR}/bundle.sh" ]]; then
  echo "Error: ${SCRIPT_DIR}/bundle.sh is not executable." >&2
  exit 1
fi

if [[ -L "dist" ]]; then
  echo "Error: dist is a symbolic link. Refusing to use it." >&2
  exit 1
fi

echo "==> Building signed ${VERSION} bundle..."
VERSION="${VERSION}" SIGN_IDENTITY="${SIGN_IDENTITY}" "${SCRIPT_DIR}/bundle.sh"

echo "==> Verifying app signature..."
codesign --verify --deep --strict --verbose=2 dist/CapSnap.app

DMG_PATH="dist/CapSnap-${VERSION}.dmg"

STAGING_DIR="$(mktemp -d "${REPO_ROOT}/dist/.capsnap-release.XXXXXX")"
echo "==> Staging DMG contents..."
ditto dist/CapSnap.app "${STAGING_DIR}/CapSnap.app"
ln -s /Applications "${STAGING_DIR}/Applications"

rm -f "${DMG_PATH}"
echo "==> Creating ${DMG_PATH}..."
hdiutil create -volname "CapSnap" -srcfolder "${STAGING_DIR}" -ov -format UDZO "${DMG_PATH}"

echo "==> Signing ${DMG_PATH}..."
codesign --force --timestamp --sign "${SIGN_IDENTITY}" "${DMG_PATH}"
codesign --verify --verbose=2 "${DMG_PATH}"

if [[ "${SKIP_NOTARIZE}" -eq 1 ]]; then
  echo "==> Skipping notarization, stapling, and Gatekeeper checks (--skip-notarize)."
else
  echo "==> Submitting ${DMG_PATH} for notarization..."
  xcrun notarytool submit "${DMG_PATH}" --keychain-profile "${NOTARY_PROFILE}" --wait

  echo "==> Stapling ${DMG_PATH}..."
  xcrun stapler staple "${DMG_PATH}"
  xcrun stapler validate "${DMG_PATH}"

  echo "==> Stapling dist/CapSnap.app..."
  xcrun stapler staple dist/CapSnap.app
  xcrun stapler validate dist/CapSnap.app

  echo "==> Verifying Gatekeeper acceptance..."
  spctl -a -vvv -t exec dist/CapSnap.app
  spctl -a -vvv -t open --context context:primary-signature "${DMG_PATH}"
fi

echo "==> Release artifacts:"
echo "    ${DMG_PATH}"
echo "    dist/CapSnap.app"

echo "==> SHA-256 checksum:"
shasum -a 256 "${DMG_PATH}"
