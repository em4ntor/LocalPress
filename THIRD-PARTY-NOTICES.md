# Third-party notices

LocalPress includes the components below. Each component's own licence text ships inside the app at `LocalPress.app/Contents/Resources/Licenses/`, and in this repository under `Vendor/` (TagLib, utf8cpp) or in the package's `.dist-info` folder (Python packages, installed by `Scripts/package.sh`).

## Compiled into the app

| Component | Version | Licence | Source |
| --- | --- | --- | --- |
| TagLib | 2.1.1 | MPL-1.1 (chosen from MPL-1.1 / LGPL-2.1 dual licence) | https://taglib.org |
| utf8cpp | bundled with TagLib 2.1.1 | Boost Software License 1.0 | https://github.com/nemtrif/utfcpp |

TagLib's C++ sources are unmodified upstream files; see `Vendor/NOTICE.txt`.

## Converter engine (`Contents/Resources/MediaPress`)

The converter is a separate program that LocalPress starts as a subprocess. It consists of `Engine/converter.py`, a Python runtime and the packages pinned in `Engine/requirements.txt`.

| Component | Version | Licence | Source |
| --- | --- | --- | --- |
| CPython (python.org framework build) | 3.13.2 | Python Software Foundation License 2.0 | https://www.python.org |
| OpenSSL (shipped with CPython) | 3.0.15 | Apache-2.0 | https://www.openssl.org |
| FFmpeg (binary shipped in imageio-ffmpeg) | 9.0 | **GPL** — built with `--enable-gpl`, including x264 and x265 | https://ffmpeg.org, https://github.com/imageio/imageio-binaries |
| imageio-ffmpeg | 0.8.2 | BSD-2-Clause | https://github.com/imageio/imageio-ffmpeg |
| yt-dlp | 2026.11.23 | Unlicense | https://github.com/yt-dlp/yt-dlp |
| yt-dlp-ejs | 0.8.0 | Unlicense AND MIT AND ISC | https://github.com/yt-dlp/ejs |
| mutagen | 1.48.1 | **GPL-2.0-or-later** | https://github.com/quodlibet/mutagen |
| requests | 2.34.2 | Apache-2.0 | https://github.com/psf/requests |
| urllib3 | 2.8.0 | MIT | https://github.com/urllib3/urllib3 |
| certifi | 2026.11.20 | MPL-2.0 | https://github.com/certifi/python-certifi |
| charset-normalizer | 3.5.3 | MIT | https://github.com/jawah/charset_normalizer |
| idna | 3.20 | BSD-3-Clause | https://github.com/kjd/idna |
| brotli | 1.2.1 | MIT | https://github.com/google/brotli |
| pycryptodomex | 3.24.2 | BSD-2-Clause and Public Domain | https://www.pycryptodome.org |
| websockets | 17.4 | BSD-3-Clause | https://github.com/python-websockets/websockets |

### GPL components

FFmpeg (as built here) and mutagen are licensed under the GNU GPL. Anyone who distributes LocalPress with this converter must also offer the corresponding source code for those components, under the GPL's terms, and must not restrict recipients' rights to them. `Engine/converter.py` imports mutagen directly.

## Windows app (`Windows/`)

The Windows build bundles the same converter packages as above (the `win_amd64` builds of the versions pinned in `Engine/requirements.txt`), with these differences and additions:

| Component | Version | Licence | Source |
| --- | --- | --- | --- |
| CPython embeddable package | 3.13.17 | Python Software Foundation License 2.0 | https://www.python.org |
| FFmpeg (Windows binary shipped in imageio-ffmpeg) | 9.0.2 (gyan.dev build) | **GPL-3.0** — built with `--enable-gpl --enable-version3` | https://ffmpeg.org, https://www.gyan.dev/ffmpeg/builds/ |
| .NET runtime | 10.0 | MIT | https://github.com/dotnet/runtime |
| Avalonia (with Skia and HarfBuzz) | 12.2.1 | MIT | https://github.com/AvaloniaUI/Avalonia |
| CommunityToolkit.Mvvm | 8.4.2 | MIT | https://github.com/CommunityToolkit/dotnet |
| NAudio (NAudio.Core, NAudio.WinMM) | 2.2.1 | MIT | https://github.com/naudio/NAudio |
| TagLib# (TagLibSharp) | 2.3.0 | **LGPL-2.1** | https://github.com/mono/taglib-sharp |

TagLib# ships as a separate `TagLibSharp.dll` beside `LocalPress.exe` so it can be replaced with a modified build. The FFmpeg 9.0.2 source is included in the GPL sources zip with each release.

## Online services

Look Up Metadata sends the track title and artist you search for to MusicBrainz (https://musicbrainz.org). Applying a front cover downloads it from the Cover Art Archive (https://coverartarchive.org). Link conversion downloads media from the site you paste. LocalPress sends nothing else over the network.
