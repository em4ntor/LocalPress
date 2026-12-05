import React from 'react';
import { AbsoluteFill, useCurrentFrame } from 'remotion';
import { AFTERGLOW, afterglowTracks, albums, colors, easeInOut, FONT, prog } from '../lib';
import { libraryTiles, LibraryWindow, Sheet } from '../library';
import { Backdrop, Camera, camera, WIN_H, WIN_W } from '../stage';
import { Artwork, Button, Cursor, Group, Headline, MacWindow, TrafficLights } from '../ui';

const lerp = (a: number, b: number, p: number) => a + (b - a) * p;

export const Integrate: React.FC = () => {
  const f = useCurrentFrame();
  const cam = camera(f, [[0, 800, 255, 1.05], [150, 800, 255, 1.05], [215, 780, 450, 1.15], [380, 780, 450, 1.15]]);
  const sheet = prog(f, 40, 80) * (1 - prog(f, 178, 205));
  const press = prog(f, 162, 167) * (1 - prog(f, 170, 176));
  const sent = (i: number) => prog(f, 225 + i * 26, 245 + i * 26);
  const done = Math.min(5, Math.max(0, Math.floor((f - 225) / 26) + 1));

  // Collection view: Afterglow's five tracks.
  const tiles = libraryTiles({ organised: true, artFixed: [2, 3, 4], renamed: true }).slice(0, 5).map((t, i) => ({
    ...t, title: afterglowTracks[i].title, check: f >= 225 ? sent(i) : 0,
  }));

  // Hand-off: LocalPress slides away, Music comes forward.
  const swap = prog(f, 372, 450, easeInOut);
  const musicCam = 0.86 + prog(f, 420, 660, easeInOut) * 0.12;

  let cx = 980, cy = 560;
  if (f >= 90) { const p = prog(f, 95, 155, easeInOut); cx = lerp(980, 962, p); cy = lerp(560, 380, p); }

  return (
    <AbsoluteFill>
      <Backdrop frame={f + 2300} hueA="#c2304f" hueB="#5c4ddb" intensity={0.85} />

      <AbsoluteFill style={{ opacity: 1 - swap * 0.9, transform: `translateX(${-swap * 520}px) scale(${1 - swap * 0.25})`, filter: `blur(${swap * 6}px)` }}>
        <Camera cam={cam}>
          <LibraryWindow
            tiles={tiles}
            title="Afterglow" subtitle="Album · 5 tracks · 21 minutes"
            sidebarActive="Afterglow" collection={1}
            status={f >= 205 && f < 380 ? (done >= 5 ? 'Sent to Music' : 'Sending to Music') : 'LocalPress'}
            statusDetail={f >= 205 ? `${done} of 5 · verified` : 'Workspace ready'}
            progress={f >= 205 && f < 360 ? Math.min(1, (f - 205) / 150) : undefined}
            overlay={sheet > 0 ? (
              <Sheet width={500} progress={sheet}>
                <div style={{ fontSize: 17, fontWeight: 650 }}>Send or Export 5 Tracks</div>
                <div style={{ fontSize: 12.5, color: colors.secondary, marginBottom: 16 }}>Golden Hour, Sundial, Ember Lines and 2 more</div>
                <Group>
                  <div style={{ padding: '12px 14px', fontSize: 13.5, display: 'flex', flexDirection: 'column', gap: 9 }}>
                    <span style={{ color: colors.secondary }}>Destination</span>
                    {['Apple Music', 'Folder', 'Folder and Music'].map((d, i) => (
                      <span key={d} style={{ display: 'flex', alignItems: 'center', gap: 9 }}>
                        <span style={{ width: 15, height: 15, borderRadius: 8, background: i === 0 ? colors.accent : 'rgba(255,255,255,0.12)', boxShadow: i === 0 ? 'inset 0 0 0 4.5px #0a84ff, inset 0 0 0 8px #fff' : undefined }} />
                        {d}
                      </span>
                    ))}
                  </div>
                </Group>
                <Group title="Review" style={{ marginTop: 16 }}>
                  <div style={{ display: 'flex', alignItems: 'center', gap: 9, height: 38, padding: '0 14px', fontSize: 13.5 }}><span style={{ color: '#30d158', fontWeight: 800 }}>✓</span>Metadata checks passed</div>
                </Group>
                <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 10, marginTop: 18 }}>
                  <Button label="Cancel" /><Button label="Send to Music" primary press={press} />
                </div>
              </Sheet>
            ) : null}
          />
          {f < 215 && f >= 60 && <Cursor x={cx} y={cy} press={press} />}
        </Camera>
      </AbsoluteFill>

      {swap > 0 && (
        <AbsoluteFill style={{
          alignItems: 'center', justifyContent: 'center', opacity: swap,
          transform: `translateX(${(1 - swap) * 700}px) scale(${musicCam}) rotateY(${(1 - swap) * -12}deg)`,
        }}>
          <MusicWindow f={f} />
        </AbsoluteFill>
      )}

      <AbsoluteFill style={{ alignItems: 'center', paddingTop: 70 }}>
        <Headline text="Straight into Apple Music." progress={prog(f, 8, 60)} out={prog(f, 150, 185)} size={76} />
      </AbsoluteFill>
    </AbsoluteFill>
  );
};

