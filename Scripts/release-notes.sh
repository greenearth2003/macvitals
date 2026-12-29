#!/bin/sh
# Prints the text of a GitHub release: what CHANGELOG.md says about the version, or else what was committed
# since the release before it, and then how to install it. Usage: Scripts/release-notes.sh 3.0.0
set -eu
cd "$(dirname "$0")/.."

changes=$(awk -v heading="## [$1]" 'index($0, "## [") == 1 { on = index($0, heading) == 1; next } /^\[[0-9.]+\]: / { on = 0 } on' CHANGELOG.md)
if [ -z "$changes" ]; then
    before=$(git tag --merged HEAD | grep -vxF "v$1" | sort -V | tail -1)
    changes=$(git log --no-merges --format='- %s' "$before..HEAD")
fi
printf '%s\n\n' "$changes"
cat .github/release-install.md
