// Gränssnittets texter på svenska och engelska. Kartornas metadata visas på det språk den är skriven på.
import { skalgranser, type Faltnamn, type Lager } from './katalog';
import type { Sprak } from './rutt';

export const TEXT = {
  portalnamn: { sv: 'Fiskkartor', en: 'Fish maps' },
  undertitel: {
    sv: 'Viktiga områden för fisk i svenska hav och kustvatten – SLU Aqua',
    en: 'Important areas for fish in Swedish seas and coastal waters – SLU Aqua',
  },
  byt_sprak: { sv: 'In English', en: 'På svenska' },
  meny_start: { sv: 'Kartor', en: 'Maps' },
  meny_om: { sv: 'Om portalen', en: 'About' },
  meny_tillganglighet: { sv: 'Tillgänglighet', en: 'Accessibility' },
  meny: { sv: 'Meny', en: 'Menu' },
  stang_meny: { sv: 'Stäng menyn', en: 'Close menu' },
  avsandare: {
    sv: 'Fiskkartor tas fram av SLU Aqua, Institutionen för akvatiska resurser.',
    en: 'Fish maps is produced by SLU Aqua, Department of Aquatic Resources.',
  },
  huvudmeny: { sv: 'Huvudmeny', en: 'Main menu' },
  zooma_in: { sv: 'Zooma in', en: 'Zoom in' },
  zooma_ut: { sv: 'Zooma ut', en: 'Zoom out' },
  full_vy: { sv: 'Full vy: visa hela kartan', en: 'Full view: show the whole map' },
  kartbild: {
    sv: 'Karta. Flytta den med piltangenterna och zooma med plus och minus.',
    en: 'Map. Move it with the arrow keys and zoom with plus and minus.',
  },
  hoppa: { sv: 'Hoppa till innehållet', en: 'Skip to content' },
  institution: { sv: 'Institutionen för akvatiska resurser', en: 'Department of Aquatic Resources' },
  slu_alt: { sv: 'SLU, Sveriges lantbruksuniversitet', en: 'SLU, Swedish University of Agricultural Sciences' },
  lagerval: { sv: 'Lagerval', en: 'Layers' },
  till_traffarna: { sv: 'Till träffarna', en: 'Back to results' },
  visa_mer: { sv: 'Visa mer om kartan', en: 'Show more about the map' },
  visa_mindre: { sv: 'Visa mindre', en: 'Show less' },
  laddar_katalog: { sv: 'Hämtar kartkatalogen …', en: 'Loading the map catalogue …' },
  katalog_fel: { sv: 'Kartkatalogen kunde inte hämtas.', en: 'The map catalogue could not be loaded.' },
  forsok_igen: { sv: 'Försök igen', en: 'Try again' },
  kontakt: { sv: 'Frågor', en: 'Questions' },
  hitta_karta: { sv: 'Hitta en fiskkarta', en: 'Find a fish map' },
  start_ingress: {
    sv: 'Kartor över områden som är viktiga för fisk i svenska hav och kustvatten, framtagna av SLU Aqua. Sök på art, område eller projekt, eller bläddra bland arterna nedan.',
    en: 'Maps of areas that are important for fish in Swedish seas and coastal waters, produced by SLU Aqua. Search by species, area or project, or browse the species below.',
  },
  lasa_rubrik: { sv: 'Så läser du kartorna', en: 'How to read the maps' },
  lasa_klassad: {
    sv: 'Klassade kartor visar områden som är viktiga eller mycket viktiga för arten under ett livsstadium.',
    en: 'Classified maps show areas that are important or very important for the species at a life stage.',
  },
  lasa_kontinuerlig: { sv: 'Kontinuerliga kartor visar modellens sannolikhet.', en: "Continuous maps show the model's probability." },
  lasa_lank: { sv: 'Mer om kartorna och metoderna', en: 'More about the maps and methods' },
  viktigt: { sv: 'Viktigt', en: 'Important' },
  mycket_viktigt: { sv: 'Mycket viktigt', en: 'Very important' },
  lag: { sv: 'låg', en: 'low' },
  hog: { sv: 'hög', en: 'high' },
  oppna_karta: { sv: 'Öppna kartan', en: 'Open the map' },
  sok_etikett: { sv: 'Sök art, område eller projekt', en: 'Search species, area or project' },
  sok_platshallare: { sv: 'Till exempel torsk, Gadus morhua eller Östersjön', en: 'For example cod, Gadus morhua or Baltic' },
  sok_platshallare_kort: { sv: 'Till exempel torsk eller Östersjön', en: 'For example cod or Baltic' },
  filter_rubrik: { sv: 'Filtrera', en: 'Filter' },
  fler_filter: { sv: 'Fler filter', en: 'More filters' },
  sok_knapp: { sv: 'Sök', en: 'Search' },
  rensa_filter: { sv: 'Rensa filter', en: 'Clear filters' },
  visa_farre: { sv: 'Visa färre', en: 'Show fewer' },
  visa_alla_kartor: { sv: 'Visa alla kartor', en: 'Show all maps' },
  inga_filter: { sv: 'Inga filter passar sökningen.', en: 'No filters match the search.' },
  inga_traffar: {
    sv: 'Inga kartor matchar. Ta bort ett filter eller ändra sökningen.',
    en: 'No maps match. Remove a filter or change the search.',
  },
  falt_projekt: { sv: 'Projekt', en: 'Project' },
  falt_art: { sv: 'Art', en: 'Species' },
  falt_livsstadium: { sv: 'Livsstadium', en: 'Life stage' },
  falt_havsomrade: { sv: 'Havsområde', en: 'Sea area' },
  falt_kalla: { sv: 'Källa', en: 'Source' },
  falt_ar: { sv: 'År', en: 'Year' },
  falt_rodlista: { sv: 'Rödlistan', en: 'Red List' },
  falt_livsmiljo: { sv: 'Livsmiljö', en: 'Habitat' },
  falt_simblasa: { sv: 'Simblåsa', en: 'Swim bladder' },
  alla_kartor: { sv: 'Alla kartor', en: 'All maps' },
  traffar: { sv: 'Träffar', en: 'Results' },
  visa_lager: { sv: 'Visa', en: 'Show' },
  lager_klassad: { sv: 'Klassad', en: 'Classified' },
  lager_kontinuerlig: { sv: 'Kontinuerlig', en: 'Continuous' },
  opacitet: { sv: 'Opacitet', en: 'Opacity' },
  bakgrundskarta: { sv: 'Bakgrundskarta', en: 'Background map' },
  bakgrund_carto: { sv: 'CARTO', en: 'CARTO' },
  bakgrund_ingen: { sv: 'Ingen', en: 'None' },
  laddar_karta: { sv: 'Laddar kartan …', en: 'Loading the map …' },
  kartfil_fel: {
    sv: 'Kartfilen kunde inte hämtas. Ladda om sidan eller försök igen senare.',
    en: 'The map file could not be loaded. Reload the page or try again later.',
  },
  karta_finns_inte: { sv: 'Kartan finns inte', en: 'Map not found' },
  karta_finns_inte_text: {
    sv: 'Det finns ingen karta med den adressen. Den kan ha bytt namn, eller så är länken fel.',
    en: 'There is no map at this address. It may have been renamed, or the link is wrong.',
  },
  till_alla_kartor: { sv: 'Till alla kartor', en: 'To all maps' },
  varde_under_pekaren: { sv: 'Värde under pekaren', en: 'Value under the pointer' },
  legend: { sv: 'Teckenförklaring', en: 'Legend' },
  sannolikhet: { sv: 'Sannolikhet', en: 'Probability' },
  om_kartan: { sv: 'Om kartan', en: 'About the map' },
  citera: { sv: 'Citera kartan', en: 'Cite the map' },
  kopiera_citering: { sv: 'Kopiera citering', en: 'Copy citation' },
  kopierad: { sv: 'Kopierad', en: 'Copied' },
  kopiera_fel: { sv: 'Kunde inte kopiera. Markera texten och kopiera den själv.', en: 'Could not copy. Select the text and copy it yourself.' },
  ladda_ned: { sv: 'Ladda ned', en: 'Download' },
  klassad_karta: { sv: 'Klassad karta', en: 'Classified map' },
  kontinuerlig_karta: { sv: 'Kontinuerlig karta', en: 'Continuous map' },
  metadata_json: { sv: 'Metadata (JSON)', en: 'Metadata (JSON)' },
  metadata_text: { sv: 'Metadata (text)', en: 'Metadata (text)' },
  original_info: {
    sv: 'Kartfilerna laddas ned som de publicerades, i sitt eget koordinatsystem',
    en: 'The map files are downloaded as published, in their own coordinate system',
  },
  versioner: { sv: 'Versioner', en: 'Versions' },
  inte_aktuell: {
    sv: 'Kartan är inte längre aktuell. Den finns kvar här så att länkar och citeringar fungerar.',
    en: 'This map is no longer current. It remains here so that links and citations keep working.',
  },
  nyare_version: { sv: 'Det finns en nyare version av kartan.', en: 'There is a newer version of this map.' },
  kopiera_lank: { sv: 'Kopiera länk till vyn', en: 'Copy link to this view' },
  spara_bild: { sv: 'Spara som bild', en: 'Save as image' },
  sparar_bild: { sv: 'Sparar bilden …', en: 'Saving the image …' },
  bild_utan_bakgrund: {
    sv: 'Bakgrundskartan tillåter inte export – sparar utan bakgrund',
    en: 'The background map does not allow export – saving without it',
  },
  bild_fel: { sv: 'Bilden kunde inte sparas. Försök igen.', en: 'The image could not be saved. Try again.' },
  kartdata: { sv: 'Kartdata', en: 'Map data' },
  visas_nu: { sv: 'visas nu', en: 'shown now' },
  oversiktsvarde: { sv: 'Översiktsvärde – zooma in för exakt värde', en: 'Overview value – zoom in for the exact value' },
} as const satisfies Record<string, Record<Sprak, string>>;

