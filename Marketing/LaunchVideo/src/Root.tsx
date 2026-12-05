import React from 'react';
import { Composition } from 'remotion';
import { Launch, DURATION } from './Launch';
import { FPS } from './lib';

export const Root: React.FC = () => (
  <Composition id="Launch" component={Launch} durationInFrames={DURATION} fps={FPS} width={3840} height={2160} />
);
