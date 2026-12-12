// Hjälpfunktioner för en ny omgång (Red-Omgang). Varje rad i omgången byggs av lager, i den här
// ordningen: de gemensamma förslagen från andra kartor, förslagen för raden (ur filnamnet och från andra
// kartor över samma art), det man har skrivit under Gemensamt, värdena ur en uppladdad Exceltabell och
// sist det man har skrivit på raden. Ett senare lager vinner, så ett förslag ersätter aldrig något inskrivet. Här finns också kontrollen per rad, id som krockar, parningen av Excelrader, namnen i
// tabellen, utfallet efter Publicera och en kö som begränsar hur många anrop som körs samtidigt.
import type { Klass } from '../lib/katalog';
import type { Filfakta, Forslag, KatalogKolumn, Rad, Status } from './api';
import { ARTENS_FALT, franArten, mappAv, skapaId, tolkaFel, tolkaKlasser, tomRad, uppraknat, vanligast, type FelPost } from './kartrad';
import { grupperaModeller, lagerText, modellensLager, tolkaLager, type LagerInst } from './lager';

/** Fälten som fylls i en gång för hela omgången. Titel, id, art och livsstadium fylls i per rad. */
export const GEMENSAMMA: readonly KatalogKolumn[] = [
  'sprak', 'projekt', 'kalla', 'citering', 'ar', 'licens', 'kontakt', 'doi', 'skala_kalla', 'enhet', 'klasser',
  'ofargade_klasser', 'havsomrade', 'farg', 'kvalitet',
];

/** Värden för några av katalogens fält. null i `egna` betyder att fältet har tömts på raden. */
export type Lager = Partial<Record<KatalogKolumn, string | null>>;
/** Varifrån ett fälts värde kommer. */
export type Kalla = 'gemensam' | 'forslag' | 'excel' | 'egen';

export type Omgangsrad = {
  /** Den klassade filen, exakt som servern listade den (en disk från macOS kan ha NFD-namn). */
  fil: string;
  forslag: Lager;
  excel: Lager;
  egna: Lager;
  /** Kontinuerliga filer med samma namn i andra mappar; den första är förslaget. */
  kandidater: string[];
  /**
   * Modellens andra filer (grupperaModeller): kartan får lager, ett för `fil` och ett för varje fil här.
   * Tom för en karta med en fil.
   */
  lagerfiler: string[];
  /**
   * Användaren har själv valt kartans filer (Lägg till som lager, Gör till egen karta): raden grupperas
   * inte om när filerna väljs igen.
   */
  fastaLager?: boolean;
  /** Raden som den sparades senast (grund för nästa sparning), null för en ny rad. */
  grund: Rad | null;
  status: Status | null;
  version: number | null;
};

export function nyRad(fil: string): Omgangsrad {
  return { fil, forslag: {}, excel: {}, egna: {}, kandidater: [], lagerfiler: [], grund: null, status: null, version: null };
}

const har = (v: string | null | undefined): v is string => typeof v === 'string' && v.trim() !== '';

/** Filen som nyckel: NFC, snedstreck och utan blanksteg runt, så att samma fil i NFD och NFC är samma. */
export const filnyckel = (fil: string | null | undefined) => (fil ?? '').trim().replace(/\\/g, '/').normalize('NFC');

/** Förslagen ur filnamnet (POST /api/forslag) som ett lager. Id:t räknas fram ur titel och år. */
export function franForslag(s: Forslag): Pick<Omgangsrad, 'forslag' | 'kandidater'> {
  const forslag: Lager = {};
  const satt = (f: KatalogKolumn, v: string | null | undefined) => {
    if (har(v)) forslag[f] = v;
  };
  satt('titel', s.titel);
  satt('art', s.art);
  satt('livsstadium', s.livsstadium);
  satt('omrade', s.omrade);
  satt('ar', s.ar === null ? null : String(s.ar));
  satt('fil_kontinuerlig', s.kontinuerlig[0]);
  return { forslag, kandidater: [...s.kontinuerlig] };
}

/** Artens uppgifter från andra kartor, uppslagna på artens namn. */
export function artensUppgifter(andra: Rad[]): (art: string | null) => Lager {
  const minne = new Map<string, Lager>();
  return (art) => {
    const nyckel = (art ?? '').trim().toLocaleLowerCase('sv');
    if (!nyckel) return {};
    if (!minne.has(nyckel)) minne.set(nyckel, franArten(andra, art));
    return minne.get(nyckel)!;
  };
}

