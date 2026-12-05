#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
Scripts/swift.sh build -c release --product LocalPress
bin="$(Scripts/swift.sh build -c release --show-bin-path)"
app="dist/LocalPress.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Licenses"
install -m 755 "$bin/LocalPress" "$app/Contents/MacOS/LocalPress"
cp Resources/Info.plist "$app/Contents/"
cp Resources/LocalPress.icns "$app/Contents/Resources/"
cp Resources/MusicLibrary.js Resources/MusicArtwork.applescript "$app/Contents/Resources/"
cp Vendor/* "$app/Contents/Resources/Licenses/"
# Reuse the MediaPress engine and ship its dependencies with the workspace.
media="../MediaPress/MediaPress.app/Contents/Resources"
engine="$app/Contents/Resources/MediaPress"
mkdir -p "$engine/packages"
rsync -a --delete --exclude '__pycache__' --exclude '*.pyc' --exclude '/pip' --exclude '/pip-*.dist-info'     "$media/runtime/lib/python3.13/site-packages/" "$engine/packages/"
bash Scripts/bundle-python.sh "$engine/runtime"
cp "$media/converter.py" "$engine/"
"$media/runtime/bin/python" -B -c 'import sys,json; sys.path.insert(0,sys.argv[1]); from converter import PRESETS; print(json.dumps([{"name": name, "qualities": list(values)} for name,values in PRESETS.items()]))' "$media" > "$engine/presets.json"
codesign --force --sign - --options runtime --entitlements Resources/LocalPress.entitlements "$app"
codesign --verify --strict "$app"
echo "Built $PWD/$app"
