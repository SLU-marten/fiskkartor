// Hjälpfunktioner för vyn Ny karta och ändra en karta: katalogens klasstext, R:s fel per fält,
// förslag från andra kartor, id som skapa_id() i R och texter för faktarutan och översikten.
import { grupperaArter, type ArtGrupp } from '../lib/artgrupper';
import type { Karta, Klass } from '../lib/katalog';
import { KATALOG_KOLUMNER, type KatalogKolumn, type Rad } from './api';

/** Ett fel att rätta: fältet det gäller ("citering", "klass-5" …) eller null, och texten. */
export type FelPost = { falt: string | null; text: string };

export function tomRad(): Rad {
  return Object.fromEntries(KATALOG_KOLUMNER.map((k) => [k, null])) as Rad;
}

/** Fältens namn i formuläret, i felen och i översikten. */
export const ETIKETT: Record<KatalogKolumn, string> = {
  id: 'Id',
  titel: 'Titel',
  projekt: 'Projekt',
  kalla: 'Källa',
  citering: 'Citering',
  ar: 'År',
  kvalitet: 'Beskrivning',
  licens: 'Licens',
  kontakt: 'Kontakt',
  sprak: 'Språk i beskrivningen',
  doi: 'DOI',
  visas: 'Visas på webbplatsen',
  fil_klassad: 'Klassad fil',
  fil_kontinuerlig: 'Kontinuerlig fil',
  skala_kalla: 'Skala i källfilen',
  klasser: 'Klasser',
  ofargade_klasser: 'Värden utan färg',
  enhet: 'Enhet',
  farg: 'Färgskala',
  art: 'Art',
  vetenskapligt_namn: 'Vetenskapligt namn',
  livsstadium: 'Livsstadium',
  havsomrade: 'Havsområde',
  omrade: 'Område',
  rodlista: 'Rödlistan',
  fiskbarometern: 'Fiskbarometern',
  simblasa: 'Simblåsa',
  livsmiljo: 'Livsmiljö',
  lager: 'Lager',
};

/** Klasserna när kolumnen klasser är tom (STANDARDKLASSER i publicering/R/validera.R). */
export const STANDARDKLASSER = '5=Viktigt;10=Mycket viktigt';

const tom = (t: string | null | undefined) => !t || !t.trim();

/**
 * Tolkar katalogens klasstext ("5=Viktigt;10=Mycket viktigt") och värdena utan färg ("0" eller "0;3")
 * som tolka_klasser() i R, sorterat på värde. Tom text ger standardklasserna. Text som R inte skulle
 * godta ger null.
 */
export function tolkaKlasser(text: string | null, ofargade: string | null): Klass[] | null {
  const delar = (tom(text) ? STANDARDKLASSER : text!)
    .split(';')
    .map((d) => d.trim())
    .filter(Boolean);
  const klasser: Klass[] = [];
  for (const d of delar) {
    const m = /^([0-9]+)\s*=\s*(.*\S)\s*$/.exec(d);
    if (!m) return null;
    klasser.push({ varde: Number(m[1]), namn: m[2], farg: true });
  }
  if (klasser.length === 0 || klasser.some((k) => k.varde > 254)) return null;
  if (new Set(klasser.map((k) => k.varde)).size !== klasser.length) return null;
  if (!tom(ofargade)) {
    const varden = ofargade!.split(/[;,]/).map((v) => v.trim());
    if (varden.some((v) => !/^[0-9]+$/.test(v))) return null;
    for (const v of varden.map(Number)) {
      const k = klasser.find((x) => x.varde === v);
      if (!k) return null;
      k.farg = false;
    }
  }
  return klasser.sort((a, b) => a.varde - b.varde);
}