/**
 * Raden som den sparas: lagren i tur och ordning (gemensamma förslag, radens förslag, det inskrivna
 * gemensamma, Excel, egna), med den klassade filen exakt som den valdes. `gemForslag` är de gemensamma
 * fält som fortfarande är förslag från andra kartor; resten av det gemensamma är inskrivet och går före
 * förslagen ur filnamnet (till exempel året). Klasserna och deras ofärgade värden följer med varandra från
 * samma lager. Id:t följer titel och år så länge det inte är skrivet (i tabellen eller på raden); en sparad
 * rad behåller sitt id. `kalla` säger varifrån varje ifyllt värde kommer.
 */
export function sammanstall(
  gemensamt: Lager,
  r: Omgangsrad,
  arter: (art: string | null) => Lager = () => ({}),
  gemForslag: readonly KatalogKolumn[] = [],
  kontinuerlig = false,
  lagerinfo?: { inst: Record<string, LagerInst>; fakta: (fil: string) => Filfakta | null | undefined },
): { rad: Rad; kalla: Partial<Record<KatalogKolumn, Kalla>> } {
  const rad = tomRad();
  const kalla: Partial<Record<KatalogKolumn, Kalla>> = {};
  const lagg = (lager: Lager, k: Kalla, falt: readonly KatalogKolumn[] = Object.keys(lager) as KatalogKolumn[]) => {
    for (const f of falt) {
      if (f === 'fil_klassad' || f === 'visas' || f === 'ofargade_klasser' || !(f in lager)) continue;
      const v = lager[f];
      if (k !== 'egen' && !har(v)) continue;
      rad[f] = har(v) ? v : null;
      kalla[f] = k;
      if (f === 'klasser') {
        rad.ofargade_klasser = har(lager.ofargade_klasser) ? lager.ofargade_klasser : null;
        kalla.ofargade_klasser = k;
      }
    }
  };
  lagg(gemensamt, 'gemensam', GEMENSAMMA.filter((f) => gemForslag.includes(f)));
  lagg(r.forslag, 'forslag');
  lagg(gemensamt, 'gemensam', GEMENSAMMA.filter((f) => !gemForslag.includes(f)));
  lagg(r.excel, 'excel');
  lagg(r.egna, 'egen');
  // Ofärgade värden utan egna klasser i samma lager (till exempel bara i tabellen).
  for (const [lager, k] of [
    [r.excel, 'excel'],
    [r.egna, 'egen'],
  ] as const) {
    if ('ofargade_klasser' in lager && !('klasser' in lager) && (k === 'egen' || har(lager.ofargade_klasser))) {
      rad.ofargade_klasser = har(lager.ofargade_klasser) ? lager.ofargade_klasser : null;
      kalla.ofargade_klasser = k;
    }
  }
  // Har användaren valt kartans filer själv följer ingen föreslagen kontinuerlig fil med.
  if (r.fastaLager && kalla.fil_kontinuerlig === 'forslag') {
    rad.fil_kontinuerlig = null;
    delete kalla.fil_kontinuerlig;
  }
  const art = arter(rad.art);
  for (const f of ARTENS_FALT) {
    if (kalla[f] === 'excel' || kalla[f] === 'egen' || !har(art[f])) continue;
    rad[f] = art[f]!;
    kalla[f] = 'forslag';
  }
  if (kalla.id !== 'excel' && kalla.id !== 'egen') {
    if (r.grund?.id) {
      rad.id = r.grund.id;
      kalla.id = 'egen';
    } else if (har(rad.titel)) {
      rad.id = skapaId([rad.titel, rad.ar].filter(Boolean).join(' ')) || null;
      kalla.id = 'forslag';
    } else {
      rad.id = null;
      delete kalla.id;
    }
  }
  if (r.lagerfiler.length) {
    // En modell med flera filer: kartan får ett lager per fil (kolumnen lager), med omgångens inställningar
    // för varje lager. De äldre kolumnerna för filer och klasser är tomma.
    const lager = modellensLager([r.fil, ...r.lagerfiler], lagerinfo?.inst ?? {}, lagerinfo?.fakta ?? (() => null), {
      klasser: rad.klasser,
      ofargade: rad.ofargade_klasser,
    });
    rad.lager = lagerText(lager);
    for (const f of ['fil_klassad', 'fil_kontinuerlig', 'klasser', 'ofargade_klasser', 'skala_kalla', 'enhet'] as const) {
      rad[f] = null;
      delete kalla[f];
    }
    // Färgskalan väljs per lager; kartans egen (som katalogen kräver) används inte för lagren.
    if (!har(rad.farg)) rad.farg = 'hav';
  } else if (kontinuerlig) {
    // En kontinuerlig fil (till exempel en modells sannolikhet) blir kartans kontinuerliga fil. Kartan har
    // ingen klassad fil och därför inga klasser.
    rad.fil_klassad = null;
    rad.fil_kontinuerlig = r.fil;
    for (const f of ['fil_kontinuerlig', 'klasser', 'ofargade_klasser'] as const) delete kalla[f];
    rad.klasser = null;
    rad.ofargade_klasser = null;
  } else {
    rad.fil_klassad = r.fil;
  }
  return { rad, kalla };
}

