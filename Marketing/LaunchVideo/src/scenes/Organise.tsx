import React from 'react';
import { AbsoluteFill, useCurrentFrame } from 'remotion';
import { AFTERGLOW, colors, easeInOut, FONT, prog, typed } from '../lib';
import { INSPECTOR_W, libraryTiles, LibraryWindow, Sheet, TILE, tilePos } from '../library';
import { Backdrop, Camera, camera } from '../stage';
import { Artwork, Button, Cursor, FieldRow, FileIcon, Group, Headline, MissingArt } from '../ui';

const lerp = (a: number, b: number, p: number) => a + (b - a) * p;

export const Organise: React.FC = () => {
  const f = useCurrentFrame();

  // Camera: wide with the headline, then the grid, then into the inspector, then back out.
  const cam = camera(f, [
    [0, 800, 300, 0.8], [150, 800, 300, 0.8], [230, 840, 360, 1.1],
    [520, 840, 360, 1.1], [600, 1250, 400, 1.42], [705, 1250, 410, 1.42], [775, 800, 460, 1.02],
  ]);

  // Drag in a stack of files.
  const drag = prog(f, 25, 140, easeInOut);
  const dropped = f >= 148;
  const stackX = lerp(-330, 640, drag), stackY = lerp(760, 360, drag);
  const highlight = prog(f, 110, 140) * (1 - prog(f, 150, 175));

  // Marquee-select Afterglow's tracks.
  const mq = prog(f, 265, 330, easeInOut);
  const mqStart = { x: 236, y: 66 };
  const mqEnd = { x: lerp(236, 1060, mq), y: lerp(66, 272, mq) };
  const marquee = f >= 262 && f < 345;

  const sheet = prog(f, 350, 385) * (1 - prog(f, 452, 478));
  const collection = prog(f, 470, 510);
  const inspector = prog(f, 495, 545);

  const committedArtist = f >= 612;
  const tiles = libraryTiles({ organised: false }).map((t, i) => {
    const appear = dropped ? prog(f, 150 + i * 5, 190 + i * 5) : 0;
    const left = tilePos(i).x + TILE;
    const covered = marquee ? (mqEnd.x > tilePos(i).x + 30 && i < 6 ? 1 : 0) : 0;
    const selected = i < 5 ? (f >= 345 ? 1 : covered) : 0;
    const ripple = committedArtist && i < 5 ? prog(f, 612 + i * 6, 630 + i * 6) : 0;
    void left;
    return {
      ...t, appear, selected: f < 750 ? selected : 0,
      subtitle: i < 5 && ripple > 0.5 ? 'Nova Reyes' : t.subtitle,
      flash: i < 5 && committedArtist ? Math.sin(ripple * Math.PI) * 0.7 : 0,
    };
  });

  // Cursor path across the whole scene.
  let cx = stackX + 40, cy = stackY + 30, press = 0;
  if (f >= 140 && f < 262) { const p = prog(f, 170, 255, easeInOut); cx = lerp(680, mqStart.x, p); cy = lerp(390, mqStart.y, p); }
  if (f >= 262 && f < 345) { cx = mqEnd.x; cy = mqEnd.y; press = 1; }
  if (f >= 345) { const p = prog(f, 395, 440, easeInOut); cx = lerp(1060, 990, p); cy = lerp(272, 330, p); press = prog(f, 442, 448) * (1 - prog(f, 450, 458)); }
  if (f >= 470) { const p = prog(f, 520, 570, easeInOut); cx = lerp(990, 1450, p); cy = lerp(330, 380, p); press = 0; }
  if (f >= 640) { const p = prog(f, 640, 700, easeInOut); cx = lerp(1450, 1500, p); cy = lerp(380, 690, p); }

  return (
    <AbsoluteFill>
      <Backdrop frame={f + 800} />
      <Camera cam={cam}>
        <LibraryWindow
          tiles={tiles}
          empty={1 - prog(f, 148, 175)}
          dropHighlight={highlight}
          collection={collection}
          inspectorOpen={inspector}
          inspector={<BulkInspector f={f} />}
          subtitle={dropped ? `${tiles.filter((t) => t.appear > 0.01).length} tracks · ${collection > 0.5 ? 3 : 2} collections` : 'No tracks'}
          status={f > 148 && f < 230 ? 'Importing' : 'LocalPress'}
          statusDetail={f > 148 && f < 230 ? `${Math.min(12, Math.floor((f - 148) / 6) + 1)} of 12 files` : 'Workspace ready'}
          overlay={sheet > 0 ? (
            <Sheet width={460} progress={sheet}>
              <div style={{ display: 'flex', gap: 14, alignItems: 'center', marginBottom: 16 }}>
                <Artwork album={AFTERGLOW} size={44} radius={8} />
                <div><div style={{ fontSize: 17, fontWeight: 650 }}>New Collection</div><div style={{ fontSize: 12.5, color: colors.secondary }}>5 selected tracks</div></div>
              </div>
              <Group>
                <FieldRow label="Name" value={typed(f, 382, 'Afterglow', 4)} placeholder="Collection name" focus={f < 440 ? 1 : 0} caret={f < 440 && f % 40 < 26} />
                <FieldRow label="Type" value="◎ Album" />
                <FieldRow label="Album tag" value="Use name ●" last />
              </Group>
              <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 10, marginTop: 18 }}>
                <Button label="Cancel" /><Button label="Create" primary press={press} />
              </div>
            </Sheet>
          ) : null}
        />
        {/* Marquee */}
        {marquee && (
          <div style={{
            position: 'absolute', left: mqStart.x, top: mqStart.y, width: mqEnd.x - mqStart.x, height: mqEnd.y - mqStart.y,
            background: 'rgba(10,132,255,0.16)', border: '1px solid rgba(10,132,255,0.8)', borderRadius: 2,
          }} />
        )}
        {/* Dragged files */}
        {!dropped && f >= 20 && (
          <div style={{ position: 'absolute', left: stackX, top: stackY, transform: `scale(${1 - prog(f, 128, 148) * 0.4})`, opacity: 1 - prog(f, 136, 148) }}>
            {[2, 1, 0].map((k) => (
              <div key={k} style={{ position: 'absolute', left: k * 14, top: -k * 10, transform: `rotate(${(k - 1) * 7}deg)` }}>
                <FileIcon name={k === 0 ? '12 items' : ''} ext={['MP3', 'FLAC', 'WAV'][k]} size={84} tint={['#e0624f', '#38a169', '#9f7aea'][k]} />
              </div>
            ))}
            <div style={{
              position: 'absolute', left: 92, top: -18, minWidth: 30, height: 30, borderRadius: 15, background: '#ff453a', color: '#fff',
              fontFamily: FONT, fontWeight: 700, fontSize: 16, display: 'flex', alignItems: 'center', justifyContent: 'center', padding: '0 8px',
            }}>12</div>
          </div>
        )}
        {f >= 20 && <Cursor x={cx} y={cy} press={press} />}
      </Camera>

      <AbsoluteFill style={{ alignItems: 'center', paddingTop: 70 }}>
        <Headline text="Everything in its right place." progress={prog(f, 8, 60)} out={prog(f, 140, 180)} size={76} />
      </AbsoluteFill>
    </AbsoluteFill>
  );
};

