#!/bin/bash
# Builds the files to attach to a GitHub release:
#   dist/LocalPress-<version>.zip               the Mac app
#   dist/LocalPress-<version>-Windows-x64.zip   the Windows app (when the .NET SDK is installed)
#   dist/LocalPress-<version>-GPL-sources.zip   source for the GPL components the apps bundle
# Usage: Scripts/release.sh   (downloads FFmpeg and mutagen source the first time)
set -euo pipefail
cd "$(dirname "$0")/.."

# Release builds need Xcode's SDK for the macOS 26 look; Command Line Tools may carry an older one.
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app/Contents/Developer ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
Scripts/package.sh < /dev/null
app="dist/LocalPress.app"
version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"

# The app, zipped the way Finder does so its signature and attributes survive.
rm -f "dist/LocalPress-$version.zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "dist/LocalPress-$version.zip"

# The Windows app, built here with .NET (see Scripts/package-windows.sh).
windows=""
if command -v dotnet >/dev/null || [ -x "$HOME/.dotnet/dotnet" ]; then
    PATH="/Library/Frameworks/Python.framework/Versions/3.13/bin:$PATH" Scripts/package-windows.sh < /dev/null
    windows="dist/LocalPress-$version-Windows-x64.zip"
else
    echo "Skipping the Windows app: install the .NET 10 SDK to build it." >&2
fi

# GPL corresponding source: FFmpeg (GPL build shipped in imageio-ffmpeg) and mutagen.
ffmpeg_version="9.0"
windows_ffmpeg_version="9.0.2"
mutagen_version="1.48.1"
mutagen_sha256="8f95637ab9f6f305cec6bd1294e197debe207998e3e068596563c74f86b0a173"
cache=".build/gpl-sources"
mkdir -p "$cache"
fetch() {
    if [ ! -f "$cache/$2" ]; then
        curl -fsSL --retry 3 -o "$cache/$2.part" "$1"
        mv "$cache/$2.part" "$cache/$2"
    fi
}
fetch "https://ffmpeg.org/releases/ffmpeg-$ffmpeg_version.tar.xz" "ffmpeg-$ffmpeg_version.tar.xz"
[ -z "$windows" ] || fetch "https://ffmpeg.org/releases/ffmpeg-$windows_ffmpeg_version.tar.xz" "ffmpeg-$windows_ffmpeg_version.tar.xz"
fetch "https://files.pythonhosted.org/packages/df/70/1675da133ea92227da41bf5b24e1c66be597ff736a1533ade41da986852f/mutagen-$mutagen_version.tar.gz" "mutagen-$mutagen_version.tar.gz"
echo "$mutagen_sha256  $cache/mutagen-$mutagen_version.tar.gz" | shasum -a 256 -c - >/dev/null

stage="$(mktemp -d)/LocalPress-$version-GPL-sources"
mkdir -p "$stage"
cp "$cache/ffmpeg-$ffmpeg_version.tar.xz" "$cache/mutagen-$mutagen_version.tar.gz" Engine/converter.py LICENSE "$stage/"
ffmpeg="$(ls "$app"/Contents/Resources/MediaPress/packages/imageio_ffmpeg/binaries/ffmpeg-* | head -1)"
"$ffmpeg" -hide_banner -buildconf > "$stage/ffmpeg-build-configuration.txt" 2>&1 || true
libraries="$(grep -oE -- '--enable-lib[a-z0-9]+' "$stage/ffmpeg-build-configuration.txt" | sed 's/--enable-//' | sort -u | tr '\n' ' ')"
windows_note=""
if [ -n "$windows" ]; then
    cp "$cache/ffmpeg-$windows_ffmpeg_version.tar.xz" "$stage/"
    # The Windows binary can't run here, so read its configuration from the strings embedded in it.
    # (grep reads everything rather than stopping at the first match, so strings never dies of SIGPIPE under pipefail.)
    strings .build/windows/stage/LocalPress/Engine/packages/imageio_ffmpeg/binaries/ffmpeg-win* \
        | grep -- '--enable-gpl' | head -1 > "$stage/ffmpeg-windows-build-configuration.txt" || true
    [ -s "$stage/ffmpeg-windows-build-configuration.txt" ] || { echo "Could not read the Windows FFmpeg configuration." >&2; exit 1; }
    windows_libraries="$(grep -oE -- '--enable-lib[a-z0-9]+' "$stage/ffmpeg-windows-build-configuration.txt" | sed 's/--enable-//' | sort -u | tr '\n' ' ')"
    windows_note="- **FFmpeg $windows_ffmpeg_version for Windows** — \`ffmpeg-$windows_ffmpeg_version.tar.xz\`, the unmodified upstream release.
  The binary is gyan.dev's Windows x64 build distributed in imageio-ffmpeg. Its build configuration is in
  \`ffmpeg-windows-build-configuration.txt\`. It is statically linked with these libraries, each available from
  its upstream project: $windows_libraries"
fi
cat > "$stage/README.md" <<EOF
# Source for the GPL components in LocalPress $version

LocalPress is free software under the GNU GPL, version 3 or later (see LICENSE).
The Mac app bundles two GPL components inside \`LocalPress.app/Contents/Resources/MediaPress\`,
and the Windows app bundles the same two in its \`Engine\` folder:

- **FFmpeg $ffmpeg_version** — \`ffmpeg-$ffmpeg_version.tar.xz\`, the unmodified upstream release.
  The binary is the Apple Silicon build distributed in imageio-ffmpeg 0.8.2, which takes it from
  osxexperts.net. Its exact build configuration is in \`ffmpeg-build-configuration.txt\`.
  It is statically linked with these libraries, each available from its upstream project:
  $libraries
$windows_note
- **mutagen $mutagen_version** — \`mutagen-$mutagen_version.tar.gz\`, the unmodified PyPI source release
  (SHA-256 $mutagen_sha256).

\`converter.py\` is LocalPress's own converter, which uses both.
Checksums of every file here are in \`SHA256SUMS\`.
EOF
(cd "$stage" && shasum -a 256 * > SHA256SUMS)
rm -f "dist/LocalPress-$version-GPL-sources.zip"
ditto -c -k --norsrc --noextattr --keepParent "$stage" "dist/LocalPress-$version-GPL-sources.zip"
ls -lh "dist/LocalPress-$version.zip" $windows "dist/LocalPress-$version-GPL-sources.zip"
