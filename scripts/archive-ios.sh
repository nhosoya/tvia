#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
archive=$1
shift
xcodebuild -quiet -project apps/apple/FireTV.xcodeproj -scheme FireTV \
    -configuration Release -destination 'generic/platform=iOS' \
    -onlyUsePackageVersionsFromResolvedFile -archivePath "$archive" \
    -derivedDataPath "${archive%/*}/ArchiveDerivedData" "$@" archive

# Check the processed plist in both unsigned CI and signed Release archives.
plist="$archive/Products/Applications/Tvia.app/Info.plist"
value=$(plutil -extract ITSAppUsesNonExemptEncryption raw -expect bool "$plist")
[[ "$value" == false ]] || { echo "Unexpected encryption declaration" >&2; exit 1; }

# Verify the SDK used by the archived app, independently of its deployment target.
sdk=$(plutil -extract DTSDKName raw -expect string "$plist")
if [[ ! "$sdk" =~ ^iphoneos([1-9][0-9]*)(\.[0-9]+)*$ ]] || (( BASH_REMATCH[1] < 27 )); then
    echo "The iOS Release archive requires iOS SDK 27 or later" >&2
    exit 1
fi
