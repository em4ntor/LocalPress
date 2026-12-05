on run argv
    set trackID to item 1 of argv
    set coverFile to POSIX file (item 2 of argv)
    if (item 3 of argv) is "png" then
        set coverBytes to read coverFile as «class PNGf»
    else
        set coverBytes to read coverFile as JPEG picture
    end if
    tell application id "com.apple.Music"
        set matches to (every file track of library playlist 1 whose persistent ID is trackID)
        if (count of matches) is not 1 then error "Could not locate the selected Music entry."
        set targetTrack to item 1 of matches
        set data of artwork 1 of targetTrack to coverBytes
        if (count of artworks of targetTrack) is 0 then error "Music could not confirm the cover."
    end tell
end run
