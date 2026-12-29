#!/bin/sh
# Prints the version of the next release: the one in Resources/Info.plist if it is newer than every tag,
# otherwise the one after the newest tag (3.0.0 is followed by 3.0.1).
set -eu
cd "$(dirname "$0")/.."

versions() { sed -nE 's/^v([0-9]+\.[0-9]+\.[0-9]+)$/\1/p' | sort -V; }

# This commit is already tagged when a release that stopped halfway is run again.
here=$(git tag --points-at HEAD | versions | tail -1)
if [ -n "$here" ]; then echo "$here"; exit; fi

written=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
if ! echo "$written" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'; then
    echo "The version in Resources/Info.plist has to look like 3.0.0, not \"$written\"." >&2
    exit 1
fi
newest=$(git tag --list | versions | tail -1)
if [ "$written" != "$newest" ] && [ "$(printf '%s\n' "$written" "$newest" | sort -V | tail -1)" = "$written" ]; then
    echo "$written"
else
    echo "${newest%.*}.$((${newest##*.} + 1))"
fi