export const tomRadIOmgangen = (r: Omgangsrad) => !Object.keys(r.egna).length && !Object.keys(r.excel).length && r.grund === null;
/** En rad som verktyget får gruppera: inget inskrivet och inga filer som användaren har valt själv. */
export const friForGruppering = (r: Omgangsrad) => tomRadIOmgangen(r) && !r.fastaLager;

/**
 * Lägger raden `fran`:s filer (filen och dess lager) som lager i raden `till`; raden `fran` försvinner.
 * Användarens val: ingen av raderna grupperas om. Raderna anges med filnyckel.
 */
export function laggTillSomLager(rader: Omgangsrad[], till: string, fran: string): Omgangsrad[] {
  const f = rader.find((r) => filnyckel(r.fil) === fran);
  if (!f || fran === till || !rader.some((r) => filnyckel(r.fil) === till)) return rader;
  return rader
    .filter((r) => r !== f)
    .map((r) => (filnyckel(r.fil) === till ? { ...r, lagerfiler: [...r.lagerfiler, f.fil, ...f.lagerfiler], fastaLager: true } : r));
}

/**
 * Gör filen `fil` (ett av radens lager) till en egen karta, direkt efter raden. Användarens val: ingen av
 * raderna grupperas om. Den nya raden har inga förslag än (POST /api/forslag).
 */
export function delaUt(rader: Omgangsrad[], rad: string, fil: string): Omgangsrad[] {
  const i = rader.findIndex((r) => filnyckel(r.fil) === rad);
  if (i < 0 || !rader[i].lagerfiler.some((x) => filnyckel(x) === filnyckel(fil))) return rader;
  const kvar = { ...rader[i], lagerfiler: rader[i].lagerfiler.filter((x) => filnyckel(x) !== filnyckel(fil)), fastaLager: true };
  const egen = { ...nyRad(rader[i].lagerfiler.find((x) => filnyckel(x) === filnyckel(fil))!), fastaLager: true };
  return [...rader.slice(0, i), kvar, egen, ...rader.slice(i + 1)];
}

/**
 * Raderna med filerna från samma modell ihopslagna (grupperaModeller), som ett förslag: gruppens första
 * rad får de andras filer som lager, och deras rader försvinner. Rader där användaren har valt filerna
 * själv (fastaLager) rörs inte. Filer vars förslag ur filnamnet ger samma titel, art,
 * livsstadium, område och år är samma karta; en fil utan förslag på art är en egen karta. En rad med
 * något inskrivet, värden ur en tabell eller ett sparat utkast slås aldrig ihop med en annan.
 */
export function slaIhopModeller(rader: Omgangsrad[]): Omgangsrad[] {
  const lediga = rader.filter(friForGruppering);
  const karta = (r: Omgangsrad) =>
    r.forslag.art ? JSON.stringify((['titel', 'art', 'livsstadium', 'omrade', 'ar'] as const).map((f) => r.forslag[f] ?? null)) : null;
  const grupper = grupperaModeller(lediga.map((r) => ({ fil: r.fil, karta: karta(r) })));
  const forsta = new Map<string, string[]>();
  const borta = new Set<string>();
  for (const g of grupper) {
    if (g.length < 2) continue;
    forsta.set(filnyckel(g[0]), g.slice(1));
    for (const f of g.slice(1)) borta.add(filnyckel(f));
  }
  return rader
    .filter((r) => !borta.has(filnyckel(r.fil)))
    .map((r) => (forsta.has(filnyckel(r.fil)) ? { ...r, lagerfiler: forsta.get(filnyckel(r.fil))! } : friForGruppering(r) ? { ...r, lagerfiler: [] } : r));
}

