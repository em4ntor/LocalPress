import React from 'react';
import { Album, albums, colors, FONT } from './lib';

// ---------- Artwork ----------

export const Artwork: React.FC<{ album?: Album | null; size: number; radius?: number; style?: React.CSSProperties; shadow?: boolean }> = ({
  album, size, radius, style, shadow = true,
}) => {
  const r = radius ?? Math.max(3, size * 0.035);
  const base: React.CSSProperties = {
    width: size, height: size, borderRadius: r, overflow: 'hidden', flexShrink: 0, position: 'relative',
    boxShadow: shadow ? `0 ${size * 0.03}px ${size * 0.09}px rgba(0,0,0,0.45), inset 0 0 0 0.5px rgba(255,255,255,0.1)` : undefined,
    ...style,
  };
  const id = 'a' + React.useId().replace(/[^a-zA-Z0-9]/g, '');
  if (!album) return <MissingArt size={size} style={base} />;
  const [c1, c2, c3] = album.colors;
  return (
    <div style={base}>
      <svg viewBox="0 0 100 100" width={size} height={size} style={{ display: 'block' }}>
        <defs>
          <linearGradient id={`${id}g`} x1="0" y1="0" x2="0.4" y2="1">
            <stop offset="0" stopColor={c1} />
            <stop offset="0.55" stopColor={c2} />
            <stop offset="1" stopColor={c3} />
          </linearGradient>
          <radialGradient id={`${id}r`} cx="0.3" cy="0.25" r="0.9">
            <stop offset="0" stopColor="#fff" stopOpacity="0.35" />
            <stop offset="1" stopColor="#fff" stopOpacity="0" />
          </radialGradient>
        </defs>
        <rect width="100" height="100" fill={`url(#${id}g)`} />
        <Motif album={album} />
        <rect width="100" height="100" fill={`url(#${id}r)`} />
      </svg>
    </div>
  );
};

const Motif: React.FC<{ album: Album }> = ({ album }) => {
  const [c1, , c3] = album.colors;
  switch (album.motif) {
    case 'sun':
      return (
        <g>
          <circle cx="50" cy="58" r="24" fill={c1} opacity="0.95" />
          {[0, 1, 2, 3, 4].map((i) => (
            <rect key={i} x="0" y={62 + i * 6.5} width="100" height={2.2 + i * 0.6} fill={c3} opacity={0.55 + i * 0.1} />
          ))}
        </g>
      );
    case 'waves':
      return (
        <g fill="none" stroke={c1} strokeWidth="1.6" opacity="0.8">
          {[0, 1, 2, 3, 4, 5, 6].map((i) => (
            <path key={i} d={`M -5 ${40 + i * 8} Q 25 ${32 + i * 8} 50 ${40 + i * 8} T 105 ${40 + i * 8}`} />
          ))}
        </g>
      );
    case 'rings':
      return (
        <g fill="none" stroke={c3} opacity="0.75">
          {[34, 26, 18, 10].map((r, i) => <circle key={r} cx="58" cy="44" r={r} strokeWidth={1.2 + i * 0.6} />)}
          <circle cx="58" cy="44" r="4" fill={c3} />
        </g>
      );
    case 'bloom':
      return (
        <g opacity="0.85">
          {[0, 1, 2, 3, 4, 5].map((i) => (
            <ellipse key={i} cx="50" cy="50" rx="9" ry="30" fill={c1} opacity="0.35" transform={`rotate(${i * 30} 50 50)`} />
          ))}
          <circle cx="50" cy="50" r="7" fill={c3} />
        </g>
      );
    case 'grid':
      return (
        <g>
          {Array.from({ length: 6 }).map((_, i) => (
            <line key={`h${i}`} x1="0" x2="100" y1={55 + i * i * 1.8} y2={55 + i * i * 1.8} stroke={c1} strokeWidth="0.6" opacity="0.6" />
          ))}
          {Array.from({ length: 11 }).map((_, i) => (
            <line key={`v${i}`} x1={50} y1={55} x2={-50 + i * 20} y2={100} stroke={c1} strokeWidth="0.6" opacity="0.5" />
          ))}
          <circle cx="50" cy="38" r="13" fill={c1} opacity="0.9" />
        </g>
      );
    case 'stripes':
      return (
        <g>
          {[0, 1, 2, 3, 4, 5, 6, 7].map((i) => (
            <rect key={i} x={-20 + i * 16} y="-10" width="7" height="130" fill={c3} opacity="0.28" transform="rotate(-24 50 50)" />
          ))}
          <rect x="18" y="18" width="64" height="64" rx="2" fill="none" stroke="#fff" strokeOpacity="0.7" strokeWidth="1.2" />
        </g>
      );
    case 'peaks':
      return (
        <g>
          <path d="M0 78 L22 48 L36 62 L56 30 L78 58 L100 40 L100 100 L0 100 Z" fill={c3} opacity="0.75" />
          <path d="M0 88 L30 66 L52 80 L74 62 L100 78 L100 100 L0 100 Z" fill={c3} opacity="0.95" />
          <circle cx="74" cy="24" r="6" fill="#fff" opacity="0.85" />
        </g>
      );
    case 'orb':
      return (
        <g>
          <circle cx="50" cy="50" r="30" fill={c1} opacity="0.55" />
          <circle cx="44" cy="44" r="18" fill="#fff" opacity="0.28" />
          <circle cx="50" cy="50" r="40" fill="none" stroke={c1} strokeOpacity="0.5" strokeWidth="0.6" />
        </g>
      );
  }
};

