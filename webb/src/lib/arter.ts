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

// Gemener utan accenter och prickar (å, ä, ö -> a, a, o), för att känna igen ett artnamn som skrivits
// utan svenska tecken.
const TECKEN = /[\u0300-\u036f]/g;
const utanTecken = (s: string) => s.normalize('NFD').replace(TECKEN, '').toLocaleLowerCase('sv');

/**
 * Artnamnet med silhuett som `art` liknar när `art` är skrivet utan å, ä och ö och bara de och
 * skiftläget skiljer ("Sikloja" -> "Siklöja"), också när den felstavade arten har fått en egen
 * silhuett. Null när inget namn liknar den. Bara för förslag i redigeringsverktyget: artnyckel()
 * gissar aldrig.
 */
export function liknandeArt(art: string | null | undefined): string | null {
  const forsta = (art ?? '').split('/')[0].trim().normalize('NFC');
  if (!forsta || forsta.normalize('NFD') !== forsta.normalize('NFD').replace(TECKEN, '')) return null;
  const mal = utanTecken(forsta);
  const traffar = Object.keys(SILHUETTER).filter((k) => utanTecken(k) === mal && k.toLocaleLowerCase('sv') !== forsta.toLocaleLowerCase('sv'));
  return traffar.length === 1 ? traffar[0] : null;
}

export function silhuettFor(art: string | null | undefined): Silhuett | null {
  const nyckel = artnyckel(art);
  return nyckel ? SILHUETTER[nyckel] : null;
}

/** Sant bara för livsstadiet "vuxen" (skiftläge och blanksteg spelar ingen roll). */
export function arVuxen(livsstadium: string | null | undefined): boolean {
  return (livsstadium ?? '').trim().toLocaleLowerCase('sv') === 'vuxen';
}
