import React from 'react';
import { AbsoluteFill, useCurrentFrame } from 'remotion';
import { easeIn, easeInOut, prog, tw } from '../lib';
import { Backdrop } from '../stage';
import { FileIcon, Headline, MissingArt } from '../ui';

// Loose files and blank artwork drifting at different depths.
const items: { kind: 'file' | 'art'; name?: string; ext?: string; x: number; y: number; z: number; r: number; tint?: string }[] = [
  { kind: 'file', name: 'track01.mp3', ext: 'MP3', x: 300, y: 250, z: 0.9, r: -8, tint: '#e0624f' },
  { kind: 'art', x: 560, y: 760, z: 0.6, r: 6 },
  { kind: 'file', name: 'New Recording 4.m4a', ext: 'M4A', x: 1540, y: 300, z: 1.0, r: 7, tint: '#3d8fe0' },
  { kind: 'file', name: 'Unknown Artist – 04.flac', ext: 'FLAC', x: 1380, y: 800, z: 0.8, r: -5, tint: '#38a169' },
  { kind: 'art', x: 1680, y: 620, z: 0.5, r: -10 },
  { kind: 'file', name: 'final_FINAL (2).wav', ext: 'WAV', x: 220, y: 700, z: 0.75, r: 9, tint: '#9f7aea' },
  { kind: 'art', x: 760, y: 170, z: 0.45, r: 12 },
  { kind: 'file', name: 'track02 (1).mp3', ext: 'MP3', x: 1180, y: 150, z: 0.55, r: -12, tint: '#e0624f' },
  { kind: 'file', name: 'untitled.aiff', ext: 'AIFF', x: 960, y: 880, z: 0.5, r: 4, tint: '#d69e2e' },
  { kind: 'art', x: 110, y: 420, z: 0.4, r: -4 },
  { kind: 'file', name: 'track05.flac', ext: 'FLAC', x: 1790, y: 140, z: 0.42, r: 10, tint: '#38a169' },
  { kind: 'art', x: 1100, y: 640, z: 0.35, r: -14 },
];

export const Problem: React.FC = () => {
  const f = useCurrentFrame();
  const push = tw(f, 0, 360, 1, 1.12, easeInOut);
  const suck = prog(f, 290, 352, easeIn);
  return (
    <AbsoluteFill>
      <Backdrop frame={f} hueA="#3b3b52" hueB="#2a3640" intensity={0.8} />
      <AbsoluteFill style={{ transform: `scale(${push})` }}>
        {items.map((it, i) => {
          const t = f / 60;
          const appear = prog(f, 4 + i * 5, 50 + i * 5);
          const dx = Math.sin(t * 0.6 + i) * 16 * it.z, dy = Math.cos(t * 0.5 + i * 1.7) * 12 * it.z;
          const x = it.x + dx + (960 - it.x) * suck, y = it.y + dy + (540 - it.y) * suck;
          const s = (0.55 + it.z * 0.55) * (1 - suck * 0.85) * (0.9 + appear * 0.1);
          const blur = (1 - it.z) * 5 + suck * 8;
          return (
            <div key={i} style={{
              position: 'absolute', left: x, top: y, transform: `translate(-50%, -50%) scale(${s}) rotate(${it.r + Math.sin(t + i) * 3 + suck * 40}deg)`,
              opacity: appear * (0.45 + it.z * 0.55) * (1 - suck * 0.9), filter: `blur(${blur}px)`,
            }}>
              {it.kind === 'file' ? <FileIcon name={it.name!} ext={it.ext!} size={110} tint={it.tint} /> : (
                <MissingArt size={150} style={{ width: 150, height: 150, borderRadius: 8, boxShadow: '0 20px 40px rgba(0,0,0,0.5)' }} />
              )}
            </div>
          );
        })}
      </AbsoluteFill>
      <AbsoluteFill style={{ alignItems: 'center', justifyContent: 'center' }}>
        <Headline text="Your music. Unorganised." progress={prog(f, 50, 105)} out={prog(f, 270, 320)} size={104}
          style={{ textShadow: '0 4px 40px rgba(0,0,0,0.8)' }} />
      </AbsoluteFill>
    </AbsoluteFill>
  );
};
