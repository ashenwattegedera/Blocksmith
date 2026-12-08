#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="1.0.0"
BUILD_NUMBER="1"
OUTPUT_DIR="build/release"
UNIVERSAL=0
SKIP_TESTS=0

usage() {
    cat <<'EOF'
Usage: scripts/package_release.sh [options]

Options:
  --version <semver>      Marketing version to embed (default: 1.0.0)
  --build-number <int>    Build number / CFBundleVersion (default: 1)
  --output-dir <dir>      Output directory for .app, .dmg, .zip, SHA256SUMS.txt (default: build/release)
  --universal             Build universal binary (arm64 + x86_64) instead of arm64-only
  --skip-tests            Skip running swift test and xcodebuild test before packaging
  -h, --help              Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --version)
            VERSION="${2:?Missing value for --version}"
            shift 2
            ;;
        --build-number)
            BUILD_NUMBER="${2:?Missing value for --build-number}"
            shift 2
            ;;
        --output-dir)
            OUTPUT_DIR="${2:?Missing value for --output-dir}"
            shift 2
            ;;
        --universal)
            UNIVERSAL=1
            shift
            ;;
        --skip-tests)
            SKIP_TESTS=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown argument: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

echo "==> Validating Info.plist and entitlements..."
plutil -lint BlocksmithApp/Info.plist
plutil -lint BlocksmithApp/Blocksmith.entitlements

if [[ "$SKIP_TESTS" -eq 0 ]]; then
    echo "==> Running BlocksmithCore tests..."
    swift test --package-path BlocksmithCore

    echo "==> Running Blocksmith macOS app tests..."
    xcodebuild clean test \
        -project Blocksmith.xcodeproj \
        -scheme Blocksmith \
        -destination 'platform=macOS,arch=arm64'
fi

STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/blocksmith-release.XXXXXX")"
cleanup() {
    rm -rf "$STAGING_DIR"
}
trap cleanup EXIT

mkdir -p "$OUTPUT_DIR"
ABS_OUTPUT_DIR="$(cd "$OUTPUT_DIR" && pwd)"

if [[ "$UNIVERSAL" -eq 1 ]]; then
    ARCH_LABEL="universal"
    DESTINATION="generic/platform=macOS"
else
    ARCH_LABEL="arm64"
    DESTINATION="platform=macOS,arch=arm64"
fi

XCODE_EXTRA_ARGS=(
    "MARKETING_VERSION=$VERSION"
    "CURRENT_PROJECT_VERSION=$BUILD_NUMBER"
)

if [[ "$UNIVERSAL" -eq 1 ]]; then
    XCODE_EXTRA_ARGS+=("ARCHS=arm64 x86_64" "ONLY_ACTIVE_ARCH=NO")
fi

if [[ -n "${BLOCKSMITH_MICROSOFT_CLIENT_ID:-}" ]]; then
    XCODE_EXTRA_ARGS+=("BLOCKSMITH_MICROSOFT_CLIENT_ID=$BLOCKSMITH_MICROSOFT_CLIENT_ID")
fi
if [[ -n "${BLOCKSMITH_CURSEFORGE_API_KEY:-}" ]]; then
    XCODE_EXTRA_ARGS+=("BLOCKSMITH_CURSEFORGE_API_KEY=$BLOCKSMITH_CURSEFORGE_API_KEY")
fi

echo "==> Building Release app ($ARCH_LABEL, v$VERSION ($BUILD_NUMBER))..."
xcodebuild clean build \
    -project Blocksmith.xcodeproj \
    -scheme Blocksmith \
    -configuration Release \
    -destination "$DESTINATION" \
    -derivedDataPath "$STAGING_DIR/DerivedData" \
    "${XCODE_EXTRA_ARGS[@]}"

BUILT_APP="$STAGING_DIR/DerivedData/Build/Products/Release/Blocksmith.app"
if [[ ! -d "$BUILT_APP" ]]; then
    echo "Error: Built application not found at $BUILT_APP" >&2
    exit 1
fi

OUTPUT_APP="$ABS_OUTPUT_DIR/Blocksmith.app"
rm -rf "$OUTPUT_APP"
ditto "$BUILT_APP" "$OUTPUT_APP"

