# LocalPress converter: downloads one source and exports its audio or video.
# Copyright (C) 2026 the LocalPress contributors
#
# This program is free software: you can redistribute it and/or modify it under
# the terms of the GNU General Public License as published by the Free Software
# Foundation, either version 3 of the License, or (at your option) any later
# version. It is distributed WITHOUT ANY WARRANTY; see the LICENSE file.
# SPDX-License-Identifier: GPL-3.0-or-later
"""Download one source and export its main audio or video streams."""
import itertools
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path
from urllib.parse import urlsplit
from urllib.request import url2pathname

DOWNLOADER_PACKAGES = ("yt_dlp", "yt_dlp_ejs")


def version_key(version):
    """yt-dlp versions are dates, optionally with a build number: 2026.12.6 or 2026.12.6.1."""
    return tuple(int(part) for part in re.findall(r"\d+", version or ""))


def downloader_version(folder):
    """The yt-dlp version installed in `folder`, read without importing it."""
    try:
        text = (Path(folder) / "yt_dlp" / "version.py").read_text(encoding="utf-8")
    except OSError:
        return None
    match = re.search(r"^__version__\s*=\s*['\"]([^'\"]+)['\"]", text, re.MULTILINE)
    return match.group(1) if match else None


def bundled_downloader():
    """The folder holding the yt-dlp that shipped with LocalPress."""
    for entry in sys.path:
        if entry and downloader_version(entry):
            return entry
    return None


def use_updated_downloader():
    """Prefer an updated yt-dlp from LOCALPRESS_DOWNLOADER while it is newer than the bundled one.

    Sites change often enough that a bundled yt-dlp stops working within weeks, so LocalPress can fetch
    a newer one (see update_downloader). A copy that fails to import is ignored and the bundled one is used."""
    folder = os.environ.get("LOCALPRESS_DOWNLOADER")
    updated = downloader_version(folder) if folder else None
    if not updated or version_key(updated) <= version_key(downloader_version(BUNDLED_DOWNLOADER)):
        return
    sys.path.insert(0, folder)
    try:
        import yt_dlp  # noqa: F401
    except Exception:
        sys.path.remove(folder)
        for name in [m for m in sys.modules if m.split(".")[0] in DOWNLOADER_PACKAGES]:
            del sys.modules[name]


BUNDLED_DOWNLOADER = bundled_downloader()
use_updated_downloader()

import imageio_ffmpeg  # noqa: E402
from yt_dlp import YoutubeDL  # noqa: E402

PRESETS = {
    "MP3": {"320 kbps": "320k", "256 kbps": "256k", "192 kbps": "192k"},
    "M4A": {"256 kbps AAC": "256k", "192 kbps AAC": "192k", "Apple Lossless": "alac"},
    "FLAC": {"Lossless": None},
    "WAV": {"24-bit PCM": None},
    "MP4": {"High quality": "18", "Smaller file": "23", "Copy original streams": "copy"},
    "MKV": {"Copy original streams": "copy"},
}
VIDEO = {"MP4", "MKV"}


def validate_url(url):
    parsed = urlsplit(url)
    if parsed.scheme not in ("https", "http") or not parsed.hostname or any(c.isspace() for c in url):
        raise ValueError("Enter a full video URL beginning with https:// or http://.")


class DownloadLog:
    def debug(self, message):
        pass

    info = warning = error = debug