/** Klasserna som katalogens två kolumner. Klasser utan namn kommer inte med (formuläret säger till). */
export function skrivKlasser(klasser: Klass[]): { klasser: string | null; ofargade: string | null } {
  const namngivna = [...klasser].filter((k) => k.namn.trim()).sort((a, b) => a.varde - b.varde);
  const ofargade = namngivna.filter((k) => !k.farg).map((k) => String(k.varde));
  return {
    klasser: namngivna.length ? namngivna.map((k) => `${k.varde}=${k.namn.trim()}`).join(';') : null,
    ofargade: ofargade.length ? ofargade.join(';') : null,
  };
}

/** Det vanligaste värdet (första vid lika), eller undefined. */
export function vanligast<T>(varden: T[]): T | undefined {
  const antal = new Map<T, number>();
  for (const v of varden) antal.set(v, (antal.get(v) ?? 0) + 1);
  let bast: T | undefined;
  let n = 0;
  for (const [v, a] of antal) {
    if (a > n) {
      bast = v;
      n = a;
    }
  }
  return bast;
}

/**
 * Klasser för filens värden: de befintliga klasserna står kvar, och värden som saknas får det namn
 * och den färg som andra kartor oftast ger värdet, annars standardklassernas namn. Ett okänt värde får
 * inget namn: någon måste bestämma vad det betyder innan kartan kan publiceras.
 */
export function foreslaKlasser(varden: number[], befintliga: Klass[], andra: Rad[]): Klass[] {
  const kanda = new Map<number, { namn: string[]; ofargad: boolean[] }>();
  const lagg = (k: Klass) => {
    const post = kanda.get(k.varde) ?? { namn: [], ofargad: [] };
    post.namn.push(k.namn);
    post.ofargad.push(!k.farg);
    kanda.set(k.varde, post);
  };
  for (const r of andra) {
    if (tom(r.klasser)) continue;
    for (const k of tolkaKlasser(r.klasser, r.ofargade_klasser) ?? []) lagg(k);
  }
  const standard = new Map(tolkaKlasser(STANDARDKLASSER, null)!.map((k) => [k.varde, k]));
  const ut = new Map(befintliga.map((k) => [k.varde, { ...k }]));
  for (const v of varden) {
    if (ut.has(v)) continue;
    const post = kanda.get(v);
    if (post) ut.set(v, { varde: v, namn: vanligast(post.namn)!, farg: !vanligast(post.ofargad) });
    else ut.set(v, { varde: v, namn: standard.get(v)?.namn ?? '', farg: true });
  }
  return [...ut.values()].sort((a, b) => a.varde - b.varde);
}

/**
 * Klasserna med en rad utan namn för varje värde i filen som saknar klass. Katalogens text har bara
 * klasser med namn, så en rad utan namn finns kvar i tabellen (med sitt fel) efter en sparning.
 */
export function medVarden(klasser: Klass[], varden: number[]): Klass[] {
  const saknas = varden.filter((v) => !klasser.some((k) => k.varde === v));
  if (!saknas.length) return klasser;
  return [...klasser, ...saknas.map((varde) => ({ varde, namn: '', farg: true }))].sort((a, b) => a.varde - b.varde);
}

const stor = (t: string) => t.charAt(0).toLocaleUpperCase('sv') + t.slice(1);
const KLASSFEL = [/^Kan inte tolka klasserna/, /^Klassvärden måste/, /^Ett klassvärde förekommer/];

/**
 * Ett fel från validera_rad() ("<id>: citering saknas") som fält och text för formuläret
 * ("Citering saknas"). Felet börjar med radens id, eller "(rad utan id)". Fel om ofärgade klasser
 * hör till klasserna. Ett fel som inte gäller ett fält får fält null.
 */
