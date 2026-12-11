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
  const t = String(v).replaceAll('\u00a0', ' ').trim().normalize('NFC');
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

// De delar av filnamnet som skiljer filen från modellens andra filer, annars hela namnet.
function skiljande(fil: string, andra: string[]): string[] {
  const egna = delar(fil);
  const ovriga = andra.filter((a) => a !== fil).map(delar);
  const skiljer = ovriga.length ? egna.filter((d) => !ovriga.every((o) => o.includes(d))) : [];
  return skiljer.length ? skiljer : egna;
}

/**
 * Ett förslag på lagrets namn ur filnamnet: de delar av namnet som skiljer filen från modellens andra
 * filer ("Abborre_ensemble_binary_d0-6m.tif" bland en wmean-fil ger "Binary"), annars hela namnet.
 * Användaren byter namnet; inga ord är bestämda i förväg.
 */
export function lagerNamnUrFil(fil: string, andra: string[]): string {
  const namn = skiljande(fil, andra).join(' ');
  return namn.charAt(0).toUpperCase() + namn.slice(1);
}

/**
 * Lagrets nyckel i en omgång: samma del av filnamnet ger samma nyckel för alla modeller ("binary" för
 * Abborre_ensemble_binary och Gadda_ensemble_binary), så att lagrets namn och färgskala anges en gång.
 */
export const lagerNyckel = (fil: string, andra: string[]) => skiljande(fil, andra).join('-').toLowerCase().normalize('NFC');

/**
 * Filer som hör till samma modell, ur filnamnen och inga bestämda ord: filer i samma mapp vars namn bara
 * skiljer sig i en del (Abborre_ensemble_binary_d0-6m och Abborre_ensemble_wmean_d0-6m). Delen som
 * skiljer är den som ger flest filer i grupper; vid lika den med minst antal olika värden (binary/wmean
 * snarare än 20 arter). `karta` är vad förslaget ur filnamnet säger om kartan (art, livsstadium, område,
 * år): filer där det skiljer sig är olika kartor, så 20 arters binary-filer, Torsk_lek och Torsk_vuxen
 * eller två år blir aldrig en karta. Ger grupperna i filernas ordning; en fil utan grupp är en egen grupp.
 */
export function grupperaModeller(filer: { fil: string; karta: string | null }[]): string[][] {
  const grupp = new Map<string, number>();
  const grupper: string[][] = [];
  const klasser = new Map<string, { fil: string; d: string[]; art: string }[]>();
  for (const { fil, karta: art } of filer) {
    const d = delar(fil).map((x) => x.toLowerCase().normalize('NFC'));
    const mapp = fil.replaceAll('\\', '/').split('/').slice(0, -1).join('/').normalize('NFC');
    const k = `${mapp}|${d.length}`;
    klasser.set(k, [...(klasser.get(k) ?? []), { fil, d, art: (art ?? '').trim().toLocaleLowerCase('sv') }]);
  }
  for (const poster of klasser.values()) {
    if (poster.length < 2) continue;
    let bast: { tackta: number; olika: number; hinkar: (typeof poster)[] } | null = null;
    for (let p = 0; p < poster[0].d.length; p++) {
      const hinkar = new Map<string, typeof poster>();
      for (const x of poster) {
        const k = x.d.filter((_, i) => i !== p).join('\u0001');
        hinkar.set(k, [...(hinkar.get(k) ?? []), x]);
      }
      const flera = [...hinkar.values()].filter((h) => h.length > 1);
      // Olika kartor (art, livsstadium, område eller år) längs delen: den skiljer kartor åt, inte lager.
      if (!flera.length || flera.some((h) => h.some((x) => x.art !== h[0].art))) continue;
      const tackta = flera.reduce((n, h) => n + h.length, 0);
      const olika = new Set(flera.flatMap((h) => h.map((x) => x.d[p]))).size;
      if (!bast || tackta > bast.tackta || (tackta === bast.tackta && olika < bast.olika)) bast = { tackta, olika, hinkar: flera };
    }
    for (const h of bast?.hinkar ?? []) {
      const n = grupper.push([]) - 1;
      for (const x of h) grupp.set(x.fil, n);
    }
  }
  const ut: string[][] = [];
  const sedda = new Set<number>();
  for (const { fil } of filer) {
    const n = grupp.get(fil);
    if (n === undefined) {
      ut.push([fil]);
    } else if (!sedda.has(n)) {
      sedda.add(n);
      ut.push(filer.map((f) => f.fil).filter((f) => grupp.get(f) === n));
    }
  }
  return ut;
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

/** Ett lagers inställningar i en omgång (per lagernyckel). De gäller lagret i alla omgångens modeller. */
export type LagerInst = Partial<Pick<LagerRad, 'namn' | 'namn_en' | 'palett' | 'typ' | 'enhet' | 'klasser' | 'ofargade_klasser'>>;

/**
 * En modells lager i en omgång, klassade först: namn, typ och färgskala ur omgångens inställningar för
 * lagernyckeln, annars förslagen ur filnamnet och filens värden. Klassade lager utan egna klasser får de
 * gemensamma (`klasser`).
 */
export function modellensLager(
  filer: string[],
  inst: Record<string, LagerInst>,
  fakta: (fil: string) => Filfakta | null | undefined,
  klasser: { klasser: string | null; ofargade: string | null },
): LagerRad[] {
  const ids: string[] = [];
  const lager = filer.map((fil) => {
    const nyckel = lagerNyckel(fil, filer);
    const i = inst[nyckel] ?? {};
    const t = typUrFakta(fakta(fil));
    const typ = i.typ ?? t?.typ ?? null;
    const namn = i.namn ?? lagerNamnUrFil(fil, filer);
    const id = nyttLagerId(nyckel, ids);
    ids.push(id);
    const l = tomtLager({ id, namn, namn_en: i.namn_en ?? namn, typ, fil, palett: i.palett ?? null });
    if (typ === 'klassad') {
      const egna = i.klasser !== undefined;
      l.klasser = egna ? (i.klasser ?? null) : klasser.klasser;
      l.ofargade_klasser = egna ? (i.ofargade_klasser ?? null) : klasser.ofargade;
    } else if (typ === 'kontinuerlig') {
      l.enhet = i.enhet !== undefined ? i.enhet : (t?.enhet ?? null);
    }
    return l;
  });
  return klassadeForst(lager);
}