export type Nyckel = keyof typeof TEXT;

export function t(nyckel: Nyckel, lang: Sprak): string {
  return TEXT[nyckel][lang];
}

/** Enheten för ett kontinuerligt lager: "Sannolikhet" / "Probability", annars lagrets egen enhet. */
export function lagerEnhet(l: Lager, lang: Sprak): string {
  if (l.typ !== 'kontinuerlig' || l.enhet === 'sannolikhet') return t('sannolikhet', lang);
  return l.enhet.charAt(0).toUpperCase() + l.enhet.slice(1);
}

/**
 * Ett tal på skalan (teckenförklaring, värde under pekaren): högst tre värdesiffror, men aldrig färre
 * heltalssiffror än talet har, med sidans decimaltecken. 0,5 / 0.5, 0,0123, 2 500 / 2,500.
 */
export function skaltal(x: number, lang: Sprak): string {
  if (!Number.isFinite(x)) return '—';
  const avrundat = Math.abs(x) >= 100 ? Math.round(x) : Number(x.toPrecision(3));
  return new Intl.NumberFormat(lang === 'en' ? 'en-GB' : 'sv-SE', { maximumFractionDigits: 10 }).format(avrundat);
}

/**
 * Färgskalans ändar och mitt som text (teckenförklaringen och bilden). Har lagret värden under eller
 * över skalan står ≤ eller ≥ framför änden, eftersom de värdena får ändens färg.
 */
