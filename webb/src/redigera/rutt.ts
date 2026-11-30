// Vyerna i adressens hash: #/kartor, #/ny, #/karta/<id>, #/omgang, #/flera, #/arter och #/installningar.
// Parametrar efter "?". En okänd eller tom hash är kartlistan.

export type Vy = 'kartor' | 'ny' | 'karta' | 'omgang' | 'flera' | 'arter' | 'installningar';
export type Rutt = { vy: Vy; id?: string; q: URLSearchParams };

const VYER: readonly Vy[] = ['kartor', 'ny', 'karta', 'omgang', 'flera', 'arter', 'installningar'];

function avkoda(s: string): string {
  try {
    return decodeURIComponent(s);
  } catch {
    return s;
  }
}

export function tolkaRutt(hash: string): Rutt {
  const utan = hash.replace(/^#/, '');
  const i = utan.indexOf('?');
  const sokvag = i < 0 ? utan : utan.slice(0, i);
  const q = new URLSearchParams(i < 0 ? '' : utan.slice(i + 1));
  const delar = sokvag.split('/').filter(Boolean);
  const vy = VYER.find((v) => v === delar[0]);
  if (vy === 'karta') return delar[1] ? { vy, id: avkoda(delar[1]), q } : { vy: 'kartor', q };
  return { vy: vy ?? 'kartor', q };
}

/** Alltid en ren hash ("#/…"). */
export function byggRutt(r: Rutt): string {
  const sokvag = r.vy === 'karta' ? `karta/${encodeURIComponent(r.id ?? '')}` : r.vy;
  const q = r.q.toString();
  return `#/${sokvag}${q ? `?${q}` : ''}`;
}

/** Hashen till en vy utan parametrar, för länkar. */
export function lank(vy: Vy, id?: string): string {
  return byggRutt({ vy, id, q: new URLSearchParams() });
}
