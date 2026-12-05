#!/bin/bash
# Builds the files to attach to a GitHub release:
#   dist/LocalPress-<version>.zip               the app
#   dist/LocalPress-<version>-GPL-sources.zip   source for the GPL components the app bundles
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

# GPL corresponding source: FFmpeg (GPL build shipped in imageio-ffmpeg) and mutagen.
ffmpeg_version="9.0"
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
fetch "https://files.pythonhosted.org/packages/df/70/1675da133ea92227da41bf5b24e1c66be597ff736a1533ade41da986852f/mutagen-$mutagen_version.tar.gz" "mutagen-$mutagen_version.tar.gz"
echo "$mutagen_sha256  $cache/mutagen-$mutagen_version.tar.gz" | shasum -a 256 -c - >/dev/null

stage="$(mktemp -d)/LocalPress-$version-GPL-sources"
mkdir -p "$stage"
cp "$cache/ffmpeg-$ffmpeg_version.tar.xz" "$cache/mutagen-$mutagen_version.tar.gz" Engine/converter.py LICENSE "$stage/"
ffmpeg="$(ls "$app"/Contents/Resources/MediaPress/packages/imageio_ffmpeg/binaries/ffmpeg-* | head -1)"
"$ffmpeg" -hide_banner -buildconf > "$stage/ffmpeg-build-configuration.txt" 2>&1 || true
libraries="$(grep -oE -- '--enable-lib[a-z0-9]+' "$stage/ffmpeg-build-configuration.txt" | sed 's/--enable-//' | sort -u | tr '\n' ' ')"
cat > "$stage/README.md" <<EOF
# Source for the GPL components in LocalPress $version

LocalPress is free software under the GNU GPL, version 3 or later (see LICENSE).
It bundles two GPL components inside \`LocalPress.app/Contents/Resources/MediaPress\`:

- **FFmpeg $ffmpeg_version** — \`ffmpeg-$ffmpeg_version.tar.xz\`, the unmodified upstream release.
  The binary is the Apple Silicon build distributed in imageio-ffmpeg 0.8.2, which takes it from
  osxexperts.net. Its exact build configuration is in \`ffmpeg-build-configuration.txt\`.
  It is statically linked with these libraries, each available from its upstream project:
  $libraries
- **mutagen $mutagen_version** — \`mutagen-$mutagen_version.tar.gz\`, the unmodified PyPI source release
  (SHA-256 $mutagen_sha256).

\`converter.py\` is LocalPress's own converter, which uses both.
Checksums of every file here are in \`SHA256SUMS\`.
EOF
(cd "$stage" && shasum -a 256 * > SHA256SUMS)
rm -f "dist/LocalPress-$version-GPL-sources.zip"
ditto -c -k --norsrc --noextattr --keepParent "$stage" "dist/LocalPress-$version-GPL-sources.zip"
ls -lh "dist/LocalPress-$version.zip" "dist/LocalPress-$version-GPL-sources.zip"
