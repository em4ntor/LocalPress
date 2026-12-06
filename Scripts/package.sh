#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
Scripts/swift.sh build -c release --product LocalPress
bin="$(Scripts/swift.sh build -c release --show-bin-path)"
app="dist/LocalPress.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Licenses"
install -m 755 "$bin/LocalPress" "$app/Contents/MacOS/LocalPress"
cp Resources/Info.plist "$app/Contents/"
# App icon: the layered Liquid Glass icon (Resources/AppIcon.icon) needs Xcode's actool, which also writes
# pre-rendered images for macOS 14 and 15. Without Xcode, fall back to the flat icon.
rm -f "$app/Contents/Resources/LocalPress.icns" "$app/Contents/Resources/Assets.car"
if xcrun --find actool >/dev/null 2>&1; then
    xcrun actool Resources/AppIcon.icon --compile "$app/Contents/Resources" --app-icon AppIcon \
        --platform macosx --target-device mac --minimum-deployment-target 14.0 \
        --output-partial-info-plist "$(mktemp -d)/icon.plist" >/dev/null
else
    echo "Xcode not found: using the flat app icon." >&2
    cp Resources/LocalPress.icns "$app/Contents/Resources/AppIcon.icns"
fi
cp Resources/MusicLibrary.js Resources/MusicArtwork.applescript "$app/Contents/Resources/"
cp Vendor/* "$app/Contents/Resources/Licenses/"
# Converter engine: Engine/converter.py, the pinned packages in Engine/requirements.txt
# and a relocatable copy of python.org's Python 3.13 framework.
python="/Library/Frameworks/Python.framework/Versions/3.13/bin/python3.13"
[ -x "$python" ] || { echo "Install Python 3.13 from python.org (needed for the converter runtime)." >&2; exit 1; }
engine="$app/Contents/Resources/MediaPress"
mkdir -p "$engine/packages"
# Packages are downloaded once per requirements file and reused offline afterwards.
cache=".build/engine/packages-$(shasum -a 256 Engine/requirements.txt | cut -c1-12)"
if [ ! -d "$cache" ]; then
    "$python" -m pip install --quiet --disable-pip-version-check --no-deps --only-binary=:all: \
        --target "$cache.tmp" -r Engine/requirements.txt < /dev/null
    rm -rf "$cache.tmp/bin" "$cache.tmp/share"
    mv "$cache.tmp" "$cache"
fi
rsync -a --delete --exclude '__pycache__' --exclude '*.pyc' "$cache/" "$engine/packages/"
bash Scripts/bundle-python.sh "$engine/runtime"
cp Engine/converter.py "$engine/"
# Python writes presets.json itself: redirecting a freshly signed interpreter's stdout into the bundle
# intermittently fails during start-up with "init_sys_streams: Bad file descriptor".
PYTHONPATH="$engine/packages" "$engine/runtime/bin/python3" -B -c 'import sys,json; sys.path.insert(0,sys.argv[1]); from converter import PRESETS; open(sys.argv[2], "w").write(json.dumps([{"name": n, "qualities": list(v)} for n,v in PRESETS.items()]))' "$engine" "$engine/presets.json" < /dev/null
# Licences for everything bundled: our notices, each Python package's licence files, CPython's licence.
cp THIRD-PARTY-NOTICES.md "$app/Contents/Resources/Licenses/"
cp LICENSE "$app/Contents/Resources/Licenses/LocalPress-LICENSE"
for info in "$engine"/packages/*.dist-info; do
    name="$(basename "$info" .dist-info)"
    mkdir -p "$app/Contents/Resources/Licenses/python/$name"
    find "$info" -maxdepth 2 -type f \( -iname 'LICEN*' -o -iname 'COPYING*' -o -iname 'NOTICE*' \) \
        -exec cp {} "$app/Contents/Resources/Licenses/python/$name/" \;
done
cp "$engine/runtime/LICENSE" "$app/Contents/Resources/Licenses/python/CPython-LICENSE"
codesign --force --sign - --options runtime --entitlements Resources/LocalPress.entitlements "$app"
codesign --verify --strict "$app"
echo "Built $PWD/$app"