export const MissingArt: React.FC<{ size: number; style?: React.CSSProperties }> = ({ size, style }) => (
  <div style={{
    ...style, background: 'linear-gradient(180deg, #3a3a3e, #2b2b2f)', display: 'flex', alignItems: 'center', justifyContent: 'center',
  }}>
    <NoteGlyph size={size * 0.34} color="rgba(235,235,245,0.32)" />
  </div>
);

export const NoteGlyph: React.FC<{ size: number; color: string }> = ({ size, color }) => (
  <svg viewBox="0 0 24 24" width={size} height={size}>
    <path d="M9 18.5a3 3 0 1 1-2-2.83V5.5l12-2.5v12a3 3 0 1 1-2-2.83V7.2l-8 1.66v9.64z" fill={color} />
  </svg>
);

// ---------- Brand mark ----------

export const PressMark: React.FC<{ size: number; glow?: number; ring?: number }> = ({ size, glow = 0, ring = 1 }) => (
  <div style={{
    width: size, height: size, borderRadius: size * 0.22, position: 'relative',
    background: 'linear-gradient(45deg, #5c4ddb 0%, #339eb3 100%)',
    boxShadow: `0 ${size * 0.08}px ${size * 0.3}px rgba(70,90,220,${0.35 + glow * 0.3}), 0 0 ${size * glow}px rgba(90,140,255,${glow * 0.55}), inset 0 0 0 1px rgba(255,255,255,0.18)`,
  }}>
    <svg viewBox="0 0 32 32" width={size} height={size} style={{ position: 'absolute', inset: 0 }}>
      {[19, 14, 9].map((d, i) => (
        <circle key={d} cx="16" cy="16" r={(d / 2) * (0.6 + 0.4 * Math.min(1, ring * 1.4 - i * 0.2))} fill="none" stroke="#fff" strokeOpacity={0.9 * Math.min(1, Math.max(0, ring * 2 - i * 0.4))} strokeWidth="1.25" />
      ))}
      <circle cx="16" cy="16" r="1.5" fill="#fff" />
    </svg>
  </div>
);

// ---------- Window chrome ----------

export const TrafficLights: React.FC = () => (
  <div style={{ display: 'flex', gap: 8 }}>
    {['#ff5f57', '#febc2e', '#28c840'].map((c) => (
      <div key={c} style={{ width: 12, height: 12, borderRadius: 6, background: c, boxShadow: 'inset 0 0 0 0.5px rgba(0,0,0,0.25)' }} />
    ))}
  </div>
);

export const MacWindow: React.FC<{ width: number; height: number; children: React.ReactNode; style?: React.CSSProperties }> = ({ width, height, children, style }) => (
  <div style={{
    width, height, borderRadius: 16, overflow: 'hidden', position: 'relative', background: colors.window, fontFamily: FONT, color: colors.text,
    boxShadow: '0 40px 120px rgba(0,0,0,0.6), 0 12px 30px rgba(0,0,0,0.35), 0 0 0 1px rgba(255,255,255,0.1)',
    ...style,
  }}>
    {children}
  </div>
);

export type SidebarState = { active: string; collection?: number; collectionName?: string };

