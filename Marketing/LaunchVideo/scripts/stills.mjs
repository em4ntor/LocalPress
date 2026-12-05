// Renders review stills: node scripts/stills.mjs <outDir> <seconds...>
import { bundle } from '@remotion/bundler';
import { renderStill, selectComposition } from '@remotion/renderer';
import path from 'node:path';

const [out, ...times] = process.argv.slice(2);
const serveUrl = await bundle({ entryPoint: path.resolve('src/index.ts') });
const composition = await selectComposition({ serveUrl, id: 'Launch' });
for (const t of times) {
  const frame = Math.min(composition.durationInFrames - 1, Math.round(Number(t) * 60));
  await renderStill({ serveUrl, composition, frame, output: path.join(out, `f${String(frame).padStart(4, '0')}.jpg`), imageFormat: 'jpeg', scale: 0.25 });
  console.log('rendered', t);
}
