// Executed by macOS JavaScript for Automation. User values arrive as JSON in argv.
function run(argv) {
    const music = Application("com.apple.Music");
    const args = JSON.parse(argv[0]);
    const library = music.libraryPlaylists[0].fileTracks;
    const fields = {TITLE: "name", ARTIST: "artist", ALBUM: "album", ALBUMARTIST: "albumArtist", GENRE: "genre"};
    function entry(track) {
        const tags = {};
        for (const key of Object.keys(fields)) tags[key] = track[fields[key]]() || "";
        return {id: track.persistentID(), tags: tags};
    }
    if (args.action === "search") {
        const found = library.whose({name: {_contains: args.query}})();
        return JSON.stringify(found.slice(0, 40).map(entry));
    }
    const found = library.whose({persistentID: args.id})();
    if (found.length !== 1) throw Error("This Music entry is no longer available.");
    const track = found[0];
    const current = entry(track);
    for (const key of Object.keys(fields)) {
        if (args.tags[key] !== args.before[key] && current.tags[key] !== args.before[key]) {
            throw Error("This entry changed in Music. Search again before saving.");
        }
    }
    for (const key of Object.keys(fields)) {
        if (args.tags[key] !== args.before[key]) track[fields[key]] = args.tags[key];
    }
    const saved = entry(track);
    for (const key of Object.keys(fields)) {
        if (args.tags[key] !== args.before[key] && saved.tags[key] !== args.tags[key])
            throw Error("Music did not confirm every change. Reload the entry to review.");
    }
    return JSON.stringify([saved]);
}