/**
 * Raderna utan de filer som en annan rad i omgången använder som sin kontinuerliga fil (till exempel
 * abborre_ensemble_wmean_d0-6m.tif bredvid abborre_ensemble_binary_d0-6m.tif): de blir inga egna kartor.
 * En rad med något inskrivet, värden ur en tabell eller ett sparat utkast behålls alltid.
 */
export function slaIhop(rader: Omgangsrad[]): Omgangsrad[] {
  const kont = new Map<string, string>();
  for (const r of rader) {
    // En modell med lager, eller filer som användaren har valt själv, använder inte förslaget på en
    // kontinuerlig fil.
    if (r.lagerfiler.length || r.fastaLager) continue;
    const k = 'fil_kontinuerlig' in r.egna ? r.egna.fil_kontinuerlig : r.forslag.fil_kontinuerlig;
    if (k) kont.set(filnyckel(k), filnyckel(r.fil));
  }
  return rader.filter((r) => {
    const agare = kont.get(filnyckel(r.fil));
    return !(agare && agare !== filnyckel(r.fil) && friForGruppering(r));
  });
}

/**
 * Om filen är kontinuerlig: fler än 50 olika värden, eller värden som inte är heltal mellan 0 och 254 och
 * alltså inte kan vara klasser. null medan filens fakta läses eller när filen inte gick att läsa.
 */
export function arKontinuerlig(fakta: Filfakta | null | undefined): boolean | null {
  if (!fakta || fakta.min === null || fakta.max === null) return null;
  if (fakta.varden === null) return true;
  return fakta.varden.some((v) => v !== Math.round(v) || v < 0 || v > 254);
}

/**
 * Förslag på de gemensamma uppgifterna från kartor i samma mapp som den första filen (projekt, källa,
 * licens och liknande, och klasserna med sina ofärgade värden), annars det vanligaste bland alla kartor.
 */
export function gemensammaForslag(andra: Rad[], filer: string[]): Lager {
  if (!filer.length) return {};
  const mapp = mappAv(filer[0]);
  const imappen = andra.filter((r) => mappAv(r.fil_klassad) === mapp);
  const ut: Lager = {};
  // Samma regler som för en karta (foreslaFranAndra), men bara för de gemensamma fälten.
  const falt: KatalogKolumn[] = ['projekt', 'kalla', 'licens', 'kontakt', 'sprak', 'farg'];
  for (const f of falt) {
    const v = vanligast(imappen.map((r) => r[f]).filter(har)) ?? (['projekt', 'kalla'].includes(f) ? undefined : vanligast(andra.map((r) => r[f]).filter(har)));
    if (v !== undefined) ut[f] = v;
  }
  const klasser = vanligast(imappen.filter((r) => har(r.klasser)).map((r) => JSON.stringify([r.klasser, r.ofargade_klasser ?? null])));
  if (klasser) {
    const [k, o] = JSON.parse(klasser) as [string, string | null];
    ut.klasser = k;
    if (har(o)) ut.ofargade_klasser = o;
  }
  return ut;
}

export type Varning = { text: string; silhuett?: true };
export type Bedomning = { typ: 'vantar' | 'klar' | 'varning' | 'fel'; fel: FelPost[]; varningar: Varning[] };

/** Filens värden som inte finns bland radens klasser, som ett fel; null när alla finns. */
function klassfel(varden: number[] | null, rad: Rad): FelPost | null {
  const klasser = tolkaKlasser(rad.klasser, rad.ofargade_klasser);
  if (!varden?.length || !klasser) return null;
  const saknas = varden.filter((v) => !klasser.some((k) => k.varde === v));
  if (!saknas.length) return null;
  const text =
    saknas.length === 1
      ? `Värdet ${saknas[0]} finns inte bland klasserna`
      : `Värdena ${uppraknat(saknas.map(String))} finns inte bland klasserna`;
  return { falt: 'klasser', text };
}

/**
 * Kontrollen av en rad: felen från servern (POST /api/kontrollera, med id:t som skickades), ett id som
 * krockar, filens kontroll (filfakta) och filens värden mot klasserna. En art utan silhuett och filens
 * varningar är varningar. Raden väntar tills både servern och filen har svarat, om inget fel redan syns.
 */
