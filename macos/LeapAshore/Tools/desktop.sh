#!/bin/bash
# Package the native UI. The optional isolated CUP worker stays in its own checkout.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../../.."
root="$PWD"
web="${LEAPASHORE_WEB:-$root/../leapashore/web}"
work="$root/.local/fullmac"
source="$root/macos/LeapAshore"
mode="${CONFIGURATION:-release}"
action="${1:-}"
case "$mode" in debug|release) ;; *) exit 2;; esac
mkdir -p "$work"
stage="$(mktemp -d "$work/build-app.XXXXXX")"
app="$stage/LeapAshore.app"
bin="$app/Contents/MacOS"
res="$app/Contents/Resources"
mkdir -p "$bin" "$res"
node "$source/Tools/rules.mjs" "$web" "$res/Rules.js"
python3 -IB "$source/Tools/desktop-assets.py" "$web" "$res"
# Package a fixed local launcher only when the development runtime is present.
# Other installations retain the full web-backed app without a desktop permission prompt.
cup="${LEAPASHORE_CUP:-$root}"
api="${LEAPASHORE_API:-$root/../leapashore-accounts/api}"
if [[ -f "$cup/scripts/check-leapashore.py" && -f "$source/Resources/Demo.json" && -x "$api/.venv/bin/python" ]] && command -v docker >/dev/null; then
    cp "$source/Resources/Demo.json" "$res/Demo.json"
    python3 -IB - "$cup" "$api" "$(dirname "$(command -v node)")" "$(dirname "$(command -v docker)")" "$res" <<'PY_CONFIG'
import json, sys
from pathlib import Path
cup, api, node, docker, out = map(Path, sys.argv[1:])
(out/'Installation.json').write_text(json.dumps(dict(root=str(cup.resolve()), api=str(api.resolve()),
    path=f"{node}:{docker}:/usr/bin:/bin:/usr/sbin:/sbin")))
PY_CONFIG
fi
cp "$source/Desktop/Info.plist" "$app/Contents/Info.plist"
swift "$source/Tools/icon.swift" "$work/LeapAshore.iconset"
iconutil -c icns -o "$res/AppIcon.icns" "$work/LeapAshore.iconset"
swift build --package-path "$source" --scratch-path "$work/build" --product LeapAshoreDesktop -c "$mode" -j 6
location="$(swift build --package-path "$source" --scratch-path "$work/build" --show-bin-path -c "$mode")"
cp "$location/LeapAshoreDesktop" "$bin/"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "$app" > "$work/$mode.app.path"
echo "Built $app"
if [[ "$action" == "--verify" || "$action" == "--install" ]]; then
    out="$(mktemp -d "$work/qa.XXXXXX")"
    echo "$out" > "$work/$mode.qa.path"
    LEAP_QA="$out" "$bin/LeapAshoreDesktop" --verify-desktop
fi
if [[ "$action" == "--install" ]]; then
    [[ "$mode" == release ]]
    target="$HOME/Desktop/LeapAshore.app"
    if [[ -e "$target" || -L "$target" ]]; then
        if [[ -L "$target" ]] || [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$target/Contents/Info.plist")" != site.mortyyjt.leapashore.desktop ]]; then
            echo 'There is a different app at the destination. The existing one was not modified.' >&2
            exit 1
        fi
        if pgrep -x LeapAshoreDesktop >/dev/null; then
            echo 'The desktop build is running. Quit it before upgrading.' >&2; exit 1
        fi
        mv "$target" "$stage/previous.app"
    fi
    if ! ditto "$app" "$target" || ! codesign --verify --strict "$target"; then
        if [[ -e "$target" ]]; then mv "$target" "$stage/failed.app"; fi
        if [[ -e "$stage/previous.app" ]]; then mv "$stage/previous.app" "$target"; fi
        exit 1
    fi
    echo "Installed $target"
fi