/** A generic music library window showing the imported album. */
const MusicWindow: React.FC<{ f: number }> = ({ f }) => (
  <MacWindow width={WIN_W} height={WIN_H} style={{ background: '#1b1b1d' }}>
    <div style={{ position: 'absolute', left: 0, top: 0, bottom: 0, width: 220, background: '#222225', borderRight: `1px solid ${colors.line}`, padding: '58px 0 0', fontSize: 13.5 }}>
      <div style={{ position: 'absolute', top: 18, left: 20 }}><TrafficLights /></div>
      <div style={{ fontSize: 11, fontWeight: 600, color: colors.tertiary, padding: '0 20px 6px' }}>Library</div>
      {['Recently Added', 'Artists', 'Albums', 'Songs'].map((l, i) => (
        <div key={l} style={{ margin: '0 10px', padding: '5px 10px', borderRadius: 7, background: i === 0 ? 'rgba(255,255,255,0.1)' : undefined, color: colors.text }}>{l}</div>
      ))}
    </div>
    <div style={{ position: 'absolute', left: 220, right: 0, top: 0, bottom: 0, padding: '56px 56px 0', fontFamily: FONT }}>
      <div style={{ display: 'flex', gap: 40, alignItems: 'flex-end' }}>
        <div style={{ transform: `scale(${0.9 + prog(f, 400, 470) * 0.1})`, opacity: prog(f, 395, 450) }}>
          <Artwork album={AFTERGLOW} size={300} radius={10} />
        </div>
        <div style={{ paddingBottom: 6 }}>
          <div style={{ fontSize: 40, fontWeight: 700, letterSpacing: '-0.02em', opacity: prog(f, 420, 470) }}>Afterglow</div>
          <div style={{ fontSize: 26, color: '#ff5d7a', marginTop: 4, opacity: prog(f, 430, 480) }}>Nova Reyes</div>
          <div style={{ fontSize: 14, color: colors.secondary, marginTop: 10, opacity: prog(f, 440, 490) }}>DREAM POP · 2026</div>
          <div style={{ display: 'flex', gap: 12, marginTop: 24, opacity: prog(f, 450, 500) }}>
            <Button label="▶  Play" style={{ background: '#ff375f', padding: '8px 26px' }} /><Button label="⤨  Shuffle" style={{ padding: '8px 22px' }} />
          </div>
        </div>
      </div>
      <div style={{ marginTop: 34 }}>
        {afterglowTracks.map((t, i) => {
          const a = prog(f, 470 + i * 14, 510 + i * 14);
          return (
            <div key={t.title} style={{
              display: 'flex', alignItems: 'center', height: 46, borderTop: `1px solid ${colors.line}`, fontSize: 15,
              opacity: a, transform: `translateY(${(1 - a) * 14}px)`, background: i === 0 && f > 590 ? `rgba(255,255,255,${prog(f, 590, 620) * 0.06})` : undefined,
            }}>
              <span style={{ width: 40, color: colors.tertiary, textAlign: 'center' }}>{i + 1}</span>
              <span style={{ flex: 1 }}>{t.title}</span>
              <span style={{ color: colors.secondary, width: 80, textAlign: 'right', paddingRight: 12 }}>{t.time}</span>
            </div>
          );
        })}
      </div>
      <div style={{ position: 'absolute', right: 56, top: 64, display: 'flex', gap: 10, opacity: prog(f, 560, 600) }}>
        {albums.slice(1, 4).map((a, i) => <Artwork key={i} album={a} size={64} radius={5} />)}
      </div>
    </div>
  </MacWindow>
);