export function bedom(o: {
  rad: Rad;
  server: { id: string | null; fel: string[] } | null;
  fakta: { fakta: Filfakta | null; fel: string | null } | null;
  silhuett: boolean;
  idfel: string | null;
  /** Fakta för lagrens filer (en karta med lager). */
  lagerfakta?: (fil: string) => { fakta: Filfakta | null; fel: string | null } | null;
}): Bedomning {
  const serverfel: FelPost[] = (o.server?.fel ?? []).map((t) => tolkaFel(t, o.server!.id));
  const varningar: Varning[] = [];
  const lager = o.rad.lager ? tolkaLager(o.rad.lager) : null;
  if (lager) {
    // Varje lagers fil: läsfel, kontrollens fel och varningar, och ett klassat lagers värden mot dess klasser.
    // De kommer före kontrollens fel: ett lager utan typ (filen är inte läst, går inte att läsa eller har
    // inga värden) får kontrollens "typ saknas", men det är filen som är felet, så det felet visas inte.
    const fel: FelPost[] = [];
    const utanTyp = new Set<string>();
    let vantar = false;
    for (const l of lager) {
      const f = l.fil ? o.lagerfakta?.(l.fil) : null;
      const namn = `Lagret ${l.namn ?? l.id}`;
      if (!l.typ) utanTyp.add(`${namn}: typ`);
      if (!f) {
        vantar = true;
        continue;
      }
      const forut = fel.length;
      if (f.fel) fel.push({ falt: 'lager', text: `${namn}: filen gick inte att läsa: ${f.fel}` });
      for (const k of f.fakta?.kontroll ?? []) {
        if (k.typ === 'fel') fel.push({ falt: 'lager', text: `${namn}: ${k.text}` });
        else if (k.typ === 'varning') varningar.push({ text: `${namn}: ${k.text}` });
      }
      if (!l.typ && fel.length === forut) {
        fel.push({ falt: 'lager', text: `${namn}: filens värden räcker inte för att avgöra om lagret är klassat eller kontinuerligt.` });
      }
      if (l.typ === 'klassad') {
        // Lagrets klasser namnges under Lager bland de gemensamma uppgifterna.
        const k = tolkaKlasser(l.klasser, l.ofargade_klasser);
        const saknas = k ? (f.fakta?.varden ?? []).filter((v) => !k.some((x) => x.varde === v)) : [];
        if (saknas.length) {
          const vardena = `${saknas.length === 1 ? 'värdet' : 'värdena'} ${uppraknat(saknas.map(String))}`;
          fel.push({ falt: 'lager', text: `${namn}: skriv vad ${vardena} betyder under Lager i Gemensamt för alla.` });
        }
      }
    }
    fel.push(...serverfel.filter((f) => ![...utanTyp].some((t) => f.text.startsWith(t))));
    if (o.idfel) fel.push({ falt: 'id', text: o.idfel });
    if (har(o.rad.art) && !o.silhuett) varningar.push({ text: 'Arten saknar silhuett.', silhuett: true });
    const typ = fel.length ? 'fel' : !o.server || vantar ? 'vantar' : varningar.length ? 'varning' : 'klar';
    return { typ, fel, varningar };
  }
  const fel = serverfel;
  if (o.idfel) fel.push({ falt: 'id', text: o.idfel });
  const kontinuerlig = !o.rad.fil_klassad && !!o.rad.fil_kontinuerlig;
  const filfalt = kontinuerlig ? 'fil_kontinuerlig' : 'fil_klassad';
  if (o.fakta?.fel) fel.push({ falt: filfalt, text: `Filen gick inte att läsa: ${o.fakta.fel}` });
  if (o.fakta?.fakta) {
    for (const k of o.fakta.fakta.kontroll) {
      if (k.typ === 'fel') fel.push({ falt: filfalt, text: k.text });
      else if (k.typ === 'varning') varningar.push({ text: k.text });
    }
    // En kontinuerlig fil har inga klasser att kontrollera.
    const k = kontinuerlig ? null : klassfel(o.fakta.fakta.varden, o.rad);
    if (k) fel.push(k);
  }
  if (har(o.rad.art) && !o.silhuett) varningar.push({ text: 'Arten saknar silhuett.', silhuett: true });
  const typ = fel.length ? 'fel' : !o.server || !o.fakta ? 'vantar' : varningar.length ? 'varning' : 'klar';
  return { typ, fel, varningar };
}