echo "==> Verifying bundled OAuth & version metadata..."
CLIENT_ID_CHECK="$(/usr/libexec/PlistBuddy -c "Print :BlocksmithMicrosoftClientID" "$OUTPUT_APP/Contents/Info.plist" 2>/dev/null || true)"
if [[ -z "$CLIENT_ID_CHECK" ]]; then
    echo "Error: BlocksmithMicrosoftClientID is missing or empty in $OUTPUT_APP/Contents/Info.plist" >&2
    exit 1
fi

if [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]]; then
    echo "==> Signing with Developer ID: $DEVELOPER_ID_APPLICATION"
    codesign --force --deep --options runtime --timestamp \
        --entitlements BlocksmithApp/Blocksmith.entitlements \
        --sign "$DEVELOPER_ID_APPLICATION" \
        "$OUTPUT_APP"
else
    echo "==> Signing ad-hoc (set DEVELOPER_ID_APPLICATION for distribution signing)"
    codesign --force --deep \
        --sign - \
        --entitlements BlocksmithApp/Blocksmith.entitlements \
        "$OUTPUT_APP"
fi

echo "==> Verifying code signature..."
codesign --verify --deep --strict --verbose=2 "$OUTPUT_APP"

ZIP_NAME="Blocksmith-${VERSION}-macos-${ARCH_LABEL}.zip"
DMG_NAME="Blocksmith-${VERSION}-macos-${ARCH_LABEL}.dmg"
ZIP_PATH="$ABS_OUTPUT_DIR/$ZIP_NAME"
DMG_PATH="$ABS_OUTPUT_DIR/$DMG_NAME"

rm -f "$ZIP_PATH" "$DMG_PATH"

echo "==> Creating ZIP archive: $ZIP_NAME"
ditto -c -k --sequesterRsrc --keepParent "$OUTPUT_APP" "$ZIP_PATH"

echo "==> Creating DMG image: $DMG_NAME"
DMG_STAGE="$STAGING_DIR/dmg-root"
mkdir -p "$DMG_STAGE"
ditto "$OUTPUT_APP" "$DMG_STAGE/Blocksmith.app"
ln -s /Applications "$DMG_STAGE/Applications"

hdiutil create \
    -volname "Blocksmith $VERSION" \
    -srcfolder "$DMG_STAGE" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

CAN_NOTARIZE=0
if [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]]; then
    if [[ -n "${NOTARYTOOL_PROFILE:-}" ]]; then
        CAN_NOTARIZE=1
        NOTARY_AUTH=(--keychain-profile "$NOTARYTOOL_PROFILE")
    elif [[ -n "${APPLE_ID:-}" && -n "${APPLE_TEAM_ID:-}" && -n "${APPLE_APP_SPECIFIC_PASSWORD:-}" ]]; then
        CAN_NOTARIZE=1
        NOTARY_AUTH=(--apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_SPECIFIC_PASSWORD")
    fi
fi

if [[ "$CAN_NOTARIZE" -eq 1 ]]; then
    echo "==> Submitting ZIP and DMG for Apple notarization..."
    xcrun notarytool submit "$ZIP_PATH" "${NOTARY_AUTH[@]}" --wait
    xcrun notarytool submit "$DMG_PATH" "${NOTARY_AUTH[@]}" --wait

    echo "==> Stapling notarization tickets..."
    xcrun stapler staple "$OUTPUT_APP"
    xcrun stapler staple "$DMG_PATH"

    echo "==> Re-packaging ZIP with stapled app bundle..."
    rm -f "$ZIP_PATH"
    ditto -c -k --sequesterRsrc --keepParent "$OUTPUT_APP" "$ZIP_PATH"

    echo "==> Verifying Gatekeeper acceptance..."
    spctl -a -vv -t exec "$OUTPUT_APP"
else
    echo "==> Skipping Apple notarization (Developer ID / notarytool credentials not set)."
fi

echo "==> Writing SHA256SUMS.txt..."
(
    cd "$ABS_OUTPUT_DIR"
    shasum -a 256 "$DMG_NAME" "$ZIP_NAME" > SHA256SUMS.txt
)

echo "==> Release artifacts created in $ABS_OUTPUT_DIR:"
ls -lh "$ABS_OUTPUT_DIR"
