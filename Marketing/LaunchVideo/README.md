# LocalPress launch film

A 55-second, 4K 60 fps product film rendered with Remotion. The interface is redrawn as vector UI; albums, artists and artwork are fictional. The soundtrack is synthesised by `scripts/soundtrack.mjs` (120 BPM, so scene cuts at 6, 12, 25, 37 and 48 s land on beats).

```sh
npm install
npm run music     # writes public/soundtrack.wav
npm run studio    # preview and scrub
npm run render    # out/LocalPress-Launch-4K60.mp4
```

Scenes live in `src/scenes/`, shared UI in `src/ui.tsx` and `src/library.tsx`. `node scripts/stills.mjs <dir> <seconds…>` renders quarter-size review stills.
