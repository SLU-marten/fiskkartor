// Kartans metadata som läsbar textfil för nedladdning.
import { lagerNamn, versionensLager, type Fil, type Karta, type Lager, type Version } from './katalog';
import type { Sprak } from './rutt';

const ETIKETTER = {
  sv: {
    projekt: 'Projekt', kalla: 'Källa', citering: 'Citering', ar: 'År', kvalitet: 'Kvalitet', licens: 'Licens',
    kontakt: 'Kontakt', doi: 'DOI', art: 'Art', vetenskapligt_namn: 'Vetenskapligt namn', livsstadium: 'Livsstadium',
    havsomrade: 'Havsområde', omrade: 'Område', rodlista: 'Rödlistan', fiskbarometern: 'Fiskbarometern',
    simblasa: 'Simblåsa', livsmiljo: 'Livsmiljö', version: 'Version', publicerad: 'publicerad',
    klassad: 'Klassad fil', kontinuerlig: 'Kontinuerlig fil (sannolikhet × 1000)', klasser: 'Klasser',
    ofargad: 'ofärgad', identitet: 'Kart-id', lager: 'Lager', klassad_typ: 'klassad', varden: 'värden',
    sannolikhet: 'sannolikhet × 1000',
  },
  en: {
    projekt: 'Project', kalla: 'Source', citering: 'Citation', ar: 'Year', kvalitet: 'Quality', licens: 'Licence',
    kontakt: 'Contact', doi: 'DOI', art: 'Species', vetenskapligt_namn: 'Scientific name', livsstadium: 'Life stage',
    havsomrade: 'Sea area', omrade: 'Area', rodlista: 'Red List', fiskbarometern: 'Fiskbarometern',
    simblasa: 'Swim bladder', livsmiljo: 'Habitat', version: 'Version', publicerad: 'published',
    klassad: 'Classified file', kontinuerlig: 'Continuous file (probability × 1000)', klasser: 'Classes',
    ofargad: 'not coloured', identitet: 'Map id', lager: 'Layer', klassad_typ: 'classified', varden: 'values',
    sannolikhet: 'probability × 1000',
  },
} as const;

/** Etikett för ett fält i `falt`, eller undefined för fält portalen inte känner till. */
export function faltetikett(nyckel: string, lang: Sprak): string | undefined {
  return (ETIKETTER[lang] as Record<string, string>)[nyckel];
}

function filrader(rubrik: string, f: Fil): string[] {
  const namn = f.fil.split('/').pop();
  return [`${rubrik}: ${namn}`, `  EPSG:${f.epsg}, ${f.upplosning} m`, `  ${f.bytes} bytes`, `  SHA-256: ${f.sha256}`];
}

export function metadataSomText(k: Karta, v: Version, lang: Sprak): string {
  const e = ETIKETTER[lang];
  const rad = (etikett: string, varde: string | number | null | undefined) =>
    varde === null || varde === undefined || varde === '' ? [] : [`${etikett}: ${varde}`];
  const ut: string[] = [k.titel, '='.repeat(Math.min(k.titel.length, 80)), ''];
  ut.push(...rad(e.identitet, k.id), ...rad(e.projekt, k.projekt), ...rad(e.kalla, k.kalla), ...rad(e.ar, k.ar));
  ut.push(...rad(e.citering, k.citering), ...rad(e.kvalitet, k.kvalitet), ...rad(e.doi, k.doi));
  ut.push(...rad(e.licens, k.licens), ...rad(e.kontakt, k.kontakt));
  for (const [nyckel, varde] of Object.entries(k.falt)) {
    ut.push(...rad(faltetikett(nyckel, lang) ?? nyckel, varde));
  }
  ut.push('', `${e.version} ${v.version}, ${e.publicerad} ${v.publicerad}`);
  for (const l of versionensLager(v)) {
    ut.push(...filrader(rubrik(l, v, lang), l));
    if (l.typ === 'klassad') {
      ut.push(`  ${e.klasser}:`);
      for (const kl of l.klasser) ut.push(`    ${kl.varde} = ${kl.namn}${kl.farg ? '' : ` (${e.ofargad})`}`);
    }
  }
  return `${ut.join('\n')}\n`;
}

/**
 * Rubriken för ett lagers fil. En version i den äldre formen har "Klassad fil" och "Kontinuerlig fil";
 * ett lager har sitt namn och vad filen innehåller: "Lager Osäkerhet (värden: standardavvikelse)".
 */
function rubrik(l: Lager, v: Version, lang: Sprak): string {
  const e = ETIKETTER[lang];
  if (!v.lager?.length) return l.typ === 'klassad' ? e.klassad : e.kontinuerlig;
  const vad = l.typ === 'klassad' ? e.klassad_typ : l.skala === 1 ? `${e.varden}: ${l.enhet}` : e.sannolikhet;
  return `${e.lager} ${lagerNamn(l, lang)} (${vad})`;
}
