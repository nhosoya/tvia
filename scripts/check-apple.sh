#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
unset FIRETV_TARGET FIRETV_HOST FIRETV_TEST TVIA_TIMING
export FIRETV_ADB=/usr/bin/false GOTOOLCHAIN=local GOWORK=off
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

go version
xcodebuild -version
./scripts/build-apple-core.sh

apple="$PWD/apps/apple"
for platform in macOS; do
    echo "Building for $platform"
    xcodebuild -quiet -project "$apple/FireTV.xcodeproj" -scheme FireTV \
        -configuration Debug -destination "generic/platform=$platform" \
        -derivedDataPath "$apple/build/DerivedData" \
        -onlyUsePackageVersionsFromResolvedFile \
        CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO DEVELOPMENT_TEAM= build
done

cd "$apple"
products=build/DerivedData/Build/Products/Debug
xcrun --sdk macosx swiftc -swift-version 6 -target arm64-apple-macos14.0 -D CONNECTION_TESTS -I "$products" -I "$products/include" -L "$products" -lFireTVCore -framework SystemConfiguration -lresolv "$products"/*.o App/*.swift -o build/PanelCapture
build/PanelCapture
