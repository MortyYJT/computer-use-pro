#!/bin/bash
# Never replace an installed app or edit a user's own workspace during QA.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../../.."
work="$PWD/.local/native"
mkdir -p "$work"
swift test --package-path macos/LeapAshore --scratch-path "$work/build" -j 4
CONFIGURATION=release bash macos/LeapAshore/Tools/bundle.sh
app="$(cat "$work/release-path")"
codesign --verify --strict "$app"
"$app/Contents/MacOS/LeapAshore" --verify-native
