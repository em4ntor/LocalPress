<p align="center">
  <img src="Windows/src/LocalPress.App/Assets/LocalPress.png" width="128" alt="LocalPress icon">
</p>

<h1 align="center">LocalPress</h1>

<p align="center">
  <b>Your music. Your way.</b><br>
  A tiny pressing plant for your desk: tag it, cover it, convert it, and ship it to Apple Music or Spotify, perfectly labelled.
</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white">
  <img alt="Windows 10 and 11" src="https://img.shields.io/badge/Windows-10%20%7C%2011-0078D4?logo=windows11&logoColor=white">
  <img alt="Apple Music and Spotify" src="https://img.shields.io/badge/sends%20to-Apple%20Music%20%C2%B7%20Spotify-6B5BE6">
  <img alt="Licence: GPL-3.0-or-later" src="https://img.shields.io/badge/licence-GPL--3.0--or--later-blue">
  <img alt="No tracking" src="https://img.shields.io/badge/tracking-none-2ea44f">
</p>

<p align="center">
  <a href="https://github.com/em4ntor/LocalPress/releases/download/v0.9.0/LocalPress-Launch-4K60.mp4">
    <img src="docs/media/preview.gif" width="760" alt="Highlights from the LocalPress launch film: loose files become a tidy library with artwork, then go to Apple Music">
  </a>
  <br>
  <sub>▶ <a href="https://github.com/em4ntor/LocalPress/releases/download/v0.9.0/LocalPress-Launch-4K60.mp4"><b>Watch the 55-second launch film in 4K 60 fps</b></a> · albums, artists and artwork in the film are fictional</sub>
</p>

---

## Why LocalPress?

You made it, bounced it and saved it as `final_FINAL_v3 (2).wav`. Then you dropped it into Apple Music and got a grey square, **Unknown Artist** and an album sorted by whoever's name comes first in the alphabet.

Streaming apps are great at music that comes from a label. They're less great at everything else: your demos, the band's EP, live sets, DJ edits, rips of your own CDs, that voice memo that turned into a song. LocalPress is the label for all of it. It takes your files, makes them look and sound like a proper release, and hands them to Apple Music or Spotify, checked and ready to play on every device.

**Your originals are never touched.** LocalPress works on copies and verifies every one before it leaves.

## What it does

| | | macOS | Windows |
| --- | --- | :---: | :---: |
| 🗂️ **Organise** | Projects, albums, EPs, singles and mixtapes; shared collection values; one-click track numbering | ✅ | ✅ |
| ✏️ **Edit** | Tags for many tracks at once, 19 fields including sort names, composer and lyrics; undo and redo | ✅ | ✅ |
| 🎨 **Artwork** | Choose, crop and zoom covers; LocalPress keeps them consistent across a release | ✅ | ✅ |
| 🔎 **Look up** | MusicBrainz matches with a before-and-after preview; tags from filenames | ✅ | ✅ |
| 🧹 **Review** | Spots duplicates, missing covers, repeated track numbers and mismatched discs before you send | ✅ | ✅ |
| 🔁 **Convert** | Links or local files to MP3, M4A (AAC or Apple Lossless), FLAC, WAV, MP4 or MKV, with presets and a queue | ✅ | ✅ |
| ✂️ **Trim** | Drag across a waveform to trim or split one recording into several tracks | ✅ | ✅ |
| 🎧 **Preview** | A built-in player, plus side-by-side comparison of two takes | ✅ | ✅ |
| 🍎 **Apple Music** | Verified copies straight into your library | ✅ via Music | ✅ via the Automatically Add folder |
| 🟢 **Spotify** | Spotify-ready MP3s in a Local Files folder, then opens Spotify | ✅ | ✅ |
| 🛠️ **Fix library entries** | Correct tags and artwork of songs already in Apple Music | ✅ | — |

<p align="center">
  <img src="docs/localpress.jpg" width="820" alt="The LocalPress library with the inspector open">
  <br>
  <sub>The library and inspector on macOS (frame from the launch film)</sub>
