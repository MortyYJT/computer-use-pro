#!/bin/bash
# Developer build. The native frontend bundles its own UI, catalogue and fixtures.
# The separate CUP and LeapAshore Python runtimes stay in the two local projects.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../../.."
root="$PWD"
appsrc="$root/macos/LeapAshore"
work="$root/.local/native"
api="${LEAPASHORE_API:-$root/../leapashore/api}"
mode="${CONFIGURATION:-release}"
mkdir -p "$work"
case "$mode" in release|debug) ;; *) exit 2 ;; esac
test -x "$api/.venv/bin/python"
test -x "$root/.local/mlx-env/bin/python"
test -x "$root"/.local/mini/MiniSkydive-f64c0325d63e551028caa061f39ce9ee43fbe7ef/.venv/bin/python
nodebin="$(dirname "$(command -v node)")"
dockerbin="$(dirname "$(command -v docker)")"
node --input-type=module -e 'import "esbuild"'
swift build --package-path "$appsrc" --scratch-path "$work/build" -j 4 -c "$mode"
bin="$(swift build --package-path "$appsrc" --scratch-path "$work/build" -c "$mode" --show-bin-path)"
stage="$(mktemp -d "$work/package.XXXXXX")"
app="$stage/LeapAshore.app"
contents="$app/Contents"
resources="$contents/Resources"
mkdir -p "$contents/MacOS" "$resources"
cp "$bin/LeapAshore" "$contents/MacOS/LeapAshore"
cp "$appsrc/Resources/Info.plist" "$contents/"
cp "$appsrc/Resources/Demo.json" "$resources/"
python3 -IB "$appsrc/Tools/catalogue.py" "$api/.." "$resources/Programs.json"
python3 -IB - "$root" "$api" "$nodebin" "$dockerbin" "$resources" <<'PY'
import json
from pathlib import Path
import sys
root,api,node,docker,resources=map(Path,sys.argv[1:])
location = dict(root=str(root.resolve()),api=str(api.resolve()),
                path=f"{node}:{docker}:/usr/bin:/bin:/usr/sbin:/sbin")
(resources / 'Installation.json').write_text(json.dumps(location))
PY
swift "$appsrc/Tools/icon.swift" "$work/LeapAshore.iconset"
iconutil -c icns -o "$resources/AppIcon.icns" "$work/LeapAshore.iconset"
plutil -lint "$contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
printf '%s\n' "$app" > "$work/$mode-path"
echo "Built $app"
if [[ "${1:-}" == "--install" ]]; then
    target="$HOME/Applications/LeapAshore.app"
    mkdir -p "$HOME/Applications"
    if [[ -e "$target" || -L "$target" ]]; then
        if [[ -L "$target" || ! -f "$target/Contents/Resources/Installation.json" ]] ||
           [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$target/Contents/Info.plist")" != site.mortyyjt.leapashore.mac ]]; then
            echo 'A different installation is present. Leaving it untouched.' >&2
            exit 1
        fi
        if pgrep -x LeapAshore >/dev/null; then
            echo 'Quit the running LeapAshore app before replacing it.' >&2
            exit 1
        fi
        mv "$target" "$stage/previous.app"
    fi
    if ! ditto "$app" "$target" || ! codesign --verify --strict "$target"; then
        if [[ -e "$target" ]]; then mv "$target" "$stage/unsuccessful.app"; fi
        if [[ -e "$stage/previous.app" ]]; then mv "$stage/previous.app" "$target"; fi
        exit 1
    fi
    echo "Installed $target"
fi
