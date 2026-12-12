import type { Style } from 'ol/layer/WebGLTile.js';

/** En klass ur katalog.json: värde i rastret, namn i legenden och om den ska färgas. */
export type Klass = { varde: number; namn: string; farg: boolean };

type Farg = [number, number, number, number];

export type Rgb = [number, number, number];

/** SLU:s havsskala ur färgpaletten: Himmel, Turkos, Havsvik och Havsdjup, från ljust till mörkt. */
export const HAVSSKALA: Rgb[] = [
  [106, 209, 227],
  [0, 176, 185],
  [0, 118, 129],
  [0, 72, 81],
];

/** Färgskalorna som går att välja per lager, från ljust till mörkt. Hav är standard. */
export const PALETTER = {
  hav: { namn: { sv: 'Hav', en: 'Sea' }, steg: HAVSSKALA },
  skog: { namn: { sv: 'Skog', en: 'Forest' }, steg: [[199, 233, 192], [116, 196, 118], [35, 139, 69], [0, 68, 27]] as Rgb[] },
  varme: { namn: { sv: 'Värme', en: 'Heat' }, steg: [[254, 217, 118], [253, 141, 60], [227, 26, 28], [128, 0, 38]] as Rgb[] },
  lila: { namn: { sv: 'Lila', en: 'Purple' }, steg: [[218, 218, 235], [158, 154, 200], [106, 81, 163], [63, 0, 125]] as Rgb[] },
  gra: { namn: { sv: 'Grå', en: 'Grey' }, steg: [[217, 217, 217], [150, 150, 150], [99, 99, 99], [37, 37, 37]] as Rgb[] },
  viridis: { namn: { sv: 'Viridis (för färgblinda)', en: 'Viridis (colour-blind safe)' }, steg: [[253, 231, 37], [53, 183, 121], [49, 104, 142], [68, 1, 84]] as Rgb[] },
} as const satisfies Record<string, { namn: { sv: string; en: string }; steg: Rgb[] }>;
export type Palett = keyof typeof PALETTER;
export const PALETTNAMN = Object.keys(PALETTER) as Palett[];
/** Ett känt palettnamn, annars Hav (äldre kartor har färgnamn som inte används längre). */
export const palett = (namn: string | null | undefined): Palett => (namn && namn in PALETTER ? (namn as Palett) : 'hav');

/**
 * En egen färgskala, som användaren väljer färg för färg: färgerna som #rrggbb med komma emellan, till
 * exempel "#fde725,#21918c,#440154". Ett klassat lager har en färg per färgad klass i värdeordning; ett
 * kontinuerligt lager går genom färgerna från lägsta till högsta värde. Samma mönster som EGEN_FARGSKALA i
 * lager.R och palett i schema/katalog.schema.json.
 */
const EGEN_SKALA = /^#[0-9a-f]{6}(,#[0-9a-f]{6})*$/;
/** Färgerna i en egen färgskala, eller null när texten inte är en (utan hänsyn till mellanslag och versaler). */
export function egnaFarger(p: string | null | undefined): Rgb[] | null {
  const t = p?.replace(/\s+/g, '').toLowerCase();
  if (!t || !EGEN_SKALA.test(t)) return null;
  return t.split(',').map((h) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16)) as Rgb);
}
export const arEgen = (p: string | null | undefined) => egnaFarger(p) !== null;
/** En färg som #rrggbb. */
export const hex = (f: Rgb) => `#${f.map((v) => v.toString(16).padStart(2, '0')).join('')}`;
/** Färgerna som text för en egen färgskala. */
export const egenSkala = (farger: Rgb[]) => farger.map(hex).join(',');
/**
 * Färgskalan som kartan ritas med: en egen färgskala (skriven som egenSkala gör) eller ett känt palettnamn,
 * annars Hav. Det här är värdet som stilarna och legenderna tar emot.
 */
export type Fargskala = string;
export function fargskala(p: string | null | undefined): Fargskala {
  const egna = egnaFarger(p);
  return egna ? egenSkala(egna) : palett(p);
}
// En egen färgskala med en färg blir ett jämnt fält: färgen i båda ändar.
export function skalansSteg(p: string | null | undefined): Rgb[] {
  const egna = egnaFarger(p);
  if (egna) return egna.length === 1 ? [egna[0], egna[0]] : egna;
  return PALETTER[palett(p)].steg as Rgb[];
}

const GENOMSKINLIG: Farg = [0, 0, 0, 0];
const ogenomskinlig = ([r, g, b]: Rgb): Farg => [r, g, b, 1];