const SideRow: React.FC<{ label: string; icon: string; active?: boolean; count?: number; cover?: Album | null; appear?: number }> = ({ label, icon, active, count, cover, appear = 1 }) => (
  <div style={{
    height: 28 * appear, opacity: appear, overflow: 'hidden', display: 'flex', alignItems: 'center', gap: 8, padding: '0 10px', margin: '0 10px',
    borderRadius: 7, background: active ? colors.accent : 'transparent', fontSize: 13.5, color: active ? '#fff' : colors.text,
  }}>
    {cover !== undefined ? <Artwork album={cover} size={18} radius={3} shadow={false} /> : (
      <span style={{ width: 18, textAlign: 'center', color: active ? '#fff' : colors.accent, fontSize: 13 }}>{icon}</span>
    )}
    <span style={{ flex: 1, whiteSpace: 'nowrap' }}>{label}</span>
    {count !== undefined && (
      <span style={{ fontSize: 11, padding: '1px 7px', borderRadius: 8, background: active ? 'rgba(255,255,255,0.25)' : 'rgba(255,255,255,0.1)', color: active ? '#fff' : colors.secondary }}>{count}</span>
    )}
  </div>
);

const SideHeader: React.FC<{ label: string }> = ({ label }) => (
  <div style={{ fontSize: 11, fontWeight: 600, color: colors.tertiary, padding: '14px 20px 5px' }}>{label}</div>
);

export const Sidebar: React.FC<{ active?: string; tracks: number; collection?: number }> = ({ active = 'All Tracks', tracks, collection = 0 }) => (
  <div style={{ width: 220, height: '100%', background: colors.sidebar, borderRight: `1px solid ${colors.line}`, paddingTop: 52, flexShrink: 0 }}>
    <SideHeader label="Library" />
    <SideRow label="All Tracks" icon="♫" active={active === 'All Tracks'} count={tracks} />
    <SideRow label="Ungrouped" icon="◫" count={Math.max(0, tracks - (collection > 0.5 ? 5 : 0))} />
    <SideRow label="Possible Duplicates" icon="⧉" />
    <SideHeader label="Conversion" />
    <SideRow label="Convert" icon="↻" />
    <SideRow label="Queue" icon="☰" />
    <SideHeader label="Browse" />
    <SideRow label="Singles" icon="♪" />
    <SideRow label="Albums" icon="◎" active={active === 'Albums'} />
    <SideRow label="EPs" icon="◉" />
    <SideHeader label="Collections" />
    <SideRow label="Afterglow" icon="" cover={collection > 0 ? albumsByTitle.Afterglow : undefined} count={5} active={active === 'Afterglow'} appear={collection} />
    <SideRow label="Low Tide" icon="" cover={albumsByTitle['Low Tide']} count={1} />
    <SideRow label="Paper Planets" icon="" cover={albumsByTitle['Paper Planets']} count={1} />
  </div>
);

const albumsByTitle = Object.fromEntries(albums.map((a) => [a.title, a]));

export const Toolbar: React.FC<{ title: string; subtitle: string; left: number }> = ({ title, subtitle, left }) => (
  <div style={{
    position: 'absolute', top: 0, left, right: 0, height: 52, display: 'flex', alignItems: 'center', padding: '0 18px', gap: 14,
    borderBottom: `1px solid ${colors.line}`, background: colors.toolbar,
  }}>
    <div style={{ display: 'flex', flexDirection: 'column', lineHeight: 1.15 }}>
      <span style={{ fontSize: 14, fontWeight: 700 }}>{title}</span>
      <span style={{ fontSize: 11, color: colors.secondary }}>{subtitle}</span>
    </div>
    <div style={{ flex: 1 }} />
    {['＋', '▦', '☰', '⇅', '⇪', '◨'].map((g, i) => (
      <span key={i} style={{ width: 28, textAlign: 'center', color: i === 1 ? colors.text : colors.secondary, fontSize: 15 }}>{g}</span>
    ))}
    <div style={{ width: 180, height: 26, borderRadius: 7, background: 'rgba(255,255,255,0.07)', color: colors.tertiary, fontSize: 12.5, display: 'flex', alignItems: 'center', padding: '0 10px' }}>⌕  Search</div>
  </div>
);

