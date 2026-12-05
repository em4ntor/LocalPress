import React from 'react';
import { AbsoluteFill, useCurrentFrame } from 'remotion';
import { AFTERGLOW, albums, colors, easeInOut, FONT, prog, typed } from '../lib';
import { INSPECTOR_W, libraryTiles, LibraryWindow, Sheet } from '../library';
import { Backdrop, Camera, camera } from '../stage';
import { Artwork, Button, Cursor, FieldRow, Group, Headline } from '../ui';

const lerp = (a: number, b: number, p: number) => a + (b - a) * p;

export const Customise: React.FC = () => {
  const f = useCurrentFrame();
  const show = prog(f, 120, 175);

  const cam = camera(f, [
    [120, 1430, 250, 1.75], [262, 1430, 250, 1.75], [330, 720, 330, 1.12], [350, 720, 330, 1.12],
    [400, 800, 330, 1.45], [470, 800, 330, 1.45], [520, 1430, 440, 1.9], [660, 1430, 470, 1.9], [720, 1100, 470, 1.3],
  ]);

  // Drag a cover image onto the inspector's artwork.
  const drag = prog(f, 150, 248, easeInOut);
  const imgX = lerp(1900, 1370, drag), imgY = lerp(560, 140, drag);
  const dropped = f >= 258;
  const pop = prog(f, 258, 300);

  const editor = prog(f, 345, 380) * (1 - prog(f, 462, 486));
  const zoom = 1 + prog(f, 392, 450, easeInOut) * 0.38;
  const applyPress = prog(f, 452, 458) * (1 - prog(f, 460, 466));
  const single = f >= 486;
  const renamed = f >= 566;

  const tiles = libraryTiles({ organised: true, artFixed: [], renamed }).map((t, i) => {
    const flip = [2, 3, 4].includes(i) ? prog(f, 268 + (i - 2) * 9, 300 + (i - 2) * 9, easeInOut) : 0;
    return {
      ...t,
      album: [2, 3, 4].includes(i) ? (flip >= 0.5 ? AFTERGLOW : null) : t.album,
      flip,
      selected: single ? (i === 2 ? 1 : 0) : [2, 3, 4].includes(i) ? 1 : 0,
    };
  });

  let cx = imgX + 60, cy = imgY + 60, press = f >= 150 && f < 258 ? 1 : 0;
  if (f >= 258) { const p = prog(f, 400, 440, easeInOut); cx = lerp(1410, 634, p); cy = lerp(200, 515, p); press = 0; }
  if (f >= 392 && f < 452) { cx = lerp(634, 728, prog(f, 392, 450, easeInOut)); cy = 515; press = 1; }
  if (f >= 450) { const p = prog(f, 450, 456, easeInOut); cx = lerp(728, 1030, p); cy = lerp(515, 567, p); press = applyPress; }
  if (f >= 486) { const p = prog(f, 486, 518, easeInOut); cx = lerp(1030, 1500, p); cy = lerp(567, 372, p); press = prog(f, 518, 522) * (1 - prog(f, 524, 530)); }
  if (f >= 570) { const p = prog(f, 570, 590, easeInOut); cx = 1500; cy = lerp(372, 524, p); press = prog(f, 590, 594) * (1 - prog(f, 596, 600)); }

  return (
    <AbsoluteFill>
      <Backdrop frame={f + 1600} hueA="#7a3d8f" hueB="#c0603a" intensity={0.9} />

      {/* Opening: a slow parade of covers behind the headline */}
      <AbsoluteFill style={{ opacity: 1 - show, perspective: 1600 }}>
        {[albums[7], AFTERGLOW, albums[2], albums[1], albums[5]].map((a, i) => {
          const x = (i - 2) * 330 - f * 1.2 + 120;
          return (
            <div key={i} style={{
              position: 'absolute', left: 960 + x - 170, top: 540 - 170,
              transform: `rotateY(${-x / 18}deg) translateZ(${-Math.abs(x) * 0.6}px)`, opacity: 0.55, filter: 'blur(1.5px)',
            }}>
              <Artwork album={a} size={340} radius={12} />
            </div>
          );
        })}
        <AbsoluteFill style={{ background: 'radial-gradient(50% 50% at 50% 50%, rgba(0,0,0,0.55), transparent 80%)' }} />
        <AbsoluteFill style={{ alignItems: 'center', justifyContent: 'center' }}>
          <Headline text="Make it yours." progress={prog(f, 6, 60)} out={prog(f, 105, 135)} size={128}
            style={{ textShadow: '0 6px 50px rgba(0,0,0,0.7)' }} />
        </AbsoluteFill>
      </AbsoluteFill>

      {show > 0 && (
        <AbsoluteFill style={{ opacity: show, transform: `scale(${1.06 - show * 0.06})` }}>
          <Camera cam={cam}>
            <LibraryWindow
              tiles={tiles}
              collection={1}
              sidebarActive="All Tracks"
              inspectorOpen={1}
              inspector={single ? <TrackInspector f={f} /> : <ArtInspector dropped={dropped} pop={pop} highlight={prog(f, 222, 248) * (1 - prog(f, 258, 270))} />}
              overlay={editor > 0 ? (
                <Sheet width={620} progress={editor}>
                  <div style={{ fontSize: 17, fontWeight: 650 }}>Edit Artwork</div>
                  <div style={{ fontSize: 12.5, color: colors.secondary, marginBottom: 16 }}>3000 × 3000 pixels{zoom > 1.01 ? ' (cropped)' : ''}</div>
                  <div style={{ display: 'flex', gap: 22, alignItems: 'flex-end' }}>
                    <div style={{ width: 300, height: 300, borderRadius: 10, overflow: 'hidden', boxShadow: '0 14px 30px rgba(0,0,0,0.45)' }}>
                      <div style={{ transform: `scale(${zoom}) translate(${(zoom - 1) * -12}px, ${(zoom - 1) * 30}px)` }}><Artwork album={AFTERGLOW} size={300} radius={0} shadow={false} /></div>
                    </div>
                    <div style={{ display: 'flex', flexDirection: 'column', gap: 12, alignItems: 'center', fontSize: 11, color: colors.secondary }}>
                      <div style={{ width: 96, height: 96, borderRadius: 5, overflow: 'hidden' }}><div style={{ transform: `scale(${zoom}) translate(${(zoom - 1) * -4}px, ${(zoom - 1) * 10}px)` }}><Artwork album={AFTERGLOW} size={96} radius={0} shadow={false} /></div></div>Grid
                      <div style={{ width: 32, height: 32, borderRadius: 3, overflow: 'hidden' }}><Artwork album={AFTERGLOW} size={32} radius={0} shadow={false} /></div>List
                    </div>
                  </div>
                  <Group style={{ marginTop: 18 }}>
                    <FieldRow label="Crop to square" value="●" />
                    <div style={{ display: 'flex', alignItems: 'center', height: 38, padding: '0 14px', fontSize: 13.5 }}>
                      <span style={{ width: 104 }}>Zoom</span>
                      <div style={{ flex: 1, height: 4, borderRadius: 2, background: 'rgba(255,255,255,0.15)', position: 'relative' }}>
                        <div style={{ position: 'absolute', left: 0, width: `${(zoom - 1) / 0.38 * 22}%`, height: 4, borderRadius: 2, background: colors.accent }} />
                        <div style={{ position: 'absolute', left: `${(zoom - 1) / 0.38 * 22}%`, top: -8, width: 20, height: 20, marginLeft: -10, borderRadius: 10, background: '#f0f0f2', boxShadow: '0 2px 5px rgba(0,0,0,0.4)' }} />
                      </div>
                    </div>
                  </Group>
                  <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 10, marginTop: 18 }}>
                    <Button label="Cancel" /><Button label="Apply Artwork" primary press={applyPress} />
                  </div>
                </Sheet>
              ) : null}
            />
            {/* The cover image being dragged in */}
            {f >= 150 && !dropped && (
              <div style={{ position: 'absolute', left: imgX, top: imgY, transform: `rotate(${(1 - drag) * 8}deg) scale(${1 - prog(f, 236, 258) * 0.25})`, opacity: 1 - prog(f, 248, 258) }}>
                <Artwork album={AFTERGLOW} size={130} radius={6} style={{ border: '4px solid #fff' }} />
                <div style={{ fontFamily: FONT, fontSize: 12, color: '#fff', textAlign: 'center', marginTop: 6 }}>afterglow-cover.png</div>
              </div>
            )}
            {f >= 150 && <Cursor x={cx} y={cy} press={press} />}
          </Camera>
        </AbsoluteFill>
      )}
    </AbsoluteFill>
  );
};

