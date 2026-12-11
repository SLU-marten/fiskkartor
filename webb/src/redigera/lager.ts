// Kartans lager i redigeringsverktyget, som lager.R i publiceringen: en karta (en modell) kan ha hur många
// raster som helst, till exempel flera klassningar, sannolikhet och osäkerhet. Lagren står som JSON i
// katalogens kolumn `lager`. En rad utan `lager` har sina lager i de äldre kolumnerna fil_klassad
// (lagret "klassad") och fil_kontinuerlig (lagret "kontinuerlig"); båda formerna går att publicera.
import { PALETTER, type Palett } from '../karta/stil';
import type { Filfakta, Rad } from './api';
import { skapaId } from './kartrad';

export const LAGER_FALT = ['id', 'namn', 'namn_en', 'typ', 'fil', 'klasser', 'ofargade_klasser', 'enhet', 'skala_kalla', 'palett'] as const;
export type LagerFalt = (typeof LAGER_FALT)[number];
/** Ett lager som i katalogen: text eller null. typ är "klassad" eller "kontinuerlig". */
export type LagerRad = Record<LagerFalt, string | null>;

/** Kolumnerna som beskriver lager i en rad utan `lager` (.GAMLA_LAGERKOLUMNER i lager.R). */
export const GAMLA_LAGERKOLUMNER = ['fil_klassad', 'fil_kontinuerlig', 'skala_kalla', 'klasser', 'ofargade_klasser', 'enhet'] as const;

/** Färgskalorna i rullgardinen, i PALETTER:s ordning: [id, namn]. */
export const PALETTVAL: [Palett, string][] = (Object.keys(PALETTER) as Palett[]).map((p) => [p, PALETTER[p].namn.sv]);

const text = (v: unknown): string | null => {
  if (v === null || v === undefined) return null;
  const t = String(v).replaceAll(' ', ' ').trim().normalize('NFC');
  return t ? t : null;
};

export function tomtLager(del: Partial<LagerRad> = {}): LagerRad {
  return { ...(Object.fromEntries(LAGER_FALT.map((f) => [f, null])) as LagerRad), ...del };
}

/** Kolumnen `lager` som lista, eller null när texten inte går att tolka. Tom kolumn ger en tom lista. */
export function tolkaLager(t: string | null): LagerRad[] | null {
  if (!t?.trim()) return [];
  let lista: unknown;
  try {
    lista = JSON.parse(t);
  } catch {
    return null;
  }
  if (!Array.isArray(lista) || !lista.every((l) => l && typeof l === 'object' && !Array.isArray(l))) return null;
  return lista.map((l: Record<string, unknown>) => {
    const ut = tomtLager();
    for (const f of LAGER_FALT) ut[f] = text(l[f]);
    if (ut.typ) ut.typ = ut.typ.toLowerCase();
    if (ut.fil) ut.fil = ut.fil.replaceAll('\\', '/');
    return ut;
  });
}

/** Lagren som text för kolumnen `lager` (som lager_text() i R): tomma fält utelämnas. Inga lager ger null. */
export function lagerText(lager: LagerRad[]): string | null {
  if (!lager.length) return null;
  return JSON.stringify(
    lager.map((l) => Object.fromEntries(LAGER_FALT.map((f) => [f, text(l[f])]).filter(([, v]) => v !== null))),
  );
}

export const harLagerform = (rad: Rad) => !!rad.lager?.trim();

/**
 * Radens lager: ur kolumnen `lager`, annars ur de äldre kolumnerna (lagren "klassad" och "kontinuerlig",
 * med namnen Klassad och Kontinuerlig och kartans färgskala när den är en av PALETTER).
 */
