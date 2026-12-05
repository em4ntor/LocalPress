import React from 'react';
import { AbsoluteFill, Audio, interpolate, Sequence, staticFile, useCurrentFrame } from 'remotion';
import { colors, sec } from './lib';
import { Finish, STAGE_H, STAGE_W } from './stage';
import { Closing } from './scenes/Closing';
import { Customise } from './scenes/Customise';
import { Integrate } from './scenes/Integrate';
import { Intro } from './scenes/Intro';
import { Organise } from './scenes/Organise';
import { Problem } from './scenes/Problem';

export const DURATION = sec(55);
const OVERLAP = 18; // cross-fade frames

// Scene starts follow the storyboard and land on the soundtrack's beats.
const scenes: [number, number, React.FC][] = [
  [0, 6, Problem],
  [6, 12, Intro],
  [12, 25, Organise],
  [25, 37, Customise],
  [37, 48, Integrate],
  [48, 55, Closing],
];

/** The outgoing scene stays on top and dissolves into the next one. */
const FadeOut: React.FC<{ children: React.ReactNode; length: number; last: boolean }> = ({ children, length, last }) => {
  const f = useCurrentFrame();
  const o = last ? 1 : interpolate(f, [length - OVERLAP, length], [1, 0], { extrapolateLeft: 'clamp', extrapolateRight: 'clamp' });
  return <AbsoluteFill style={{ opacity: o }}>{children}</AbsoluteFill>;
};

export const Launch: React.FC = () => (
  <AbsoluteFill style={{ background: colors.bg }}>
    {/* Everything is laid out on a 1920×1080 stage and drawn at 2× for 4K. */}
    <div style={{ width: STAGE_W, height: STAGE_H, zoom: 2, position: 'relative', overflow: 'hidden' }}>
      {scenes.map(([start, end, Scene], i) => {
        const last = i === scenes.length - 1;
        const length = sec(end) - sec(start) + (last ? 0 : OVERLAP);
        return (
          <Sequence key={i} from={sec(start)} durationInFrames={length} layout="none">
            <div style={{ position: 'absolute', inset: 0, zIndex: scenes.length - i }}>
              <FadeOut length={length} last={last}><Scene /></FadeOut>
            </div>
          </Sequence>
        );
      })}
      <div style={{ position: "absolute", inset: 0, zIndex: 20 }}><Finish /></div>
    </div>
    <Audio src={staticFile('soundtrack.wav')} />
  </AbsoluteFill>
);
