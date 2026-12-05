import React from 'react';
import { Album, AFTERGLOW, afterglowTracks, albums, colors, FONT } from './lib';
import { WIN_H, WIN_W } from './stage';
import { MacWindow, PlayerBar, Sidebar, Tile, Toolbar, TrafficLights, NoteGlyph } from './ui';

export const SIDEBAR = 220;
export const TILE = 140;
export const INSPECTOR_W = 330;
const GAP_X = 24, GAP_Y = 24, PAD_X = 32, PAD_Y = 80;

/** Top-left of grid tile `i` in window coordinates. */
export function tilePos(i: number) {
  const col = i % 6, row = Math.floor(i / 6);
  return { x: SIDEBAR + PAD_X + col * (TILE + GAP_X), y: PAD_Y + row * (TILE + 46 + GAP_Y) };
}

export type TileState = {
  album: Album | null; title: string; subtitle: string;
  appear?: number; selected?: number; flash?: number; check?: number; flip?: number; dim?: number;
};

/** The workspace's twelve tracks: Afterglow's five (three without artwork) and seven singles. */
export function libraryTiles(opts: { organised?: boolean; artFixed?: number[]; renamed?: boolean } = {}): TileState[] {
  const tiles: TileState[] = afterglowTracks.map((t, i) => ({
    album: i < 2 || opts.artFixed?.includes(i) ? AFTERGLOW : null,
    title: opts.renamed && i === 2 ? t.title : t.file,
    subtitle: opts.organised ? 'Nova Reyes' : 'Unknown Artist',
  }));
  for (let i = 1; i <= 7; i++) tiles.push({ album: albums[i], title: albums[i].title, subtitle: albums[i].artist });
  return tiles;
}

export const LibraryWindow: React.FC<{
  tiles: TileState[];
  title?: string; subtitle?: string;
  sidebarActive?: string; collection?: number;
  inspector?: React.ReactNode; inspectorOpen?: number;
  empty?: number; dropHighlight?: number;
  status?: string; statusDetail?: string; progress?: number;
  overlay?: React.ReactNode;
}> = ({
  tiles, title = 'All Tracks', subtitle, sidebarActive = 'All Tracks', collection = 0, inspector, inspectorOpen = 0,
  empty = 0, dropHighlight = 0, status = 'LocalPress', statusDetail = 'Workspace ready', progress, overlay,
}) => {
  const visible = tiles.filter((t) => (t.appear ?? 1) > 0.01).length;
  return (
    <MacWindow width={WIN_W} height={WIN_H}>
      <div style={{ position: 'absolute', inset: 0, display: 'flex' }}>
        <Sidebar active={sidebarActive} tracks={visible} collection={collection} />
      </div>
      <div style={{ position: 'absolute', top: 18, left: 20, zIndex: 5 }}><TrafficLights /></div>
      <Toolbar title={title} subtitle={subtitle ?? `${visible} tracks · ${collection > 0.5 ? 3 : 2} collections`} left={SIDEBAR} />

      {/* Grid */}
      <div style={{ position: 'absolute', inset: 0 }}>
        {tiles.map((t, i) => {
          const a = t.appear ?? 1;
          if (a <= 0.001) return null;
          const { x, y } = tilePos(i);
          const flip = t.flip ?? 0; // 0..1, swaps artwork at the midpoint
          const turn = flip > 0 && flip < 1 ? Math.sin(flip * Math.PI) * 90 : 0;
          return (
            <div key={i} style={{
              position: 'absolute', left: x, top: y, opacity: Math.min(1, a * 1.4) * (1 - (t.dim ?? 0) * 0.65),
              transform: `perspective(800px) translateY(${(1 - a) * 30}px) scale(${0.7 + 0.3 * a}) rotateY(${turn}deg)`,
            }}>
              <Tile album={t.album} title={t.title} subtitle={t.subtitle} size={TILE} selected={t.selected} flash={t.flash} check={t.check} />
            </div>
          );
        })}
      </div>

      {/* Empty state */}
      {empty > 0 && (
        <div style={{
          position: 'absolute', left: SIDEBAR + 40, right: 40 + INSPECTOR_W * inspectorOpen, top: 92, bottom: 100, opacity: empty,
          borderRadius: 18, border: `2px dashed rgba(255,255,255,${0.12 + dropHighlight * 0.5})`,
          background: `rgba(10,132,255,${dropHighlight * 0.1})`,
          display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', gap: 14, fontFamily: FONT,
        }}>
          <NoteGlyph size={54} color={dropHighlight > 0.5 ? colors.accent : colors.tertiary} />
          <div style={{ fontSize: 20, fontWeight: 600, color: colors.secondary }}>Drop Music Here</div>
          <div style={{ fontSize: 13.5, color: colors.tertiary }}>MP3, AAC, FLAC, WAV and AIFF</div>
        </div>
      )}

      {/* Inspector */}
      {inspectorOpen > 0 && (
        <div style={{
          position: 'absolute', top: 52, bottom: 60, right: 0, width: INSPECTOR_W, background: '#202023',
          borderLeft: `1px solid ${colors.line}`, transform: `translateX(${(1 - inspectorOpen) * INSPECTOR_W}px)`, overflow: 'hidden',
        }}>
          {inspector}
        </div>
      )}

      <PlayerBar left={SIDEBAR} status={status} detail={statusDetail} progress={progress} />
      {overlay}
    </MacWindow>
  );
};

/** A sheet that drops from under the toolbar, as on macOS. */
export const Sheet: React.FC<{ width: number; progress: number; children: React.ReactNode }> = ({ width, progress, children }) => (
  <>
    <div style={{ position: 'absolute', inset: 0, background: `rgba(0,0,0,${0.35 * progress})` }} />
    <div style={{
      position: 'absolute', left: (WIN_W - width) / 2, top: 64, width, borderRadius: 14, padding: 22, fontFamily: FONT,
      background: '#2a2a2d', boxShadow: '0 30px 80px rgba(0,0,0,0.6), 0 0 0 1px rgba(255,255,255,0.12)',
      opacity: Math.min(1, progress * 1.5), transform: `translateY(${(1 - progress) * -40}px) scale(${0.96 + progress * 0.04})`,
    }}>
      {children}
    </div>
  </>
);

export { WIN_H, WIN_W };
