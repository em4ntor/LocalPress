import React from 'react';
import { AbsoluteFill, interpolate } from 'remotion';
import { colors, easeInOut } from './lib';

export const STAGE_W = 1920;
export const STAGE_H = 1080;
export const WIN_W = 1600;
export const WIN_H = 920;

export type CamKey = [frame: number, fx: number, fy: number, scale: number];

/** Camera position at `frame`, eased between keyframes (window coordinates). */
export function camera(frame: number, keys: CamKey[]) {
  if (frame <= keys[0][0]) return keys[0];
  for (let i = 0; i < keys.length - 1; i++) {
    const [f0, x0, y0, s0] = keys[i];
    const [f1, x1, y1, s1] = keys[i + 1];
    if (frame <= f1) {
      const p = interpolate(frame, [f0, f1], [0, 1], { easing: easeInOut, extrapolateLeft: 'clamp', extrapolateRight: 'clamp' });
      // Interpolate scale geometrically so zooms feel even.
      return [frame, x0 + (x1 - x0) * p, y0 + (y1 - y0) * p, s0 * Math.pow(s1 / s0, p)] as CamKey;
    }
  }
  return keys[keys.length - 1];
}

/** Places window-space content so that (fx, fy) sits at the stage centre at `scale`. */
export const Camera: React.FC<{ cam: CamKey; children: React.ReactNode; tilt?: number }> = ({ cam, children, tilt = 0 }) => {
  const [, fx, fy, s] = cam;
  return (
    <AbsoluteFill style={{ perspective: 2400 }}>
      <div style={{
        position: 'absolute', left: 0, top: 0, width: WIN_W, height: WIN_H,
        transform: `translate(${STAGE_W / 2}px, ${STAGE_H / 2}px) rotateX(${tilt}deg) scale(${s}) translate(${-fx}px, ${-fy}px)`,
        transformOrigin: '0 0',
      }}>
        {children}
      </div>
    </AbsoluteFill>
  );
};

/** Deep backdrop with two slow colour glows. */
export const Backdrop: React.FC<{ frame: number; hueA?: string; hueB?: string; intensity?: number }> = ({
  frame, hueA = colors.violet, hueB = colors.teal, intensity = 1,
}) => {
  const t = frame / 60;
  const ax = 30 + Math.sin(t * 0.35) * 8, ay = 35 + Math.cos(t * 0.3) * 6;
  const bx = 70 + Math.cos(t * 0.28) * 8, by = 68 + Math.sin(t * 0.33) * 6;
  return (
    <AbsoluteFill style={{
      background: `radial-gradient(60% 70% at ${ax}% ${ay}%, ${hueA}${hex(0.32 * intensity)} 0%, transparent 70%),
                   radial-gradient(55% 65% at ${bx}% ${by}%, ${hueB}${hex(0.26 * intensity)} 0%, transparent 70%), ${colors.bg}`,
    }} />
  );
};
const hex = (a: number) => Math.round(Math.max(0, Math.min(1, a)) * 255).toString(16).padStart(2, '0');

/** Grain and vignette laid over every scene. */
export const Finish: React.FC = () => (
  <AbsoluteFill style={{ pointerEvents: 'none', background: 'radial-gradient(120% 90% at 50% 50%, transparent 55%, rgba(0,0,0,0.55) 100%)' }} />
);