export function radensLager(rad: Rad): LagerRad[] {
  if (harLagerform(rad)) return tolkaLager(rad.lager) ?? [];
  const farg = rad.farg && rad.farg in PALETTER ? rad.farg : null;
  const ut: LagerRad[] = [];
  if (rad.fil_klassad) {
    ut.push(tomtLager({ id: 'klassad', namn: 'Klassad', namn_en: 'Classified', typ: 'klassad', fil: rad.fil_klassad,
      klasser: rad.klasser, ofargade_klasser: rad.ofargade_klasser, palett: farg }));
  }
  if (rad.fil_kontinuerlig) {
    ut.push(tomtLager({ id: 'kontinuerlig', namn: 'Kontinuerlig', namn_en: 'Continuous', typ: 'kontinuerlig',
      fil: rad.fil_kontinuerlig, enhet: rad.enhet, skala_kalla: rad.skala_kalla, palett: farg }));
  }
  return ut;
}

/** Raden med lagren i kolumnen `lager` och de äldre lagerkolumnerna tomma. */
export function medLager(rad: Rad, lager: LagerRad[]): Rad {
  const ut: Rad = { ...rad, lager: lagerText(lager) };
  for (const k of GAMLA_LAGERKOLUMNER) ut[k] = null;
  return ut;
}

/** Ett id för ett lager med namnet `namn` som inget av `upptagna` har: "osakerhet", "osakerhet-2" … */
export function nyttLagerId(namn: string | null, upptagna: (string | null)[]): string {
  const bas = skapaId(namn ?? '') || 'lager';
  let id = bas;
  for (let n = 2; upptagna.includes(id); n++) id = `${bas}-${n}`;
  return id;
}

/** Ett kontinuerligt lager med sannolikheter (enheten tom eller "sannolikhet"), som lagras 0–1. */
export const arSannolikhet = (l: LagerRad) => !l.enhet || l.enhet === 'sannolikhet';

const delar = (fil: string) =>
  (fil.split('/').pop() ?? fil)
    .replace(/\.tiff?$/i, '')
    .split(/[_\-\s.]+/)
    .filter(Boolean);

/**
 * Ett förslag på lagrets namn ur filnamnet: de delar av namnet som skiljer filen från modellens andra
 * filer ("Abborre_ensemble_binary_d0-6m.tif" bland en wmean-fil ger "Binary"), annars hela namnet.
 * Användaren byter namnet; inga ord är bestämda i förväg.
 */
export function lagerNamnUrFil(fil: string, andra: string[]): string {
  const egna = delar(fil);
  const ovriga = andra.filter((a) => a !== fil).map(delar);
  const skiljer = ovriga.length ? egna.filter((d) => !ovriga.every((o) => o.includes(d))) : [];
  const namn = (skiljer.length ? skiljer : egna).join(' ');
  return namn.charAt(0).toUpperCase() + namn.slice(1);
}

/**
 * Lagrets typ och enhet ur filens fakta, för ett nytt lager: heltal 0–254 är klasser; andra värden är
 * kontinuerliga, och de är sannolikheter (enheten tom) bara när de ligger mellan 0 och 1. null medan filen
 * läses eller när den inte går att läsa.
 */
export function typUrFakta(fakta: Filfakta | null | undefined): Pick<LagerRad, 'typ' | 'enhet'> | null {
  // Som arKontinuerlig() i omgang.ts (som importerar den här modulen).
  if (!fakta || fakta.min === null || fakta.max === null) return null;
  const kont = fakta.varden === null || fakta.varden.some((v) => v !== Math.round(v) || v < 0 || v > 254);
  if (!kont) return { typ: 'klassad', enhet: null };
  const sannolikhet = (fakta.min ?? 0) >= 0 && (fakta.max ?? 0) <= 1.001;
  return { typ: 'kontinuerlig', enhet: sannolikhet ? null : 'värde' };
}

/** Klassade lager först, i övrigt samma ordning (sorteringen är stabil). */
export const klassadeForst = (lager: LagerRad[]) =>
  [...lager].sort((a, b) => Number(a.typ === 'kontinuerlig') - Number(b.typ === 'kontinuerlig'));