</p>

## Getting it

Grab the latest build from the [Releases](../../releases) page.

**macOS** (Apple Silicon, macOS 14 Sonoma or later)

1. Download `LocalPress-<version>.zip`, open it and move **LocalPress** to Applications.
2. LocalPress isn't notarized by Apple, so the first launch shows a warning that Apple can't check it. Click **Done**, open **System Settings › Privacy & Security**, scroll down and click **Open Anyway** next to LocalPress. You only need to do this once.
3. The first time you send tracks to Music, macOS asks whether LocalPress may control Music. Allow it, or drag the prepared copies into Music yourself.

**Windows** (Windows 10 or 11, x64)

1. Download `LocalPress-<version>-Windows-x64.zip` and unzip it somewhere permanent.
2. Open `LocalPress.exe`. It isn't signed, so SmartScreen asks first: click **More info**, then **Run anyway**.

Prefer to build it yourself? See [Build and test](#build-and-test) and [Windows](#windows).

## Privacy

Everything happens on your computer. LocalPress only goes online when you ask it to:

- **Look Up Metadata** sends the title and artist you search for to [MusicBrainz](https://musicbrainz.org), and downloads covers from the [Cover Art Archive](https://coverartarchive.org).
- **Convert** downloads media from the links you paste. Respect the terms of the sites you download from.
- **Check for Update** in Settings › Link Downloader fetches the newest [yt-dlp](https://pypi.org/project/yt-dlp/) from PyPI. Nothing updates on its own.

There is no analytics, tracking or account.

# User guide

## The window

LocalPress uses a standard macOS layout: a source-list sidebar, the library in the middle, and an inspector on the right (**View › Show Inspector**, ⌘I). The sidebar has **Library**, **Conversion**, **Browse** (collection types) and **Collections**, with the project switcher and **Export History** at the bottom. The toolbar holds Import, New Collection, the artwork/list switch, Sort, **Send or Export**, the inspector toggle and Search (⌘F). A Music-style player at the bottom previews tracks and shows workspace status. **LocalPress › Settings…** (⌘,) holds export defaults, the default conversion folder, storage locations and saved presets.

The artwork view has a size slider in its corner. Hover a cover to preview it, double-click or press Space to play. Arrow keys move the selection through the grid; hold Shift to extend it. The list view is a sortable table: click the **#**, **Title**, **Time** or **Date Added** headers, and Control-click the header to show or hide columns such as **Collection** and **Kind**. Drag rows to reorder, or drag tracks onto a collection (or **Ungrouped**) in the sidebar. Control-click a collection in the sidebar to edit, export or ungroup it.

**Edit › Undo** (⌘Z) undoes typing while a text field is being edited, and workspace changes (tag edits, collections, reordering, imports) otherwise.

On macOS 26, when built with Xcode 26 or later, floating controls such as the player display and artwork size slider use Liquid Glass. Older systems and toolchains get the standard materials.

## Send tracks to Music, Spotify or a folder

The library opens in artwork view. Click a cover to select a track, or Command-click multiple covers. Click **Send or Export** in the toolbar, choose the destination, review the track count, then confirm. The window stays usable while tracks are exported: the player area shows progress and a **Stop** button, which finishes the current track and stops before the next. With no selection, the export uses all tracks in the current view. Collections organize tracks within a project. **Track Tools** stays at the bottom of the inspector.

### Spotify

Spotify has no way for apps to upload songs, so LocalPress uses Spotify's **Local Files**. Choose **Spotify** in **Send or Export** (or **File › Send to Spotify…**). Verified copies go into a folder, `~/Music/LocalPress for Spotify` unless you change it, and LocalPress opens Spotify afterwards so it picks them up. Spotify's phone app only plays MP3 local files, so AAC and Apple Lossless tracks are converted to 320 kbps MP3 with the bundled FFmpeg; the tags and cover are then written again and checked, and the MP3's length is compared with the original.

The first time, in Spotify open **Settings**, turn on **Show Local Files**, click **Add a source** and choose that folder. To play the songs on your phone, add them to a playlist and download it while the phone and computer are on the same Wi‑Fi.

## From URL or local file to Music

Open **Conversion › Convert** (⌘L). Paste a URL or choose local media files, select MP3 or M4A, and choose **Send to Music** under **After Conversion**. **Convert and Send to Music** queues conversion, imports the converted track into its original LocalPress project, prepares a verified copy and asks Music to add it. Export history records the result. For manual tag or artwork review, choose **Edit in Project** and use **Send or Export** after editing.

For local FLAC, AIFF, WAV, Ogg and other media, choose **Add Files…** or drop them into the library to open the converter. M4A supports **Apple Lossless** for a lossless Music-compatible copy. **Also export a FLAC copy** queues a separate archive export. **Trim or split** accepts comma-separated ranges such as `0:05-0:30, 0:30-1:00`, producing one file per range. For local files, **Edit Visually…** shows the waveform: drag across it to add a range, drag a range's edge to adjust it, click to move the playhead, press Space to listen and Delete to remove the selected range. **Tracks › Trim or Convert…** opens the converter with the selected tracks. Source files are preserved.

In the inspector’s **Track Tools** menu, **Tags from Filenames** previews title, artist and track number changes across the selection. **Look Up Metadata** searches MusicBrainz by title and artist. Selecting a match previews each tag and the release cover before and after; tick only what you want, or use **Cover Only** to take just the artwork. **Tracks › Edit Music Library Entry** searches local file tracks already in Music, shows current and proposed tags and updates the selected entry by its persistent library ID. The Music editor can also apply the selected LocalPress track’s tags and artwork.

## Conversion queue and history

Expand **Conversion** in the sidebar, then choose **Convert**, or press **⌘L**. **Queue** shows active and waiting jobs, and the Dock icon shows how many are pending. **Past Conversions** shows completed, cancelled and failed jobs, with actions to reveal files, open imported tracks or retry. Paste one or more HTTP or HTTPS media links separated by spaces or newlines. Choose a quality and export folder for MP3, M4A, FLAC, WAV, MP4 or MKV.

Use **Convert and Add to Project** for MP3 or M4A to open the result in the track inspector. Each queued item remembers its original project. You can close the converter, edit tracks and switch projects while it works. Use **Convert** for export only. Completed files can be revealed in Finder.

Sites change often, which can break link conversions between LocalPress releases. If links stop working, open **Settings › Link Downloader** and click **Check for Update**. LocalPress fetches the newest yt-dlp from PyPI, checks its SHA-256 and confirms it loads before switching to it. Otherwise it keeps using the copy that came with the app.

LocalPress imports embedded tags and available source title, artist, album and artwork. The inspector lists the uploader separately. For a previously exported link, the queue offers **Use Existing File** or **Convert Again**. Failed items can be retried individually. Queue history saves alongside the workspace. Direct Music delivery is optional.

The Apple Silicon app includes its Python interpreter, TLS dependencies, downloader and FFmpeg. Rebuilding it requires the Python.org 3.13 framework on the build Mac.

## Organize a collection

1. Drop MP3 or M4A files or a folder into the track list. **Add Files…** (⌘O) also opens a native picker. M4A supports AAC and Apple Lossless.
2. Select tracks with Shift or Command. Edit their tags in the inspector, or drop JPEG or PNG artwork onto the cover. Mixed fields show **Mixed values**. A field applies to the selection when you press Return or move to another field, and each edit is one Undo step.
3. Use **New Collection** (⌘G) to create a collection, set its album tag and optionally number the tracks. The **Collection** inspector changes shared values. The **Tracks** inspector sets individual overrides. Control-click a field to clear it or restore inheritance. A link icon marks a value inherited from the collection; a pencil marks a track-specific override. Independent tracks can go straight to delivery.
4. Reorder tracks within a collection by dragging onto a row, or use **Move Up** and **Move Down** in the row menu. **Number Sequentially** numbers the selection separately for each disc. Enter track and disc totals as pairs, for example `2/12` and `1/2`.
5. Choose **Send or Export** (⌘Return). It acts on the selection, or on all visible tracks if the selection is empty. Choose Music, a folder, or both. Byte-identical duplicate skipping is optional. Similar titles and artists appear under **Possible Duplicates** for review.
6. Open **Export History** (⇧⌘Y) to see each result or reveal its prepared file in Finder. If Music denies Automation access, you can drag the prepared copy into Music yourself. A **Check Music** entry represents an interrupted handoff. Check the library before retrying.

The project menu at the bottom of the sidebar switches projects. Changes save automatically. The list supports source preview, and the artwork grid shows shared collections and standalone tracks. The one-second silent sample in `Examples/Press Check.mp3` includes original cover artwork.

## Collection metadata

Open a collection and choose **Collection** in the inspector to edit its shared artwork, artist, album, album artist and other tags. Member tracks inherit each shared field unless it has a track-specific edit. On the **Tracks** tab, Control-click a field and choose **Use Collection Value** to restore inheritance. For artwork, choose **Artwork › Use Collection or Original Artwork**. Different track titles and numbers stay individual by default.

## Editing and review

- Drop a folder into the library to review its suggested collection name, album artist, artwork and track order (drag to reorder). Choose **Keep Tracks Ungrouped** to finish a plain import.
- In the track inspector, open the **Collection** menu. Choose **New Collection…** to create a collection with the selected tracks. Choosing an existing collection previews album, album artist and artwork side by side. Uncheck individual fields to preserve their current values across the selection.
- Drop artwork on the inspector or choose **Artwork › Edit Artwork…** (also **Tracks › Edit Artwork…**). Crop, zoom and drag the image to reposition, inspect the full-size image and apply the result.
- In **Possible Duplicates**, Command-click two entries and choose **Compare** in the toolbar. Preview each recording and compare its tags. Keeping one removes the other workspace entry and supports Undo.
- **Send or Export** lists missing artwork, missing album artists and numbering issues. Click an issue to edit the affected tracks.
- In **Conversion › Convert**, choose format, quality, destination and whether to add the output to the project. **Presets › Save Current Settings as Preset…** stores the combination for reuse; manage presets in Settings.

## Local storage and integrity

Projects, deduplicated artwork, delivery receipts and prepared Music files live under `~/Library/Application Support/LocalPress/`. Workspace data uses atomic JSON files. Removing a track from a project only removes its workspace entry. Keep the prepared files available because Music can reference them in place.

TagLib edits a new copy. Before publishing it, LocalPress checks its source hash, reopens its tags, verifies requested artwork changes, compares the encoded audio digest and audio properties, and decodes the resulting stream. Existing destination files receive unique sibling names. Each Music handoff is journaled before the Apple Event and updated after Music responds. Tag editing and encoding run locally. Link conversion downloads the source from its host.

## Build and test

Install Swift 6.1 or later and the macOS SDK from Xcode or Command Line Tools. TagLib and utf8cpp source are bundled, so the Swift build runs offline.

```sh
./Scripts/swift.sh test --disable-xctest
./Scripts/package.sh
```

The scripts use the active developer directory (`xcode-select -p`). To build with a specific Xcode, such as Xcode 26 for the Liquid Glass look, set `DEVELOPER_DIR`:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./Scripts/package.sh
```

The converter (`Engine/converter.py`) runs on a bundled copy of Python 3.13, so install Python 3.13 from python.org before packaging. The first `package.sh` run downloads the packages pinned in `Engine/requirements.txt` from PyPI into `.build/engine/`; later builds reuse them offline. See `THIRD-PARTY-NOTICES.md` for every bundled component and its licence. The package script produces the app for the host architecture and applies a local ad-hoc signature. Public distribution requires Developer ID signing and notarization. The fixture tests use native macOS audio codecs and temporary directories. They exercise a recursive 100-track batch with one additional corrupt file, shared metadata and overrides, tag and artwork round trips, source and encoded audio preservation, filename collisions, and a simulated Music denial.

## Windows

`Windows/` holds LocalPress for Windows 10 and 11 (x64), built with .NET 10 and [Avalonia](https://avaloniaui.net). It shares the converter (`Engine/converter.py` and the pinned packages) and the verification approach with the Mac app, and has the same features: projects, collections (albums, EPs and more, with shared defaults and track numbering), multi-track tag and artwork editing with undo, MusicBrainz lookups, tags from filenames, duplicate and release checks, side-by-side comparison, a player, visual trimming and splitting, Convert with presets and a queue, and Export History.

It sends to **Apple Music**, **Spotify** or a folder. Apple Music for Windows (and iTunes) has no scripting interface, so LocalPress hands verified copies to its *Automatically Add to Apple Music* folder, which Apple Music watches, then checks whether each copy was imported or moved to *Not Added*. LocalPress finds that folder in your Music folder; if your Apple Music media folder is elsewhere, choose it in Settings. Editing an existing Apple Music library entry needs scripting, so that one stays Mac-only.

Build and test it on macOS, Linux or Windows with the [.NET 10 SDK](https://dot.net):

```sh
dotnet test Windows/LocalPress.slnx
./Scripts/package-windows.sh
```

The tests use the same audio fixtures as the Mac tests. Conversion tests use `LOCALPRESS_ENGINE` (a converter engine folder) or, on a Mac, the engine inside `dist/LocalPress.app` once `package.sh` has run. `package-windows.sh` publishes a self-contained `LocalPress.exe`, adds python.org's embeddable Python (checksum-pinned) and the Windows builds of the pinned packages, and writes `dist/LocalPress-<version>-Windows-x64.zip`. The Windows app keeps its library in `%LOCALAPPDATA%\LocalPress`. The GitHub Actions workflow in `.github/workflows/windows.yml` builds the package and runs the tests, including real conversions, on Windows.

## The launch film

The film at the top of this page is made in code with [Remotion](https://www.remotion.dev): see [`Marketing/LaunchVideo`](Marketing/LaunchVideo). Its soundtrack is synthesised from scratch, and every album and artist in it is made up. The rendered 4K file is attached to the [0.9.0 release](https://github.com/em4ntor/LocalPress/releases/tag/v0.9.0), so it stays out of the repository's history.

## Making a release

```sh
./Scripts/release.sh
```

This packages both apps and writes three files to `dist/`: `LocalPress-<version>.zip` (the Mac app), `LocalPress-<version>-Windows-x64.zip` (the Windows app, when the .NET SDK is installed) and `LocalPress-<version>-GPL-sources.zip` (source for the GPL components they bundle; see below). Attach all three to the GitHub release. `LocalPressHomepage` in `Resources/Info.plist` is the contact address MusicBrainz asks clients to send; it points at this repository.

## Release scope

The tag editor supports MP3, AAC in M4A, and ALAC in M4A. Direct tag editing covers MP3 and M4A. Other supported input formats can be converted to working copies. The 10,000-track capacity, startup, and idle resource targets still require benchmarking. Music verification covers the local desktop library. Cloud matching and device sync depend on Music.

The Swift package separates the interface (`Sources/LocalPress/App`, `Model`, `Views`), media and delivery services (`LocalPressCore`), and the Objective-C++ TagLib bridge. The 0.7.2 interface sources are kept in `Legacy/` for reference. Dependency notices are in `Vendor/` and in the app bundle.

## Licence

LocalPress is free software: you can redistribute it and/or modify it under the terms of the [GNU General Public License](LICENSE), version 3 or later.

The app bundles third-party components under their own licences, listed in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md). Two of them, FFmpeg (as built) and mutagen, are GPL-licensed; their source is published with each release as `LocalPress-<version>-GPL-sources.zip`. The Windows app also uses TagLib# (LGPL-2.1), shipped as a separate `TagLibSharp.dll` so it can be replaced.
