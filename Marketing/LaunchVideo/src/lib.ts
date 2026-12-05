import { Easing, interpolate } from 'remotion';

export const FPS = 60;
export const sec = (s: number) => Math.round(s * FPS);

export const FONT = '-apple-system, "SF Pro Display", "SF Pro Text", "Helvetica Neue", Helvetica, Arial, sans-serif';
export const MONO = '"SF Mono", Menlo, monospace';

export const easeOut = Easing.bezier(0.16, 1, 0.3, 1);      // expo-like settle
export const easeInOut = Easing.bezier(0.65, 0, 0.35, 1);
export const easeIn = Easing.bezier(0.7, 0, 0.84, 0);

/** Interpolate over frames with clamping and an easing curve. */
export function tw(frame: number, from: number, to: number, a: number, b: number, easing = easeOut) {
  return interpolate(frame, [from, to], [a, b], { extrapolateLeft: 'clamp', extrapolateRight: 'clamp', easing });
}
/** 0→1 progress between two frames. */
export const prog = (frame: number, from: number, to: number, easing = easeOut) => tw(frame, from, to, 0, 1, easing);

/** Typed text that reveals one character every `speed` frames. */
export function typed(frame: number, start: number, text: string, speed = 3) {
  const n = Math.max(0, Math.min(text.length, Math.floor((frame - start) / speed)));
  return text.slice(0, n);
}

export const colors = {
  bg: '#060608',
  window: '#1c1c1e',
  sidebar: '#232326',
  toolbar: '#1f1f22',
  line: 'rgba(255,255,255,0.08)',
  text: '#f5f5f7',
  secondary: 'rgba(235,235,245,0.6)',
  tertiary: 'rgba(235,235,245,0.32)',
  accent: '#0a84ff',
  violet: '#5c4ddb',
  teal: '#339eb3',
};

export type Album = {
  title: string;
  artist: string;
  colors: [string, string, string];
  motif: 'sun' | 'waves' | 'rings' | 'grid' | 'orb' | 'stripes' | 'peaks' | 'bloom';
};

// Fictional releases with generated artwork.
export const AFTERGLOW: Album = { title: 'Afterglow', artist: 'Nova Reyes', colors: ['#ff8a5c', '#d9406b', '#3b1d5e'], motif: 'sun' };
export const albums: Album[] = [
  AFTERGLOW,
  { title: 'Low Tide', artist: 'The Marrows', colors: ['#7fd6e8', '#2f6fb3', '#0e1c3d'], motif: 'waves' },
  { title: 'Paper Planets', artist: 'Iris Vale', colors: ['#f6e7c8', '#e9a03b', '#c2452d'], motif: 'rings' },
  { title: 'Concrete Bloom', artist: 'Kito', colors: ['#b8f0c5', '#3aa17e', '#123a35'], motif: 'bloom' },
  { title: 'Midnight Transit', artist: 'Sola', colors: ['#8f7bff', '#3a2fa8', '#0b0a2a'], motif: 'grid' },
  { title: 'Golden Static', artist: 'Juno Park', colors: ['#ffe27a', '#f08a24', '#5a2412'], motif: 'stripes' },
  { title: 'Saltwater', artist: 'Harbor Lights', colors: ['#d7f3ff', '#6fb7d8', '#24506b'], motif: 'peaks' },
  { title: 'Neon Garden', artist: 'Mira Okafor', colors: ['#ff7ad9', '#7b3ff2', '#141033'], motif: 'orb' },
  { title: 'Slow Motion', artist: 'Dune Club', colors: ['#ffd2b0', '#e2736a', '#4a2140'], motif: 'waves' },
  { title: 'Northern', artist: 'Eli Brandt', colors: ['#c9fff2', '#4fc1a6', '#163d4a'], motif: 'peaks' },
  { title: 'Velvet Hours', artist: 'Ana Lune', colors: ['#f1b7ff', '#a24bd1', '#2a1145'], motif: 'rings' },
  { title: 'Signal Fire', artist: 'Ostrava', colors: ['#ffb36b', '#e0442f', '#2b0f12'], motif: 'orb' },
];

/** Afterglow's five tracks, before and after the edit. */
export const afterglowTracks = [
  { file: 'track01.mp3', title: 'Golden Hour', time: '3:42' },
  { file: 'track02 (1).mp3', title: 'Sundial', time: '4:05' },
  { file: 'track03_final.wav', title: 'Ember Lines', time: '3:18' },
  { file: 'New Recording 4.m4a', title: 'Hollow Light', time: '4:31' },
  { file: 'track05.flac', title: 'Afterglow', time: '5:02' },
];
