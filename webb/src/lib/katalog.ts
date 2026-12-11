// Katalogens typer (speglar schema/katalog.schema.json) och inläsning.

export type Roll = 'klassad' | 'kontinuerlig';
export type Epsg = 3006 | 3035 | 25833 | 4326 | 3857;
export type Klass = { varde: number; namn: string; farg: boolean };
export type Vy3006 = { fil: string; sha256: string; bytes: number };

export type Fil = {
  fil: string;
  sha256: string;
  kallaSha256: string;
  bytes: number;
  epsg: Epsg;
  upplosning: number;
  vy3006?: Vy3006;
};
export type KlassadFil = Fil & { klasser: Klass[] };
/**
 * Kontinuerlig fil: lagrat värde / skala = värdet. Sannolikheter lagras som uint16 × 1000 (nodata 65535),
 * andra värden (till exempel osäkerhet) som float32 med skala 1 (nodata NaN).
 */
export type KontinuerligFil = Fil & {
  skala: 1 | 1000;
  enhet: string;
  min: number;
  max: number;
  p2: number;
  p98: number;
};

/** Lagrets namn och typ (kartor med lager). */
type LagerText = { id: string; namn: string; namn_en: string };
export type KlassatLager = KlassadFil & LagerText & { typ: 'klassad'; palett?: string };
export type KontinuerligtLager = KontinuerligFil & LagerText & { typ: 'kontinuerlig'; palett?: string };
export type Lager = KlassatLager | KontinuerligtLager;

/**
 * En version i den äldre formen har `klassad` och `kontinuerlig` (en av dem kan vara null), en version
 * med lager har `lager` i visningsordning. versionensLager() ger båda formerna som lager.
 */
export type Version = {
  version: number;
  publicerad: string;
  format?: number;
  klassad?: KlassadFil | null;
  kontinuerlig?: KontinuerligFil | null;
  lager?: Lager[];
};

/**
 * Versionens lager i visningsordning. En version i den äldre formen ger lagren "klassad" och
 * "kontinuerlig"; `farg` är kartans färgskala för dem (äldre färgnamn som YlGnBu ger Hav).
 */
export function versionensLager(v: Version, farg?: string | null): Lager[] {
  if (v.lager?.length) return v.lager;
  const ut: Lager[] = [];
  const palett = farg ?? undefined;
  if (v.klassad) ut.push({ ...v.klassad, id: 'klassad', namn: 'Klassad', namn_en: 'Classified', typ: 'klassad', palett });
  if (v.kontinuerlig) ut.push({ ...v.kontinuerlig, id: 'kontinuerlig', namn: 'Kontinuerlig', namn_en: 'Continuous', typ: 'kontinuerlig', palett });
  return ut;
}

/** Nodata i lagrets fil: 255 för klassade, 65535 för sannolikheter (skala 1000), NaN för andra värden. */
export function lagretsNodata(l: Lager): number {
  if (l.typ === 'klassad') return 255;
  return l.skala === 1 ? Number.NaN : 65535;
}

/** Lagrets namn på sidans språk. */
export const lagerNamn = (l: Lager, lang: 'sv' | 'en') => (lang === 'en' ? l.namn_en : l.namn);

/**
 * Färgskalans gränser för ett kontinuerligt lager, på skalan 0–1 efter division med `skala`: en sannolikhet
 * går alltid från 0 till 1, andra värden (till exempel osäkerhet) sträcks över lagrets min och max.
 */
export function skalgranser(l: Lager): { min: number; max: number } {
  if (l.typ !== 'kontinuerlig' || l.enhet === 'sannolikhet') return { min: 0, max: 1 };
  return { min: l.min, max: l.max > l.min ? l.max : l.min + 0.001 };
}

/**
 * Lagret som visas: det med id:t `id`, annars (gamla länkar med lager=klassad eller kontinuerlig) det
 * första av den typen, annars det första lagret.
 */
export function valtLager(lager: Lager[], id: string | null | undefined): Lager {
  return (
    lager.find((l) => l.id === id) ??
    (id === 'klassad' || id === 'kontinuerlig' ? lager.find((l) => l.typ === id) : undefined) ??
    lager[0]
  );
}

/**
 * Fälten som går att filtrera på, i den ordning de visas. Fiskbarometern är inget filter:
 * värdena är långa bedömningstexter. Fältet visas i kartans metadata.
 */
export const FALTNAMN = [
  'projekt',
  'art',
  'livsstadium',
  'havsomrade',
  'kalla',
  'ar',
  'rodlista',
  'livsmiljo',
  'simblasa',
] as const;
export type Faltnamn = (typeof FALTNAMN)[number];

export type Karta = {
  id: string;
  titel: string;
  projekt: string;
  kalla: string;
  citering: string;
  ar: number;
  kvalitet: string | null;
  licens: string;
  kontakt: string;
  sprak: 'sv' | 'en';
  doi: string | null;
  farg: string;
  visas: boolean;
  metadata: string;
  falt: Record<string, string | null>;
  aktuellVersion: number;
  versioner: Version[];
};

/** Läser katalog/katalog.json under datamappen (t.ex. "data/"). */
export async function lasKatalog(dataUrl: string): Promise<Karta[]> {
  const url = new URL('katalog/katalog.json', new URL(dataUrl, globalThis.location?.href ?? dataUrl));
  const svar = await fetch(url);
  if (!svar.ok) throw new Error(`Katalogen kunde inte hämtas (${svar.status})`);
  const json = (await svar.json()) as { kartor: Karta[] };
  return json.kartor;
}

/** Kartor som ska synas i listor och sök. Dolda kartor nås bara via sin länk. */
export function synliga(kartor: Karta[]): Karta[] {
  return kartor.filter((k) => k.visas);
}

/** Vald version om den finns, annars kartans aktuella version. */
export function aktuellVersion(k: Karta, v?: number): Version {
  const vald = v === undefined ? undefined : k.versioner.find((x) => x.version === v);
  return vald ?? k.versioner.find((x) => x.version === k.aktuellVersion) ?? k.versioner[k.versioner.length - 1];
}

export type KartFil = { fil: string; epsg: number; hash: string };

/**
 * Filen som visas i kartan, dess koordinatsystem och början av dess SHA-256: visningskopian i
 * SWEREF 99 TM när den finns, annars originalet. Nedladdning använder alltid `fil`.
 */
export function kartfil(f: Fil): KartFil {
  return f.vy3006
    ? { fil: f.vy3006.fil, epsg: 3006, hash: f.vy3006.sha256.slice(0, 12) }
    : { fil: f.fil, epsg: f.epsg, hash: f.sha256.slice(0, 12) };
}

/**
 * Adressen kartan läser filen från. Hashen i adressen gör att en omgjord visningskopia på samma
 * sökväg aldrig blandas med delar av en cachad äldre fil (statiska servrar bortser från ?h=).
 */
export function kartUrl(kf: KartFil, dataUrl: string): string {
  const url = new URL(kf.fil, new URL(dataUrl, globalThis.location?.href ?? dataUrl));
  url.searchParams.set('h', kf.hash);
  return url.href;
}