/** En rad som vyn visar den: raden som den sparas, varifrån värdena kommer, kontrollen och miniatyren. */
export type Radvy = {
  r: Omgangsrad;
  nyckel: string;
  /** Namnet i tabellen (filens namn, eller sökvägen när två filer har samma namn). */
  namn: string;
  rad: Rad;
  kalla: Partial<Record<KatalogKolumn, Kalla>>;
  bedomning: Bedomning;
  /** Miniatyrens adress, null när den inte gick att göra och undefined medan den görs. */
  miniatyr: string | null | undefined;
};

export function rakna(b: Bedomning[]): Record<Bedomning['typ'], number> {
  const ut = { klar: 0, varning: 0, fel: 0, vantar: 0 };
  for (const x of b) ut[x.typ]++;
  return ut;
}

/**
 * Id som inte går att använda: samma id på två rader i omgången, eller ett id som redan finns i
 * katalogen för en rad som inte har sparats med det id:t.
 */
export function idFel(rader: { id: string | null; grundId: string | null }[], katalog: ReadonlySet<string>): (string | null)[] {
  const antal = new Map<string, number>();
  for (const r of rader) if (r.id) antal.set(r.id, (antal.get(r.id) ?? 0) + 1);
  return rader.map(({ id, grundId }) => {
    if (!id) return null;
    if (antal.get(id)! > 1) return `Id:t ${id} används av en annan karta i omgången`;
    if (katalog.has(id) && grundId !== id) return `Det finns redan en karta med id:t ${id}`;
    return null;
  });
}

/**
 * Fyller i raderna ur en Exceltabell (POST /api/excel). Tabellens rader paras med omgångens på
 * fil_klassad, eller på fil_kontinuerlig för en rad utan klassad fil (NFC, snedstreck). Tabellens ifyllda värden blir radens Excellager och ersätter det man
 * skrivit på raden i samma fält; den klassade filen och visas tas inte från tabellen. Ger de nya raderna,
 * hur många som fylldes i och tabellens filer som inte finns i omgången.
 */
export function fyllFranExcel(rader: Omgangsrad[], tabell: Rad[]): { rader: Omgangsrad[]; ifyllda: number; okanda: string[] } {
  const index = new Map(rader.map((r, i) => [filnyckel(r.fil), i]));
  const ut = [...rader];
  const ifyllda = new Set<number>();
  const okanda: string[] = [];
  for (const t of tabell) {
    // En kontinuerlig karta utan klassad fil paras på sin kontinuerliga fil.
    const nyckel = filnyckel(t.fil_klassad) || filnyckel(t.fil_kontinuerlig);
    if (!nyckel) continue;
    const i = index.get(nyckel);
    if (i === undefined) {
      if (!okanda.includes(nyckel)) okanda.push(nyckel);
      continue;
    }
    if (ifyllda.has(i)) continue;
    ifyllda.add(i);
    const excel: Lager = {};
    for (const [f, v] of Object.entries(t) as [KatalogKolumn, string | null][]) {
      if (f !== 'fil_klassad' && f !== 'visas' && har(v)) excel[f] = v.trim();
    }
    const egna = Object.fromEntries(Object.entries(ut[i].egna).filter(([f]) => !(f in excel))) as Lager;
    ut[i] = { ...ut[i], excel, egna };
  }
  return { rader: ut, ifyllda: ifyllda.size, okanda };
}

/**
 * Raderna som försvinner ur omgången när filerna `filer` väljs och som har något som går förlorat: egna
 * uppgifter, värden ur en tabell eller ett sparat utkast. Förslagen görs om och räknas inte.
 */
export function bortvalda(rader: Omgangsrad[], filer: string[]): Omgangsrad[] {
  const kvar = new Set(filer.map(filnyckel));
  return rader.filter(
    (r) => !kvar.has(filnyckel(r.fil)) && (Object.keys(r.egna).length > 0 || Object.keys(r.excel).length > 0 || r.grund !== null),
  );
}

/**
 * Omgången efter att publiceringen har lämnats till sidan: raderna (och utfallen) för filerna i
 * `publiceras` tas bort, eftersom sidans jobbrad visar hur det gick för dem. Övriga står kvar.
 */
