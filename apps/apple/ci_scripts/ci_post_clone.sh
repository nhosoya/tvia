#!/bin/bash
# Xcode Cloud runs this before resolving the project's local XCFramework.
set -euo pipefail
cd "$(dirname "$0")/../../.."
unset TVIA_TARGET TVIA_HOST TVIA_TEST FIRETV_TARGET FIRETV_HOST FIRETV_TEST TV_HOST DIAL_PIN_DIALOG TVIA_TIMING
export TVIA_ADB=/usr/bin/false FIRETV_ADB=/usr/bin/false GOWORK=off

# Let Go's verified toolchain downloader select the exact go.mod version.
# build-apple-core.sh uses GOTOOLCHAIN=local and GOPROXY=off afterwards.
version=$(awk '$1 == "go" { print $2; exit }' go.mod)
[[ $version =~ ^1\.[0-9]+\.[0-9]+$ ]] || { echo "Expected Go patch version in go.mod" >&2; exit 1; }
if ! command -v go >/dev/null; then
    HOMEBREW_NO_AUTO_UPDATE=1 brew install go
    export PATH="$(brew --prefix go)/bin:$PATH"
fi
root=$(GOTOOLCHAIN="go$version" go env GOROOT)
export GOROOT="$root" PATH="$root/bin:$PATH" GOTOOLCHAIN=local
[[ $(go env GOVERSION) == "go$version" ]] || { echo "Expected Go $version" >&2; exit 1; }
go version

./scripts/build-apple-core.sh

# The guide suite is a standalone executable, not an XCTest target.
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
xcrun --sdk macosx swiftc -swift-version 6 -target arm64-apple-macos14.0 \
    apps/apple/App/ProgramGuide.swift apps/apple/Tests/GuideTimeTests.swift -o "$out/GuideTimeTests"
"$out/GuideTimeTests"
