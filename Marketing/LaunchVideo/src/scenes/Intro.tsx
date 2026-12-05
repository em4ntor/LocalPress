import React from 'react';
import { AbsoluteFill, useCurrentFrame } from 'remotion';
import { easeInOut, FONT, prog } from '../lib';
import { libraryTiles, LibraryWindow } from '../library';
import { Backdrop, Camera, camera } from '../stage';
import { Gradient, Headline, PressMark } from '../ui';

export const Intro: React.FC = () => {
  const f = useCurrentFrame();
  const bloom = 1 - prog(f, 0, 50);
  const mark = prog(f, 8, 80);
  const lift = prog(f, 160, 240, easeInOut);
  const win = prog(f, 175, 285);
  const cam = camera(f, [[175, 800, 330, 0.62], [285, 800, 430, 0.74], [380, 800, 440, 0.8]]);
  const tiles = libraryTiles({ organised: true, artFixed: [2, 3, 4], renamed: true }).map((t, i) => ({
    ...t, appear: prog(f, 200 + i * 3, 250 + i * 3),
    title: i < 5 ? ['Golden Hour', 'Sundial', 'Ember Lines', 'Hollow Light', 'Afterglow'][i] : t.title,
  }));
  return (
    <AbsoluteFill>
      <Backdrop frame={f + 400} intensity={0.6 + mark * 0.5} />
      <AbsoluteFill style={{ background: `radial-gradient(40% 40% at 50% 50%, rgba(150,160,255,${bloom * 0.35}), transparent 70%)` }} />

      {/* The app window rises from below */}
      {win > 0 && (
        <div style={{ position: 'absolute', inset: 0, opacity: win, transform: `translateY(${(1 - win) * 380}px)` }}>
          <Camera cam={cam} tilt={(1 - win) * 26}>
            <LibraryWindow tiles={tiles} collection={1} />
          </Camera>
        </div>
      )}

      {/* Mark and name */}
      <AbsoluteFill style={{
        alignItems: 'center', justifyContent: 'center', flexDirection: 'column', gap: 46,
        transform: `translateY(${-lift * 330}px) scale(${1 - lift * 0.45})`, opacity: 1 - prog(f, 255, 300),
      }}>
        <div style={{ transform: `scale(${0.6 + mark * 0.4})`, opacity: mark, filter: `blur(${(1 - mark) * 12}px)` }}>
          <PressMark size={200} glow={0.5 + Math.sin(f / 22) * 0.1} ring={prog(f, 10, 110)} />
        </div>
        <Headline progress={prog(f, 55, 120)} out={0} size={112} style={{ fontFamily: FONT }}
          text={<>Meet <Gradient>LocalPress.</Gradient></>} />
      </AbsoluteFill>
    </AbsoluteFill>
  );
};