const ArtInspector: React.FC<{ dropped: boolean; pop: number; highlight: number }> = ({ dropped, pop, highlight }) => (
  <div style={{ padding: 18, fontFamily: FONT, width: INSPECTOR_W }}>
    <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 10, marginBottom: 18 }}>
      <div style={{ position: 'relative', transform: `scale(${dropped ? 1 + Math.sin(pop * Math.PI) * 0.06 : 1})` }}>
        <Artwork album={dropped ? AFTERGLOW : null} size={190} radius={9} />
        {highlight > 0 && <div style={{ position: 'absolute', inset: 3, borderRadius: 8, border: `3px solid ${colors.accent}`, background: 'rgba(10,132,255,0.1)', opacity: highlight }} />}
      </div>
      <div style={{ fontSize: 15, fontWeight: 650 }}>3 Tracks Selected</div>
      <div style={{ fontSize: 12.5, color: colors.secondary }}>Nova Reyes — Afterglow</div>
      <div style={{ display: 'flex', gap: 8 }}><Button label="Choose Image…" style={{ fontSize: 11.5, padding: '3px 10px' }} /><Button label="Artwork ▾" style={{ fontSize: 11.5, padding: '3px 10px' }} /></div>
    </div>
    <Group title="Details">
      <FieldRow label="Title" value="" placeholder="Mixed values" />
      <FieldRow label="Artist" value="Nova Reyes" />
      <FieldRow label="Album" value="Afterglow" last />
    </Group>
  </div>
);

