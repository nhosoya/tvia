#!/bin/bash
# Compare both trees, including deletions and both sides of moves.
set -euo pipefail
if git diff --quiet --no-renames "$1" "$2" -- \
    apps/apple/App apps/apple/Tvia.xcodeproj apps/apple/Tvia.xcconfig \
    bridge/apple internal/tvia go.mod go.sum \
    scripts/build-apple-core.sh scripts/archive-ios.sh scripts/testflight.sh \
    ':(exclude)*_test.go' ':(exclude)**/testdata/**' ':(exclude)*.md'; then
    echo 'changed=false'
else
    status=$?
    [[ $status == 1 ]] || exit "$status"
    echo 'changed=true'
fi
