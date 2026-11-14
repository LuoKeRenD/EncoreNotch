#!/bin/bash
# Packages a built EncoreNotch.app as a DMG, alongside the matching source
# archive that GPL-3.0 and AGPL-3.0 require to accompany distributed binaries.
#
# Usage: scripts/package.sh path/to/EncoreNotch.app [output-directory]
# Set CODESIGN_IDENTITY to sign with something other than "Apple Development".
# Set RELEASE_SUFFIX (for example "alpha.1") to name a pre-release package.
set -euo pipefail

app="${1:?Usage: scripts/package.sh path/to/EncoreNotch.app [output-directory]}"
repo="$(cd "$(dirname "$0")/.." && pwd)"
output="${2:-$repo/dist}"
identity="${CODESIGN_IDENTITY:-Apple Development}"

[ -d "$app" ] || { echo "No app at $app" >&2; exit 1; }
codesign --verify --deep --strict "$app"

version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
version="$version${RELEASE_SUFFIX:+-$RELEASE_SUFFIX}"
dmg="$output/EncoreNotch-$version.dmg"
source_archive="$output/EncoreNotch-$version-source.zip"

mkdir -p "$output"
rm -f "$dmg" "$source_archive"

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

ditto "$app" "$stage/EncoreNotch.app"
ln -s /Applications "$stage/Applications"
cp "$repo/LICENSE" "$stage/LICENSE.txt"
cp "$repo/THIRD_PARTY_LICENSES" "$stage/THIRD_PARTY_LICENSES.txt"

hdiutil create -quiet -volname "EncoreNotch $version" -srcfolder "$stage" -format UDZO -ov "$dmg"
codesign --force --sign "$identity" --timestamp=none "$dmg"
hdiutil verify -quiet "$dmg"

# Archive the working tree as built, committed or not, so the source always
# matches the app. A temporary index leaves the real one untouched.
export GIT_INDEX_FILE="$stage/source-index"
git -C "$repo" read-tree HEAD
git -C "$repo" add -A
tree="$(git -C "$repo" write-tree)"
unset GIT_INDEX_FILE
git -C "$repo" archive --format=zip --prefix="EncoreNotch-$version/" -o "$source_archive" "$tree"

echo "$dmg"
echo "$source_archive"