def download(url, work, video, ffmpeg, update):
    last_update = 0

    def progress(data):
        nonlocal last_update
        now = time.monotonic()
        if data["status"] == "downloading" and now - last_update >= 0.2:
            last_update = now
            total = data.get("total_bytes") or data.get("total_bytes_estimate")
            fraction = data.get("downloaded_bytes", 0) / total if total else None
            update("Downloading source", fraction)

    def reject_live(info, *, incomplete=False):
        if info.get("is_live"):
            raise ValueError("This stream is still live. Try again when the recording is available.")

    completed_files = []
    options = {
        "format": "bv*+ba/b/bv" if video else "ba/b",
        "outtmpl": str(work / "source.%(ext)s"),
        "merge_output_format": "mkv",
        "ffmpeg_location": ffmpeg,
        "writethumbnail": not video, "noplaylist": True, "playlistend": 1, "cachedir": False,
        "logger": DownloadLog(), "noprogress": True, "nocolor": True,
        "progress_hooks": [progress], "post_hooks": [completed_files.append], "match_filter": reject_live,
        "socket_timeout": 30, "overwrites": True,
    }
    if shutil.which("node"):
        options["js_runtimes"] = {"node": {"path": shutil.which("node")}, "deno": {}}
    update("Reading video link", None)
    with YoutubeDL(options) as downloader:
        info = downloader.extract_info(url, download=True)
    if not info:
        raise ValueError("No downloadable media was found at this link.")
    if info.get("entries") is not None:
        info = next((entry for entry in info["entries"] if entry), None)
    if not info or not completed_files or not Path(completed_files[0]).is_file():
        raise ValueError("Open an individual video and paste its link.")
    return Path(completed_files[0]), info


def encoding(fmt, preset):
    value = PRESETS[fmt][preset]
    if fmt in VIDEO:
        args = ["-map", "0:V:0", "-map", "0:a:0?"]
        if value == "copy":
            args += ["-c", "copy"]
        else:
            args += ["-c:v", "libx264", "-preset", "medium", "-crf", value,
                     "-vf", "pad=ceil(iw/2)*2:ceil(ih/2)*2", "-pix_fmt", "yuv420p",
                     "-c:a", "aac", "-b:a", "320k"]
        return args + (["-movflags", "+faststart"] if fmt == "MP4" else [])
    args = ["-map", "0:a:0", "-vn"]
    if fmt == "MP3":
        # Preserve mono and stereo, downmix surround for MP3.
        return args + ["-af", "aformat=channel_layouts=mono|stereo", "-c:a", "libmp3lame", "-b:a", value]
    if fmt == "M4A":
        if value == "alac":
            return args + ["-c:a", "alac", "-movflags", "+faststart"]
        return args + ["-c:a", "aac", "-b:a", value, "-movflags", "+faststart"]
    if fmt == "FLAC":
        return args + ["-c:a", "flac", "-compression_level", "8"]
    return args + ["-c:a", "pcm_s24le", "-rf64", "auto"]


def publish(staged, folder, title):
    stem = re.sub(r'[\x00-\x1f\x7f/\\:*?"<>|]', "_", title).strip(" .") or "Media"
    stem = stem.encode("utf-8")[:180].decode("utf-8", "ignore")
    for number in itertools.count(1):
        suffix = "" if number == 1 else f" ({number})"
        target = folder / (stem + suffix + staged.suffix)
        try:
            target.touch(mode=0o600, exist_ok=False)
        except FileExistsError:
            continue
        try:
            os.replace(staged, target)
        except OSError:
            target.unlink(missing_ok=True)
            raise
        return target


