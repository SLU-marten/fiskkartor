// Artsilhuetterna ur Artfaktas bilder (publicering/inst/skript/silhuetter.R, docs/silhuetter.md).
import silhuetter from '../assets/arter/silhuetter.json';

export type Silhuett = { w: number; h: number; d: string };

let SILHUETTER = silhuetter as Record<string, Silhuett>;

// Katalogens artnamn som har en annan bild. Samma tabell finns i publicering/R/silhuetter.R.
const ALIAS: Record<string, string> = { hummer: 'Europeisk hummer', östersjöflundra: 'Skrubbskädda' };

const nycklar = (s: Record<string, Silhuett>) => new Map(Object.keys(s).map((k) => [k.toLocaleLowerCase('sv'), k]));
let NYCKLAR = nycklar(SILHUETTER);

/**
 * Byter de inbyggda silhuetterna mot andra (redigeringsverktyget läser dem ur datamappen via
 * /api/silhuetter, så att en ny silhuett syns direkt). Portalen anropar den aldrig.
 */
export function anvandSilhuetter(s: Record<string, Silhuett>): void {
  SILHUETTER = s;
  NYCKLAR = nycklar(s);
}

/**
 * Bildens artnamn för katalogens fält `art`: trimmat, delen före första "/", översatt via ALIAS och
 * utan hänsyn till skiftläge. Okänd eller tom art ger null, aldrig en annan art.
 */
export function artnyckel(art: string | null | undefined): string | null {
  const forsta = (art ?? '').split('/')[0].trim().normalize('NFC').toLocaleLowerCase('sv');
  if (!forsta) return null;
  const namn = (ALIAS[forsta] ?? forsta).toLocaleLowerCase('sv');
  return NYCKLAR.get(namn) ?? null;
}

export function silhuettFor(art: string | null | undefined): Silhuett | null {
  const nyckel = artnyckel(art);
  return nyckel ? SILHUETTER[nyckel] : null;
}

/** Sant bara för livsstadiet "vuxen" (skiftläge och blanksteg spelar ingen roll). */
export function arVuxen(livsstadium: string | null | undefined): boolean {
  return (livsstadium ?? '').trim().toLocaleLowerCase('sv') === 'vuxen';
}
