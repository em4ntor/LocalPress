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

import imageio_ffmpeg
from yt_dlp import YoutubeDL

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


if __name__ == "__main__":
    try:
        url, fmt, preset, directory = sys.argv[1:5]
        edit = json.loads(sys.argv[5]) if len(sys.argv) > 5 else None
        result, uploader = convert(url, fmt, preset, Path(directory),
                         lambda stage, fraction: emit(stage=stage, fraction=fraction), edit)
        emit(file=str(result), uploader=uploader)
    except Exception as exc:
        emit(error=str(exc).removeprefix("ERROR: "))
        sys.exit(1)