def embed_cover(staged, work, source, ffmpeg):
    """Prefer existing embedded art, then try the page thumbnail."""
    from mutagen.id3 import APIC, ID3
    from mutagen.mp4 import MP4, MP4Cover

    candidates = [(source, "0:v:disp:attached_pic")]
    candidates += [(path, "0:v:0") for path in work.glob("source.*")
                   if path != source and path.suffix.lower() in {".jpg", ".jpeg", ".png", ".webp", ".avif"}]
    for image, stream in candidates:
        result = subprocess.run([ffmpeg, "-nostdin", "-loglevel", "error", "-i", str(image),
                                 "-map", stream, "-frames:v", "1", "-vf",
                                 "scale=1200:1200:force_original_aspect_ratio=decrease",
                                 "-c:v", "mjpeg", "-f", "image2pipe", "pipe:1"],
                                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        if result.returncode or not result.stdout:
            continue
        if staged.suffix == ".mp3":
            tags = ID3(staged)
            tags.add(APIC(mime="image/jpeg", type=3, desc="Cover", data=result.stdout))
            tags.save(staged)
        else:
            tags = MP4(staged)
            tags["covr"] = [MP4Cover(result.stdout, imageformat=MP4Cover.FORMAT_JPEG)]
            tags.save()
        break


def convert(url, fmt, preset, work, update, edit=None):
    args = encoding(fmt, preset)
    ffmpeg = imageio_ffmpeg.get_ffmpeg_exe()
    parsed = urlsplit(url)
    if parsed.scheme == "file":
        # url2pathname handles Windows drive letters (file:///C:/...) as well as POSIX paths.
        source = Path(url2pathname(parsed.path))
        if parsed.netloc not in ("", "localhost") or not source.is_file():
            raise ValueError("Choose an existing local media file.")
        info = {"title": source.stem, "direct": True}
    else:
        validate_url(url)
        source, info = download(url, work, fmt in VIDEO, ffmpeg, update)
    timing = []
    if edit:
        start, end = edit["start"], edit["end"]
        if not 0 <= start < end or end == float("inf") or fmt in VIDEO:
            raise ValueError("Choose a valid audio range.")
        timing = ["-ss", str(start), "-t", str(end - start)]
    title = info.get("track") or info.get("title") or "Media"
    duration = info.get("duration")
    tags = {"artist": info.get("artist"), "album": info.get("album"), "album_artist": info.get("album_artist")}
    # A direct file can already have richer embedded tags than its URL-derived name.
    if not info.get("direct") or info.get("track"):
        tags["title"] = title
    metadata = [arg for key, value in tags.items() if value for arg in ("-metadata", f"{key}={value}")]
    staged = work / ("export." + fmt.lower())
    command = [ffmpeg, "-nostdin", "-hide_banner", "-loglevel", "error",
               "-progress", "pipe:1", "-i", str(source), *timing, *args,
               *metadata, str(staged)]
    update(f"Creating {fmt}", None)
    error_file = work / "encoder.log"
    with error_file.open("w") as log, subprocess.Popen(
        command, stdout=subprocess.PIPE, stderr=log, text=True
    ) as encoder:
        for line in encoder.stdout:
            key, _, value = line.strip().partition("=")
            if key == "out_time_us" and duration and value.lstrip("-").isdigit():
                update(f"Creating {fmt}", int(value) / (1_000_000 * duration))
        status = encoder.wait()
    if status:
        detail = error_file.read_text(errors="replace").strip()
        if "matches no streams" in detail:
            track = "video" if fmt in VIDEO else "audio"
            raise ValueError(f"The source has no {track} track available for this export.")
        if fmt == "MP4" and preset == "Copy original streams":
            detail = "For a codec that MP4 cannot hold, use MKV or the High quality MP4 preset.\n" + detail
        raise ValueError(detail[:1200] or "The encoder could not complete the file.")
    if fmt in ("MP3", "M4A"):
        embed_cover(staged, work, source, ffmpeg)
    if edit:
        from mutagen import File as AudioFile
        audio = AudioFile(staged)
        if not audio or not audio.info or audio.info.length <= 0 or audio.info.length + 0.15 < end - start:
            raise ValueError("The selected range exceeds the recording duration.")
        title += f" [{start:g}-{end:g}]"
    return publish(staged, work.parent, title), info.get("uploader") or info.get("channel")


def emit(**data):
    print(json.dumps(data), flush=True)


def fetch(url):
    import ssl
    from urllib.request import Request, urlopen
    import certifi
    request = Request(url, headers={"User-Agent": "LocalPress (https://github.com/em4ntor/LocalPress)"})
    with urlopen(request, timeout=60, context=ssl.create_default_context(cafile=certifi.where())) as response:
        return response.read()


def wheel(project, version=None):
    """The pure-Python wheel for `project` on PyPI, checked against PyPI's SHA-256 digest."""
    import hashlib
    path = f"{project}/{version}/json" if version else f"{project}/json"
    release = json.loads(fetch(f"https://pypi.org/pypi/{path}"))
    files = [f for f in release["urls"] if f["packagetype"] == "bdist_wheel" and f["filename"].endswith("-py3-none-any.whl")]
    if not files:
        raise ValueError(f"PyPI has no universal {project} package for this version.")
    data = fetch(files[0]["url"])
    if hashlib.sha256(data).hexdigest() != files[0]["digests"]["sha256"]:
        raise ValueError(f"The downloaded {project} package failed its checksum, so it was not installed.")
    return release["info"]["version"], data


def downloader_version_from_wheel(data):
    """yt-dlp's own spelling of its version (2026.12.06), which PyPI normalises (2026.12.6)."""
    import io
    import zipfile
    try:
        text = zipfile.ZipFile(io.BytesIO(data)).read("yt_dlp/version.py").decode()
    except (KeyError, zipfile.BadZipFile):
        return None
    match = re.search(r"^__version__\s*=\s*['\"]([^'\"]+)['\"]", text, re.MULTILINE)
    return match.group(1) if match else None


def current_downloader(folder):
    bundled = downloader_version(BUNDLED_DOWNLOADER)
    updated = downloader_version(folder)
    if updated and version_key(updated) > version_key(bundled):
        return updated, True
    return bundled, False


def update_downloader(folder, update):
    """Install the newest yt-dlp, and the yt-dlp-ejs it requires, into `folder` if it beats what is in use."""
    import io
    import tempfile
    import zipfile
    folder = Path(folder)
    current, _ = current_downloader(folder)
    update("Checking for a newer link downloader", None)
    latest, data = wheel("yt-dlp")
    if version_key(latest) <= version_key(current):
        return current, False
    latest = downloader_version_from_wheel(data) or latest
    packages = zipfile.ZipFile(io.BytesIO(data))
    metadata = next(n for n in packages.namelist() if n.endswith(".dist-info/METADATA"))
    pin = re.search(r"^Requires-Dist: yt-dlp-ejs==([\w.]+)", packages.read(metadata).decode(), re.MULTILINE)
    archives = [packages]
    if pin:
        update("Downloading its script helpers", None)
        archives.append(zipfile.ZipFile(io.BytesIO(wheel("yt-dlp-ejs", pin.group(1))[1])))
    update(f"Installing yt-dlp {latest}", None)
    folder.parent.mkdir(parents=True, exist_ok=True)
    staging = Path(tempfile.mkdtemp(prefix=".downloader-", dir=folder.parent))
    try:
        for archive in archives:
            for name in archive.namelist():
                parts = Path(name).parts
                # Only the import packages themselves; never anything outside the staging folder.
                if parts and parts[0] in DOWNLOADER_PACKAGES and ".." not in parts and not Path(name).is_absolute():
                    target = staging.joinpath(*parts)
                    if name.endswith("/"):
                        continue
                    target.parent.mkdir(parents=True, exist_ok=True)
                    target.write_bytes(archive.read(name))
        # Prove the new copy imports alongside the bundled packages before switching to it.
        check = subprocess.run([sys.executable, "-B", "-s", "-c",
                                "import sys; sys.path.insert(0, sys.argv[1]); import yt_dlp; print(yt_dlp.version.__version__)",
                                str(staging)], capture_output=True, text=True, timeout=120,
                               creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
        if check.returncode or version_key(check.stdout.strip()) != version_key(latest):
            raise ValueError("The new link downloader did not start, so LocalPress kept the current one.")
        retired = folder.with_name(folder.name + ".old")
        shutil.rmtree(retired, ignore_errors=True)
        if folder.exists():
            os.replace(folder, retired)
        os.replace(staging, folder)
        shutil.rmtree(retired, ignore_errors=True)
    finally:
        shutil.rmtree(staging, ignore_errors=True)
    return latest, True


if __name__ == "__main__":
    try:
        if sys.argv[1:2] == ["--downloader-version"]:
            version, updated = current_downloader(sys.argv[2])
            emit(version=version, updated=updated)
            sys.exit(0)
        if sys.argv[1:2] == ["--update-downloader"]:
            version, changed = update_downloader(sys.argv[2], lambda stage, fraction: emit(stage=stage, fraction=fraction))
            emit(version=version, changed=changed)
            sys.exit(0)
        url, fmt, preset, directory = sys.argv[1:5]
        edit = json.loads(sys.argv[5]) if len(sys.argv) > 5 else None
        result, uploader = convert(url, fmt, preset, Path(directory),
                         lambda stage, fraction: emit(stage=stage, fraction=fraction), edit)
        emit(file=str(result), uploader=uploader)
    except Exception as exc:
        emit(error=str(exc).removeprefix("ERROR: "))
        sys.exit(1)
