import React from 'react';
import { AbsoluteFill, useCurrentFrame } from 'remotion';
import { albums, colors, easeIn, easeInOut, FONT, prog } from '../lib';
import { Backdrop } from '../stage';
import { Artwork, Gradient, PressMark } from '../ui';

// Covers burst outwards past the camera as the logo resolves.
const covers = Array.from({ length: 18 }).map((_, i) => {
  const angle = (i / 18) * Math.PI * 2 + (i % 2) * 0.3;
  const radius = 260 + (i % 3) * 120;
  return { album: albums[i % albums.length], angle, radius, depth: (i % 3) * 0.25 };
});

export const Closing: React.FC = () => {
  const f = useCurrentFrame();
  const burst = prog(f, 0, 230, easeInOut);
  const mark = prog(f, 45, 125);
  const word = prog(f, 95, 155);
  const tag = prog(f, 160, 220);
  const fade = prog(f, 360, 418, easeIn);
  return (
    <AbsoluteFill style={{ background: colors.bg }}>
      <Backdrop frame={f + 3000} intensity={0.7 * (1 - fade)} />
      <AbsoluteFill style={{ perspective: 1200 }}>
        {covers.map((c, i) => {
          const r = c.radius * (1.35 + burst * 2.2);
          const z = -300 + burst * (1000 + c.depth * 600);
          const x = Math.cos(c.angle + burst * 0.5) * r, y = Math.sin(c.angle + burst * 0.5) * r * 0.62;
          return (
            <div key={i} style={{
              position: 'absolute', left: 960 - 90, top: 540 - 90,
              transform: `translate3d(${x}px, ${y}px, ${z}px) rotateY(${x / 30}deg) rotateX(${-y / 30}deg)`,
              opacity: prog(f, 0, 16) * (1 - prog(f, 110, 190)), filter: `blur(${burst * 3}px)`,
            }}>
              <Artwork album={c.album} size={180} radius={8} />
            </div>
          );
        })}
      </AbsoluteFill>
      <AbsoluteFill style={{ alignItems: 'center', justifyContent: 'center', flexDirection: 'column', fontFamily: FONT, opacity: 1 - fade }}>
        <div style={{ transform: `scale(${0.75 + mark * 0.25})`, opacity: mark, filter: `blur(${(1 - mark) * 10}px)` }}>
          <PressMark size={170} glow={0.6 + Math.sin(f / 25) * 0.12} ring={prog(f, 45, 150)} />
        </div>
        <div style={{
          marginTop: 40, fontSize: 104, fontWeight: 700, letterSpacing: '-0.03em', color: colors.text,
          opacity: word, transform: `translateY(${(1 - word) * 20}px)`, filter: `blur(${(1 - word) * 10}px)`,
        }}>LocalPress</div>
        <div style={{
          marginTop: 14, fontSize: 40, fontWeight: 500, letterSpacing: '-0.01em', color: colors.secondary,
          opacity: tag, transform: `translateY(${(1 - tag) * 14}px)`, filter: `blur(${(1 - tag) * 8}px)`,
        }}>Your music. <Gradient>Your way.</Gradient></div>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};