const TrackInspector: React.FC<{ f: number }> = ({ f }) => {
  const selecting = f >= 524 && f < 534;
  const title = f < 534 ? 'track03_final' : typed(f, 534, 'Ember Lines', 3);
  const genre = typed(f, 600, 'Dream Pop', 3);
  const focus = f >= 520 && f < 570 ? 'title' : f >= 594 && f < 650 ? 'genre' : '';
  return (
    <div style={{ padding: 18, fontFamily: FONT, width: INSPECTOR_W }}>
      <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 10, marginBottom: 18 }}>
        <Artwork album={AFTERGLOW} size={190} radius={9} />
        <div style={{ fontSize: 15, fontWeight: 650 }}>{f < 566 ? 'track03_final' : 'Ember Lines'}</div>
        <div style={{ fontSize: 12.5, color: colors.secondary }}>Nova Reyes — Afterglow</div>
      </div>
      <Group title="Details">
        <div style={{ position: 'relative' }}>
          <FieldRow label="Title" value={title} focus={focus === 'title' ? 1 : 0} caret={focus === 'title' && !selecting} />
          {selecting && <div style={{ position: 'absolute', right: 20, top: 9, width: 98, height: 20, background: 'rgba(10,132,255,0.45)', borderRadius: 3 }} />}
        </div>
        <FieldRow label="Artist" value="Nova Reyes" />
        <FieldRow label="Album" value="Afterglow" />
        <FieldRow label="Album Artist" value="Nova Reyes" />
        <FieldRow label="Genre" value={genre} placeholder="Genre" focus={focus === 'genre' ? 1 : 0} caret={focus === 'genre'} />
        <FieldRow label="Year" value="2026" last />
      </Group>
    </div>
  );
};