// Klasserna använder skalans tre mörkaste steg (för Hav: Turkos → Havsvik → Havsdjup). Det ljusaste är för
// ljust mot havet i bakgrundskartan.

function langs(skala: Rgb[], t: number): Rgb {
  const pos = t * (skala.length - 1);
  const i = Math.min(Math.floor(pos), skala.length - 2);
  const f = pos - i;
  return skala[i].map((v, k) => Math.round(v + (skala[i + 1][k] - v) * f)) as Rgb;
}

/**
 * Färgerna för n färgade klasser i värdeordning. En klass blir Havsdjup, två Turkos och Havsdjup. En egen
 * färgskala med lika många färger som klasser ger klasserna precis de färgerna; har den ett annat antal
 * (en klass har fått eller tappat färg i Excel) fördelas klasserna jämnt längs den.
 */
export function klassfarger(n: number, p?: Fargskala | null): Rgb[] {
  const egna = egnaFarger(p);
  if (egna && (egna.length === n || egna.length === 1)) return Array.from({ length: n }, (_, i) => egna[egna.length === 1 ? 0 : i]);
  const skala = egna ?? skalansSteg(p).slice(1);
  if (n === 1) return [skala[skala.length - 1]];
  return Array.from({ length: n }, (_, i) => langs(skala, i / (n - 1)));
}

/** Klassad karta: varje färgad klass får en färg ur havsskalan i värdeordning; ofärgade klasser och nodata blir genomskinliga. */
export function klassadStil(klasser: Klass[], p?: Fargskala | null): Style {
  const fargade = klasser.filter((k) => k.farg).sort((a, b) => a.varde - b.varde);
  const uttryck: unknown[] = ['case'];
  for (const k of klasser) {
    if (!k.farg) uttryck.push(['==', ['band', 1], k.varde], GENOMSKINLIG);
  }
  const farger = klassfarger(fargade.length, p);
  fargade.forEach((k, i) => uttryck.push(['==', ['band', 1], k.varde], ogenomskinlig(farger[i])));
  uttryck.push(GENOMSKINLIG);
  return { color: uttryck as Style['color'] };
}

/**
 * Kontinuerlig karta: lagrat värde / skala är värdet, som färgas längs färgskalan mellan min och max.
 * Nodata fångas först, annars skulle OpenLayers klampa 65535 till den mörkaste färgen. NaN (float32-filer)
 * behöver inget villkor: OpenLayers ritar aldrig celler som källans nodata-band markerar.
 */
export function kontinuerligStil(skala: number, min: number, max: number, nodata = 65535, p?: Fargskala | null): Style {
  const hog = max > min ? max : min + Math.max(Math.abs(min) * 1e-6, 1e-9);
  const steg = skalansSteg(p).map(ogenomskinlig);
  const varde = skala === 1 ? ['band', 1] : ['/', ['band', 1], skala];
  const skalan: unknown[] = ['interpolate', ['linear'], varde];
  steg.forEach((f, i) => skalan.push(min + ((hog - min) * i) / (steg.length - 1), f));
  if (Number.isNaN(nodata)) return { color: skalan as Style['color'] };
  return { color: ['case', ['==', ['band', 1], nodata], GENOMSKINLIG, skalan] as Style['color'] };
}

/** Färgerna i legenden: de färgade klasserna i värdeordning med samma färg som i kartan. */
export function legendfarger(klasser: Klass[], p?: Fargskala | null): { klass: Klass; rgb: string }[] {
  const fargade = klasser.filter((k) => k.farg).sort((a, b) => a.varde - b.varde);
  const farger = klassfarger(fargade.length, p);
  return fargade.map((klass, i) => ({ klass, rgb: `rgb(${farger[i].join(' ')})` }));
}

/** En färgskalas steg som CSS-färger, från ljust till mörkt. */
export const kontinuerligaSteg = (p?: Fargskala | null) => skalansSteg(p).map((f) => `rgb(${f.join(' ')})`);

/** Havsskalans steg som CSS-färger, från 0 till 1. */
export const KONTINUERLIGA_STEG = kontinuerligaSteg('hav');

/** De färgade klassernas färger som #rrggbb, per värde (samma färger som i kartan). */
export function klassHex(klasser: Klass[], p?: Fargskala | null): Map<number, string> {
  const fargade = klasser.filter((k) => k.farg).sort((a, b) => a.varde - b.varde);
  const farger = klassfarger(fargade.length, p);
  return new Map(fargade.map((k, i) => [k.varde, hex(farger[i])]));
}