export const PlayerBar: React.FC<{ left: number; status: string; detail?: string; progress?: number }> = ({ left, status, detail, progress }) => (
  <div style={{
    position: 'absolute', left, right: 0, bottom: 0, height: 60, display: 'flex', alignItems: 'center', justifyContent: 'center',
    background: colors.toolbar, borderTop: `1px solid ${colors.line}`,
  }}>
    <div style={{ position: 'absolute', left: 22, display: 'flex', gap: 18, color: colors.secondary, fontSize: 15 }}><span>⏮</span><span style={{ color: colors.text }}>▶</span><span>⏭</span></div>
    <div style={{ width: 400, height: 42, borderRadius: 9, background: 'rgba(255,255,255,0.05)', boxShadow: 'inset 0 0 0 0.5px rgba(255,255,255,0.1)', display: 'flex', alignItems: 'center', padding: '0 12px', gap: 10 }}>
      <div style={{ width: 28, height: 28, borderRadius: 5, overflow: 'hidden' }}><PressMark size={28} /></div>
      <div style={{ flex: 1, textAlign: 'center' }}>
        <div style={{ fontSize: 12.5, fontWeight: 600 }}>{status}</div>
        {progress !== undefined ? (
          <div style={{ height: 3, borderRadius: 2, background: 'rgba(255,255,255,0.12)', marginTop: 5 }}>
            <div style={{ height: 3, width: `${progress * 100}%`, borderRadius: 2, background: colors.accent }} />
          </div>
        ) : <div style={{ fontSize: 10.5, color: colors.secondary }}>{detail}</div>}
      </div>
    </div>
  </div>
);

// ---------- Grid tile ----------

