#!/bin/bash
set -euo pipefail

if [[ $# -ne 2 || ! $1 =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[[:alnum:]]+([.-][[:alnum:]]+)*)?$ ]]; then
    echo "Usage: bash tools/package-release.sh vMAJOR.MINOR.PATCH[-PRERELEASE] OUTPUT_DIRECTORY" >&2
    exit 2
fi

tag="$1"
version="${tag#v}"
version="${version%%-*}"
mkdir -p "$2"
output="$(cd "$2" && pwd)"
cd "$(dirname "$0")/.."
build="$(git rev-list --count HEAD)"
work="$(mktemp -d "${TMPDIR:-/tmp}/folio-package.XXXXXX")"
trap 'rm -rf "$work"' EXIT

# Release builders pass the public OAuth application identifier explicitly. Local
# credentials and Apple provisioning profiles are never bundled into downloads.
client="${FOLIO_RELEASE_DRIVE_CLIENT_ID:-}"
callback="studio.folio.unconfigured-drive"
if [[ -n "$client" ]]; then
    if [[ ! "$client" =~ ^[[:alnum:]-]+\.apps\.googleusercontent\.com$ ]]; then
        echo "FOLIO_RELEASE_DRIVE_CLIENT_ID must be an iOS OAuth client ID." >&2
        exit 2
    fi
    callback="com.googleusercontent.apps.${client%%.*}"
fi

common=(
    -project Folio.xcodeproj -scheme Folio -configuration Release
    -derivedDataPath "$work/derived" -jobs 3 -quiet
    "MARKETING_VERSION=$version" "CURRENT_PROJECT_VERSION=$build"
    "FOLIO_DRIVE_CLIENT_ID=$client" "FOLIO_DRIVE_CALLBACK_SCHEME=$callback"
    "DEVELOPMENT_TEAM=" "PROVISIONING_PROFILE_SPECIFIER="
    "COMPILER_INDEX_STORE_ENABLE=NO" "ONLY_ACTIVE_ARCH=NO"
)
products="$work/derived/Build/Products"
prefix="Folio-$tag"

echo "Building the macOS universal app"
xcodebuild "${common[@]}" -destination 'generic/platform=macOS' \
    'ARCHS=arm64 x86_64' 'CODE_SIGN_IDENTITY=-' build
mac_app="$products/Release/Folio.app"
mac_architectures="$(lipo -archs "$mac_app/Contents/MacOS/Folio")"
if [[ " $mac_architectures " != *" arm64 "* || " $mac_architectures " != *" x86_64 "* ]]; then
    echo "The Mac app must contain arm64 and x86_64. Built: $mac_architectures" >&2
    exit 1
fi
codesign --verify --deep --strict "$mac_app"
mkdir "$work/disk-image"
ditto "$mac_app" "$work/disk-image/Folio.app"
ln -s /Applications "$work/disk-image/Applications"
hdiutil create -quiet -volname Folio -format UDZO -srcfolder "$work/disk-image" "$work/$prefix-macOS.dmg"
hdiutil verify -quiet "$work/$prefix-macOS.dmg"

echo "Building the Apple silicon iPad and iPhone simulator app"
xcodebuild "${common[@]}" -destination 'generic/platform=iOS Simulator' \
    'ARCHS=arm64' 'CODE_SIGN_IDENTITY=-' build
sim_app="$products/Release-iphonesimulator/Folio.app"
xcrun vtool -show-build "$sim_app/Folio" | grep -q 'platform IOSSIMULATOR'
codesign --verify --deep --strict "$sim_app"
ditto -c -k --keepParent "$sim_app" "$work/$prefix-iPadOS-simulator-arm64.zip"

echo "Building the unsigned iPad and iPhone device package"
xcodebuild "${common[@]}" -destination 'generic/platform=iOS' \
    'ARCHS=arm64' 'CODE_SIGNING_ALLOWED=NO' build
device_app="$products/Release-iphoneos/Folio.app"
xcrun vtool -show-build "$device_app/Folio" | grep -Eq 'platform IOS$'
test ! -e "$device_app/embedded.mobileprovision"
mkdir "$work/Payload"
ditto "$device_app" "$work/Payload/Folio.app"
ditto -c -k --keepParent "$work/Payload" "$work/$prefix-iPadOS-device-unsigned.ipa"
unzip -tq "$work/$prefix-iPadOS-device-unsigned.ipa"

for plist in "$mac_app/Contents/Info.plist" "$sim_app/Info.plist" "$device_app/Info.plist"; do
    test "$(plutil -extract CFBundleShortVersionString raw "$plist")" = "$version"
    test "$(plutil -extract CFBundleVersion raw "$plist")" = "$build"
    test "$(plutil -extract FolioDriveClientID raw "$plist")" = "$client"
    test "$(plutil -extract CFBundleURLTypes.0.CFBundleURLSchemes.0 raw "$plist")" = "$callback"
done

(
    cd "$work"
    shasum -a 256 "$prefix-macOS.dmg" "$prefix-iPadOS-simulator-arm64.zip" \
        "$prefix-iPadOS-device-unsigned.ipa" > SHA256SUMS.txt
)
for asset in "$work/$prefix-macOS.dmg" "$work/$prefix-iPadOS-simulator-arm64.zip" \
    "$work/$prefix-iPadOS-device-unsigned.ipa" "$work/SHA256SUMS.txt"; do
    cp "$asset" "$output/"
done
echo "Release files are in $output"
