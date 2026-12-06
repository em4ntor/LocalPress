LocalPress for Windows
======================

Get your own music into Apple Music and Spotify properly: add MP3 and M4A files, group them into
albums and EPs, fix their tags and artwork, convert links or other formats, then send verified
copies to Apple Music, Spotify or a folder. Your original files are never changed.

Requirements: Windows 10 or 11, 64-bit (x64).

Getting started
1. Unzip this folder somewhere permanent, such as Documents or Program Files.
2. Open LocalPress.exe. Windows may say it protected your PC, because LocalPress isn't signed:
   click "More info", then "Run anyway". You only need to do this once.
3. Drag music onto the window, or click Add Files.

Sending to Apple Music
Apple Music for Windows has no way for apps to add songs directly, so LocalPress uses its
"Automatically Add to Apple Music" folder (iTunes: "Automatically Add to iTunes"):
1. Open Apple Music, then click "Send or Export..." and choose Apple Music.
2. LocalPress puts checked copies in that folder and watches Apple Music import them. Anything
   Apple Music refuses ends up in its "Not Added" folder, and LocalPress tells you.
3. If your Apple Music media folder isn't in your Music folder, choose the Automatically Add
   folder in Settings. Its location is shown in Apple Music > Settings > Files.

Sending to Spotify
Spotify has no way for apps to upload songs, so LocalPress uses Spotify's Local Files:
1. Click "Send or Export…" and choose Spotify. AAC and Apple Lossless tracks become 320 kbps MP3.
2. The first time, in Spotify open Settings, turn on "Show Local Files", click "Add a source"
   and choose the LocalPress for Spotify folder (in your Music folder unless you changed it).
3. To play the songs on your phone, add them to a playlist and download it while your phone and
   computer are on the same Wi-Fi.

If links stop converting
Sites change often. Open Settings and click "Check for Update" under Link downloader to get the
newest yt-dlp. LocalPress checks it before using it, and keeps the included copy otherwise.

Privacy
Everything happens on your computer. LocalPress only goes online to download the links you paste
into Convert, to search MusicBrainz when you use Look Up Metadata, and to fetch yt-dlp from PyPI
when you click Check for Update. Respect the terms of the sites you download from.

Your library and history are stored in %LOCALAPPDATA%\LocalPress.

LocalPress is free software under the GNU General Public License, version 3 or later.
Licences for the bundled components are in the Licenses folder.