export const Tile: React.FC<{ album?: Album | null; title: string; subtitle: string; size: number; selected?: number; flash?: number; check?: number; style?: React.CSSProperties }> = ({
  album, title, subtitle, size, selected = 0, flash = 0, check = 0, style,
}) => (
  <div style={{ width: size, ...style }}>
    <div style={{ position: 'relative', borderRadius: size * 0.05, boxShadow: selected ? `0 0 0 ${3.5 * selected}px ${colors.accent}` : undefined }}>
      <Artwork album={album} size={size} radius={size * 0.05} />
      {check > 0 && (
        <div style={{
          position: 'absolute', right: 8, bottom: 8, width: 26, height: 26, borderRadius: 13, background: '#30d158', color: '#fff',
          display: 'flex', alignItems: 'center', justifyContent: 'center', fontSize: 15, fontWeight: 800, transform: `scale(${check})`,
          boxShadow: '0 4px 10px rgba(0,0,0,0.4)',
        }}>✓</div>
      )}
      {flash > 0 && <div style={{ position: 'absolute', inset: 0, borderRadius: size * 0.05, background: `rgba(255,255,255,${flash * 0.6})` }} />}
    </div>
    <div style={{ fontSize: 13, fontWeight: 600, marginTop: 9, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>{title}</div>
    <div style={{ fontSize: 12, color: colors.secondary, marginTop: 2, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>{subtitle}</div>
  </div>
);

// ---------- Pointer and files ----------

export const Cursor: React.FC<{ x: number; y: number; press?: number; scale?: number }> = ({ x, y, press = 0, scale = 1 }) => (
  <svg width={26 * scale} height={34 * scale} viewBox="0 0 26 34" style={{ position: 'absolute', left: x, top: y, transform: `scale(${1 - press * 0.12})`, transformOrigin: '2px 2px', filter: 'drop-shadow(0 3px 5px rgba(0,0,0,0.45))', zIndex: 50 }}>
    <path d="M2 2 L2 26 L8 20 L12.5 30 L16.5 28.3 L12 18.6 L20.5 18.6 Z" fill="#000" stroke="#fff" strokeWidth="1.8" strokeLinejoin="round" />
  </svg>
);

export const FileIcon: React.FC<{ name: string; ext: string; size?: number; tint?: string }> = ({ name, ext, size = 92, tint = '#7a7a85' }) => (
  <div style={{ width: size * 1.6, display: 'flex', flexDirection: 'column', alignItems: 'center', fontFamily: FONT }}>
    <div style={{ width: size * 0.78, height: size, position: 'relative', filter: 'drop-shadow(0 8px 14px rgba(0,0,0,0.45))' }}>
      <svg viewBox="0 0 78 100" width={size * 0.78} height={size}>
        <path d="M4 0 H54 L78 24 V96 a4 4 0 0 1 -4 4 H4 a4 4 0 0 1 -4 -4 V4 a4 4 0 0 1 4 -4 Z" fill="#f2f2f4" />
        <path d="M54 0 L78 24 H58 a4 4 0 0 1 -4 -4 Z" fill="#d2d2d8" />
      </svg>
      <div style={{ position: 'absolute', left: '50%', top: size * 0.38, transform: 'translateX(-50%)' }}><NoteGlyph size={size * 0.3} color={tint} /></div>
      <div style={{ position: 'absolute', bottom: size * 0.1, left: 0, right: 0, textAlign: 'center', fontSize: size * 0.13, fontWeight: 800, color: tint, letterSpacing: 0.5 }}>{ext}</div>
    </div>
    <div style={{ marginTop: size * 0.1, fontSize: size * 0.15, color: colors.text, textAlign: 'center', lineHeight: 1.2, textShadow: '0 1px 3px rgba(0,0,0,0.6)' }}>{name}</div>
  </div>
);

// ---------- Inspector field ----------

export const FieldRow: React.FC<{ label: string; value: string; placeholder?: string; focus?: number; caret?: boolean; highlight?: number; last?: boolean }> = ({
  label, value, placeholder, focus = 0, caret, highlight = 0, last,
}) => (
  <div style={{
    display: 'flex', alignItems: 'center', minHeight: 38, padding: '0 14px', fontSize: 13.5, position: 'relative',
    borderBottom: last ? undefined : `1px solid ${colors.line}`,
    background: highlight ? `rgba(10,132,255,${highlight * 0.16})` : undefined,
  }}>
    <span style={{ width: 104, color: colors.text }}>{label}</span>
    <span style={{
      flex: 1, textAlign: 'right', color: value ? colors.text : colors.tertiary, whiteSpace: 'nowrap',
      borderRadius: 5, padding: '3px 6px', boxShadow: focus ? `0 0 0 ${3 * focus}px rgba(10,132,255,0.55)` : undefined,
      background: focus ? 'rgba(0,0,0,0.3)' : undefined,
    }}>
      {value || placeholder}
      {caret && <span style={{ display: 'inline-block', width: 1.5, height: 15, background: colors.accent, marginLeft: 1, verticalAlign: -2 }} />}
    </span>
  </div>
);

export const Group: React.FC<{ children: React.ReactNode; title?: string; style?: React.CSSProperties }> = ({ children, title, style }) => (
  <div style={style}>
    {title && <div style={{ fontSize: 12, fontWeight: 600, color: colors.secondary, margin: '0 4px 7px' }}>{title}</div>}
    <div style={{ background: 'rgba(255,255,255,0.045)', borderRadius: 10, boxShadow: 'inset 0 0 0 0.5px rgba(255,255,255,0.08)', overflow: 'hidden' }}>{children}</div>
  </div>
);

export const Button: React.FC<{ label: string; primary?: boolean; press?: number; style?: React.CSSProperties }> = ({ label, primary, press = 0, style }) => (
  <div style={{
    padding: '6px 16px', borderRadius: 7, fontSize: 13.5, fontWeight: 500, color: '#fff',
    background: primary ? `linear-gradient(180deg, #2a93ff, ${colors.accent})` : 'rgba(255,255,255,0.14)',
    transform: `scale(${1 - press * 0.06})`, filter: press ? `brightness(${1 - press * 0.2})` : undefined,
    boxShadow: '0 1px 2px rgba(0,0,0,0.3), inset 0 0.5px 0 rgba(255,255,255,0.25)', ...style,
  }}>{label}</div>
);

// ---------- Type ----------

export const Headline: React.FC<{ text: React.ReactNode; progress: number; out?: number; size?: number; style?: React.CSSProperties }> = ({
  text, progress, out = 0, size = 92, style,
}) => (
  <div style={{
    fontFamily: FONT, fontSize: size, fontWeight: 650, letterSpacing: '-0.025em', color: colors.text, textAlign: 'center',
    opacity: progress * (1 - out), transform: `translateY(${(1 - progress) * 26 - out * 14}px)`,
    filter: `blur(${(1 - progress) * 14 + out * 10}px)`, lineHeight: 1.05, ...style,
  }}>{text}</div>
);

export const Gradient: React.FC<{ children: React.ReactNode; from?: string; to?: string }> = ({ children, from = '#a493ff', to = '#5fd3e6' }) => (
  <span style={{ background: `linear-gradient(90deg, ${from}, ${to})`, WebkitBackgroundClip: 'text', backgroundClip: 'text', color: 'transparent' }}>{children}</span>
);