export function skalandar(l: Lager, lang: Sprak): { min: string; mitt: string; max: string } {
  const g = skalgranser(l);
  const under = l.typ === 'kontinuerlig' && l.min < g.min;
  const over = l.typ === 'kontinuerlig' && l.max > g.max;
  return {
    min: `${under ? '≤ ' : ''}${skaltal(g.min, lang)}`,
    mitt: skaltal((g.min + g.max) / 2, lang),
    max: `${over ? '≥ ' : ''}${skaltal(g.max, lang)}`,
  };
}

/** Sidans titel: "Om portalen – Fiskkartor", eller bara portalens namn. */
export function sidtitel(del: string | null, lang: Sprak): string {
  return del ? `${del} – ${t('portalnamn', lang)}` : t('portalnamn', lang);
}

/** "1 karta", "3 kartor" / "1 map", "3 maps". */
export function antalKartor(n: number, lang: Sprak): string {
  if (lang === 'en') return `${n} ${n === 1 ? 'map' : 'maps'}`;
  return `${n} ${n === 1 ? 'karta' : 'kartor'}`;
}

/** "58 arter, 75 kartor" / "58 species, 75 maps". */
export function antalArterKartor(arter: number, kartor: number, lang: Sprak): string {
  if (lang === 'en') return `${arter} species, ${antalKartor(kartor, lang)}`;
  return `${arter} ${arter === 1 ? 'art' : 'arter'}, ${antalKartor(kartor, lang)}`;
}

/** "Visa alla 58 arter" / "Show all 58 species". */
export function visaAllaArter(n: number, lang: Sprak): string {
  return lang === 'en' ? `Show all ${n} species` : `Visa alla ${n} arter`;
}

/** "Visa alla (31)" / "Show all (31)". */
export function visaAlla(n: number, lang: Sprak): string {
  return lang === 'en' ? `Show all (${n})` : `Visa alla (${n})`;
}

/** Etiketten för ett filterfält. */
export function faltEtikett(f: Faltnamn, lang: Sprak): string {
  return t(`falt_${f}` as Nyckel, lang);
}

/** "Visa version 2" / "Show version 2". */
export function visaVersion(n: number, lang: Sprak): string {
  return lang === 'en' ? `Show version ${n}` : `Visa version ${n}`;
}

/** "Version 9 finns inte. Visar version 2." */
export function versionSaknas(begard: string, visad: number, lang: Sprak): string {
  return lang === 'en'
    ? `Version ${begard} does not exist. Showing version ${visad}.`
    : `Version ${begard} finns inte. Visar version ${visad}.`;
}
