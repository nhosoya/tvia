#!/bin/bash
set -euo pipefail
script="$PWD/scripts/testflight-changes.sh"
repo=$(mktemp -d)
trap 'rm -rf "$repo"' EXIT
cd "$repo"
git init -q
# Compare isolated tree snapshots without creating commits.
base=$(git write-tree)
current=$base

check() {
    local expected=$1
    shift
    local actual
    actual=$(bash "$script" "$@")
    [[ $actual == "changed=$expected" ]] || { echo "Unexpected $actual for $*" >&2; exit 1; }
}
snapshot() {
    local previous=$current
    current=$(git write-tree)
    check "$1" "$previous" "$current"
}
add() {
    mkdir -p "$(dirname "$1")"
    touch "$1"
    git add -- "$1"
    snapshot "$2"
}

check false "$current" "$current"
for path in README.ja.md apps/apple/README.md docs/commands.md cmd/tvia/main.go cmd/firetv/main.go internal/cli/cli.go \
    internal/adbexec/client.go internal/tvia/client_test.go bridge/apple/main_test.go \
    internal/tvia/testdata/example apps/apple/Tests/ConnectionTests.swift \
    scripts/check-apple.sh .github/workflows/ci.yml; do
    add "$path" false
done
check false "$base" "$current"
for path in apps/apple/App/TviaApp.swift apps/apple/App/Bonjour.plist \
    apps/apple/App/AppIcon.icon/Assets/Television.svg apps/apple/Tvia.xcconfig \
    apps/apple/Tvia.xcodeproj/xcshareddata/xcschemes/Tvia.xcscheme \
    apps/apple/Tvia.xcodeproj/project.pbxproj \
    apps/apple/Tvia.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved \
    bridge/apple/main.go internal/tvia/client.go go.mod go.sum \
    scripts/build-apple-core.sh scripts/archive-ios.sh scripts/testflight.sh; do
    add "$path" true
done
git mv internal/tvia/client.go internal/adbexec/moved.go
snapshot true
git rm -q --cached go.sum
snapshot true
candidate=$current
add docs/last.md false
add cmd/tvia/new.go false
check false "$candidate" "$current"
add apps/apple/App/New.swift true
add docs/after.md false
check true "$candidate" "$current"
check true "$base" "$current"
if bash "$script" missing "$current" 2>/dev/null; then exit 1; fi
