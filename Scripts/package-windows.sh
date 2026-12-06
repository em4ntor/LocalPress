#!/bin/bash
# Builds LocalPress for Windows (x64) from macOS, Linux or Windows (Git Bash):
#   dist/LocalPress-<version>-Windows-x64.zip
# containing LocalPress.exe (self-contained .NET) and Engine/ (converter.py, embeddable Python, Windows wheels).
# Needs the .NET 10 SDK and Python 3.13 with pip (only to download wheels). Downloads are cached in .build/windows.
set -euo pipefail
cd "$(dirname "$0")/.."
export DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1
dotnet="$(command -v dotnet || echo "$HOME/.dotnet/dotnet")"
[ -x "$dotnet" ] || { echo "Install the .NET 10 SDK (https://dot.net)." >&2; exit 1; }
python="$(command -v python3.13 || command -v python3)"

version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist 2>/dev/null \
    || sed -n 's:.*<Version>\(.*\)</Version>.*:\1:p' Windows/src/LocalPress.App/LocalPress.App.csproj)"
python_version="3.13.17"
python_sha256="9e35319bffedab8b36ad44d8f377cb4f1733bcec257a0b6d04d94f01486ddb38"
cache=".build/windows"
stage="$cache/stage/LocalPress"
mkdir -p "$cache"
rm -rf "$cache/stage" && mkdir -p "$stage"

# 1. The app: one self-contained LocalPress.exe.
"$dotnet" publish Windows/src/LocalPress.App -c Release -r win-x64 --self-contained \
    -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true \
    -p:DebugType=none \
    -p:Version="$version" -o "$stage" --nologo -v quiet
rm -f "$stage"/*.pdb
[ -f "$stage/TagLibSharp.dll" ] || { echo "TagLibSharp.dll should sit beside LocalPress.exe (LGPL)." >&2; exit 1; }

# 2. The converter engine: python.org's embeddable Python plus the same pinned packages as the Mac app.
embed="$cache/python-$python_version-embed-amd64.zip"
if [ ! -f "$embed" ]; then
    curl -fsSL --retry 3 -o "$embed.part" "https://www.python.org/ftp/python/$python_version/python-$python_version-embed-amd64.zip"
    mv "$embed.part" "$embed"
fi
echo "$python_sha256  $embed" | shasum -a 256 -c - >/dev/null
engine="$stage/Engine"
mkdir -p "$engine/python"
unzip -q "$embed" -d "$engine/python"
# The embeddable build takes sys.path only from its ._pth file (PYTHONPATH is ignored), so list the packages there.
pth="$(ls "$engine/python"/python3*._pth)"
printf '%s\r\n' "python313.zip" "." "..\\packages" > "$pth"

packages="$cache/packages-$(shasum -a 256 Engine/requirements.txt | cut -c1-12)"
if [ ! -d "$packages" ]; then
    "$python" -m pip install --quiet --disable-pip-version-check --no-deps --only-binary=:all: \
        --platform win_amd64 --python-version 3.13 --implementation cp \
        --target "$packages.tmp" -r Engine/requirements.txt < /dev/null
    rm -rf "$packages.tmp/bin" "$packages.tmp/share"
    mv "$packages.tmp" "$packages"
fi
mkdir -p "$engine/packages"
cp -R "$packages/." "$engine/packages/"
find "$engine/packages" -name '__pycache__' -type d -prune -exec rm -rf {} +
ls "$engine/packages/imageio_ffmpeg/binaries/"ffmpeg-win* >/dev/null
cp Engine/converter.py "$engine/"
"$python" -B -c 'import sys,json,ast
tree = ast.parse(open(sys.argv[1]).read())
presets = next(ast.literal_eval(n.value) for n in tree.body if isinstance(n, ast.Assign) and getattr(n.targets[0], "id", "") == "PRESETS")
open(sys.argv[2], "w").write(json.dumps([{"name": k, "qualities": list(v)} for k, v in presets.items()]))' \
    Engine/converter.py "$engine/presets.json"

# 3. Licences for everything bundled.
licenses="$stage/Licenses"
mkdir -p "$licenses/python"
cp LICENSE "$licenses/LocalPress-LICENSE.txt"
cp THIRD-PARTY-NOTICES.md "$licenses/"
cp "$engine/python/LICENSE.txt" "$licenses/python/CPython-LICENSE.txt"
for info in "$engine"/packages/*.dist-info; do
    name="$(basename "$info" .dist-info)"
    mkdir -p "$licenses/python/$name"
    find "$info" -maxdepth 2 -type f \( -iname 'LICEN*' -o -iname 'COPYING*' -o -iname 'NOTICE*' \) \
        -exec cp {} "$licenses/python/$name/" \;
done
cp Windows/README.txt "$stage/README.txt"

zip="dist/LocalPress-$version-Windows-x64.zip"
mkdir -p dist && rm -f "$zip"
(cd "$cache/stage" && zip -qr -X "$OLDPWD/$zip" LocalPress)
ls -lh "$zip"