export function ejPublicerade(rader: Omgangsrad[], utfall: Utfall[], publiceras: ReadonlySet<string>): { rader: Omgangsrad[]; utfall: Utfall[] } {
  const kvar = (fil: string) => !publiceras.has(filnyckel(fil));
  return { rader: rader.filter((r) => kvar(r.fil)), utfall: utfall.filter((u) => kvar(u.fil)) };
}

/** Filernas värden (sorterade, utan dubbletter) för raderna som använder de gemensamma klasserna. */
export function gemensammaVarden(rader: { varden: number[] | null; egnaKlasser: boolean }[]): number[] {
  const ut = new Set<number>();
  for (const r of rader) if (!r.egnaKlasser) for (const v of r.varden ?? []) ut.add(v);
  return [...ut].sort((a, b) => a - b);
}

/** Värdena som saknar namn i klasserna (en rad utan namn, eller ingen rad alls). */
export function obenamnda(klasser: Klass[] | null, varden: number[]): number[] {
  if (!klasser) return [];
  return varden.filter((v) => !klasser.some((k) => k.varde === v && k.namn.trim()));
}

/** Namnen i tabellen: filens namn i NFC, eller hela sökvägen när två filer har samma namn. */
export function visningsnamn(filer: string[]): string[] {
  const namn = filer.map((f) => filnyckel(f).split('/').pop()!);
  return namn.map((n, i) => (namn.filter((m) => m === n).length > 1 ? filnyckel(filer[i]) : n));
}

/** "1 karta" / "3 kartor". */
export const kartor = (n: number) => (n === 1 ? '1 karta' : `${n} kartor`);

export type Utfall = {
  fil: string;
  /** Kartans titel (eller filens namn) när den sparades. */
  namn: string;
  typ: 'publicerad' | 'publiceras' | 'utkast' | 'sparad' | 'inte_publicerad' | 'inte_sparad';
  text: string;
};

const UTFALLSORD: [Utfall['typ'], string, string][] = [
  ['publicerad', 'är publicerad', 'är publicerade'],
  ['publiceras', 'publiceras', 'publiceras'],
  ['utkast', 'är sparad som utkast', 'är sparade som utkast'],
  ['sparad', 'är sparad', 'är sparade'],
  ['inte_publicerad', 'är sparad men inte publicerad', 'är sparade men inte publicerade'],
  ['inte_sparad', 'gick inte att spara', 'gick inte att spara'],
];

/** "2 kartor är publicerade. 1 karta är sparad som utkast." */
export function sammanfatta(u: Utfall[]): string {
  return UTFALLSORD.map(([typ, en, flera]) => {
    const n = u.filter((x) => x.typ === typ).length;
    return n ? `${kartor(n)} ${n === 1 ? en : flera}.` : '';
  })
    .filter(Boolean)
    .join(' ');
}

/**
 * En kö som kör högst `max` anrop samtidigt, i tur och ordning. Ett anrop med en nyckel som redan
 * väntar ersätter det väntande (det senaste gäller); forst() flyttar fram ett väntande anrop och tom()
 * tar bort alla som väntar. Ett fel i ett anrop stoppar inte kön.
 */
export class Ko {
  #max: number;
  #pagar = 0;
  #ko: { nyckel: string; gor: () => Promise<unknown> }[] = [];

  constructor(max: number) {
    this.#max = max;
  }

  /** Väntande och pågående anrop. */
  get antal(): number {
    return this.#ko.length + this.#pagar;
  }

  lagg(nyckel: string, gor: () => Promise<unknown>): void {
    const finns = this.#ko.find((j) => j.nyckel === nyckel);
    if (finns) finns.gor = gor;
    else this.#ko.push({ nyckel, gor });
    this.#kor();
  }

  forst(nyckel: string): void {
    const i = this.#ko.findIndex((j) => j.nyckel === nyckel);
    if (i > 0) this.#ko.unshift(...this.#ko.splice(i, 1));
  }

  tom(): void {
    this.#ko = [];
  }

  #kor(): void {
    while (this.#pagar < this.#max && this.#ko.length) {
      const j = this.#ko.shift()!;
      this.#pagar++;
      void Promise.resolve()
        .then(j.gor)
        .catch(() => undefined)
        .finally(() => {
          this.#pagar--;
          this.#kor();
        });
    }
  }
}