const BulkInspector: React.FC<{ f: number }> = ({ f }) => {
  const artist = typed(f, 568, 'Nova Reyes', 3);
  const albumArtist = typed(f, 628, 'Nova Reyes', 2);
  const year = typed(f, 668, '2026', 4);
  const focus = f < 568 ? '' : f < 615 ? 'artist' : f < 662 ? 'albumArtist' : f < 700 ? 'year' : '';
  return (
    <div style={{ padding: 18, fontFamily: FONT, width: INSPECTOR_W }}>
      <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 10, marginBottom: 18 }}>
        <div style={{ position: 'relative', width: 150, height: 150 }}>
          <MissingArt size={130} style={{ position: 'absolute', left: 20, top: 0, width: 130, height: 130, borderRadius: 7, opacity: 0.6 }} />
          <Artwork album={AFTERGLOW} size={130} radius={7} style={{ position: 'absolute', left: 0, top: 20 }} />
        </div>
        <div style={{ fontSize: 15, fontWeight: 650 }}>5 Tracks Selected</div>
        <div style={{ fontSize: 12.5, color: colors.secondary }}>Afterglow · Album</div>
      </div>
      <Group title="Details">
        <FieldRow label="Title" value="" placeholder="Mixed values" />
        <FieldRow label="Artist" value={artist} placeholder="Mixed values" focus={focus === 'artist' ? 1 : 0} caret={focus === 'artist'} highlight={f >= 612 ? 1 - prog(f, 612, 660) : 0} />
        <FieldRow label="Album" value="Afterglow" />
        <FieldRow label="Album Artist" value={albumArtist} placeholder="Album artist" focus={focus === 'albumArtist' ? 1 : 0} caret={focus === 'albumArtist'} />
        <FieldRow label="Genre" value="" placeholder="Genre" />
        <FieldRow label="Year" value={year} placeholder="Year" focus={focus === 'year' ? 1 : 0} caret={focus === 'year'} last />
      </Group>
    </div>
  );
};