export function tolkaFel(fel: string, id: string | null): { falt: KatalogKolumn | null; text: string } {
  let t = fel;
  for (const prefix of [id ? `${id}: ` : null, '(rad utan id): ']) {
    if (prefix && t.startsWith(prefix)) {
      t = t.slice(prefix.length);
      break;
    }
  }
  // Fel i ett lager ("lagret Osäkerhet: fil: hittar inte filen") hör till lagren.
  if (/^lagret |^Två lager /.test(t)) return { falt: 'lager', text: stor(t) };
  if (KLASSFEL.some((m) => m.test(t))) return { falt: 'klasser', text: stor(t) };
  const m = /^([a-z_]+)(?=:| )/.exec(t);
  const kolumn = m && (KATALOG_KOLUMNER as readonly string[]).includes(m[1]) ? (m[1] as KatalogKolumn) : null;
  if (!kolumn) return { falt: null, text: stor(t) };
  const falt = kolumn === 'ofargade_klasser' ? 'klasser' : kolumn;
  return { falt, text: ETIKETT[kolumn] + t.slice(kolumn.length) };
}

/** Ett id som skapa_id() i R: gemener, a–z, siffror och bindestreck; å, ä och ö blir a, a och o. */
export function skapaId(text: string): string {
  return text
    .normalize('NFC')
    .replaceAll('>', ' over ')
    .replaceAll('<', ' under ')
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '')
    .replace(/ø/gi, 'o')
    .replace(/æ/gi, 'ae')
    .replace(/ß/g, 'ss')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '');
}

// Koordinatsystemens namn som de brukar skrivas. Övriga får namnet som GDAL ger.
const CRS_NAMN: Record<number, string> = {
  3006: 'SWEREF 99 TM',
  3035: 'ETRS89-extended / LAEA Europe',
  25833: 'ETRS89 / UTM zone 33N',
  4326: 'WGS 84',
  3857: 'WGS 84 / Pseudo-Mercator',
};

/** Koordinatsystemets namn, med EPSG-koden när den är känd ("SWEREF 99 TM (EPSG:3006)"). */
export function crsText(epsg: number | null, crs: string, medKod = true): string {
  const namn = (epsg !== null ? CRS_NAMN[epsg] : undefined) ?? (crs.trim() || (epsg !== null ? '' : 'Okänt'));
  if (epsg === null || !medKod) return namn || `EPSG:${epsg}`;
  return namn ? `${namn} (EPSG:${epsg})` : `EPSG:${epsg}`;
}

const tal = (n: number, decimaler = 0) => n.toLocaleString('sv-SE', { maximumFractionDigits: decimaler });

/** Storlek i byte som kB, MB eller GB med en decimal över 1 GB ("38 MB", "1,2 GB"). */
export function storlek(bytes: number): string {
  if (bytes >= 1e9) return `${tal(bytes / 1e9, 1)} GB`;
  if (bytes >= 1e6) return `${tal(bytes / 1e6)} MB`;
  return `${tal(bytes / 1e3)} kB`;
}

/** "0, 5 och 10". */
export function uppraknat(delar: string[]): string {
  if (delar.length <= 1) return delar.join('');
  return `${delar.slice(0, -1).join(', ')} och ${delar[delar.length - 1]}`;
}

/** Klasserna i översikten: "Viktigt (5), Mycket viktigt (10). Värdet 0 utan färg." */
export function klasstext(klasser: Klass[]): string {
  const fargade = klasser.filter((k) => k.farg).map((k) => `${k.namn} (${k.varde})`);
  const ofargade = klasser.filter((k) => !k.farg).map((k) => String(k.varde));
  const text = fargade.join(', ');
  if (!ofargade.length) return text;
  const utan = `${ofargade.length === 1 ? 'Värdet' : 'Värdena'} ${uppraknat(ofargade)} utan färg.`;
  return text ? `${text}. ${utan}` : utan;
}

/** Mappen som filen ligger i, med snedstreck ("NMK Trål" för "NMK Trål/Torsk.tif"). */
export const mappAv = (fil: string | null) => (fil ?? '').replace(/\\/g, '/').split('/').slice(0, -1).join('/');
const artnyckel = (art: string | null) => (art ?? '').trim().toLocaleLowerCase('sv');

// Fält som brukar vara lika för kartor i samma mapp (samma undersökning), för samma art och för alla.
const FRAN_MAPPEN: KatalogKolumn[] = ['projekt', 'kalla', 'licens', 'kontakt', 'sprak', 'farg'];
const FRAN_ARTEN: KatalogKolumn[] = ['vetenskapligt_namn', 'rodlista', 'simblasa', 'livsmiljo'];
const FRAN_ALLA: KatalogKolumn[] = ['licens', 'kontakt', 'sprak', 'farg'];

/**
 * Förslag från andra kartor: projekt, källa och liknande från kartor vars klassade fil ligger i samma
 * mapp, artens uppgifter (vetenskapligt namn, rödlistan …) från kartor över samma art, och det
 * vanligaste värdet bland alla kartor för licens, kontakt, språk och färgskala. Bara ifyllda värden.
 */
export function foreslaFranAndra(andra: Rad[], fil: string, art: string | null): Partial<Record<KatalogKolumn, string>> {
  const ut: Partial<Record<KatalogKolumn, string>> = {};
  const mapp = mappAv(fil);
  fyllVanligast(
    ut,
    andra.filter((r) => mappAv(r.fil_klassad) === mapp),
    FRAN_MAPPEN,
  );
  Object.assign(ut, franArten(andra, art));
  fyllVanligast(ut, andra, FRAN_ALLA);
  return ut;
}

/** Fälten som är artens egna (vetenskapligt namn, rödlistan, simblåsa och livsmiljö). */
export const ARTENS_FALT: readonly KatalogKolumn[] = FRAN_ARTEN;

/** Artens uppgifter från andra kartor över samma art (utan hänsyn till skiftläge): det vanligaste värdet. */
export function franArten(andra: Rad[], art: string | null): Partial<Record<KatalogKolumn, string>> {
  const ut: Partial<Record<KatalogKolumn, string>> = {};
  if (!tom(art)) {
    fyllVanligast(
      ut,
      andra.filter((r) => artnyckel(r.art) === artnyckel(art)),
      FRAN_ARTEN,
    );
  }
  return ut;
}

// Fyller fälten som saknas i `ut` med det vanligaste ifyllda värdet i raderna.
function fyllVanligast(ut: Partial<Record<KatalogKolumn, string>>, rader: Rad[], falt: KatalogKolumn[]) {
  for (const f of falt) {
    if (ut[f] !== undefined) continue;
    const v = vanligast(rader.map((r) => r[f]).filter((x): x is string => !tom(x)));
    if (v !== undefined) ut[f] = v;
  }
}

/** Numret på nästa version: den högsta publicerade plus ett. */
export function nastaVersion(publicerad: Karta | null, version: number | null): number {
  const nummer = (publicerad?.versioner ?? []).map((v) => v.version);
  return Math.max(0, version ?? 0, ...nummer) + 1;
}

const FALT: KatalogKolumn[] = ['art', 'vetenskapligt_namn', 'livsstadium', 'havsomrade', 'omrade', 'rodlista', 'fiskbarometern', 'simblasa', 'livsmiljo'];

/** Raden som portalens Karta, för förhandsvisningen av artkortet. */
export function kartaFranRad(r: Rad): Karta {
  return {
    id: r.id ?? '',
    titel: r.titel ?? '',
    projekt: r.projekt ?? '',
    kalla: r.kalla ?? '',
    citering: r.citering ?? '',
    ar: Number(r.ar) || 0,
    kvalitet: r.kvalitet,
    licens: r.licens ?? '',
    kontakt: r.kontakt ?? '',
    sprak: r.sprak === 'en' ? 'en' : 'sv',
    doi: r.doi,
    farg: r.farg ?? '',
    visas: r.visas !== 'nej',
    metadata: '',
    falt: Object.fromEntries(FALT.map((f) => [f, r[f]])),
    aktuellVersion: 1,
    versioner: [],
  };
}

/** Artkortet för raden, som på webbplatsens startsida. */
export function artgrupp(r: Rad): ArtGrupp {
  return grupperaArter([kartaFranRad(r)])[0];
}
