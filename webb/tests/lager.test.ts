import { expect, it } from 'vitest';
import { lagerNamn, lagretsNodata, skalgranser, valtLager, versionensLager, type Lager, type Version } from '../src/lib/katalog';

const FIL = { fil: 'a.tif', sha256: 'x', kallaSha256: 'y', bytes: 1, epsg: 3006 as const, upplosning: 25 };
const KLASSAD = { ...FIL, klasser: [{ varde: 1, namn: 'Viktigt', farg: true }] };
const KONT = { ...FIL, skala: 1000 as const, enhet: 'sannolikhet', min: 0.01, max: 0.4, p2: 0.02, p98: 0.3 };

const LAGER: Lager[] = [
  { ...KLASSAD, id: 'binar', namn: 'Binär', namn_en: 'Binary', typ: 'klassad' },
  { ...KLASSAD, id: 'tre-klasser', namn: 'Tre klasser', namn_en: 'Three classes', typ: 'klassad', palett: 'skog' },
  { ...KONT, id: 'sannolikhet', namn: 'Sannolikhet', namn_en: 'Probability', typ: 'kontinuerlig', palett: 'hav' },
  { ...KONT, skala: 1, enhet: 'sd', min: -5, max: 2500, id: 'osakerhet', namn: 'Osäkerhet', namn_en: 'Uncertainty', typ: 'kontinuerlig', palett: 'lila' },
];

it('versionensLager: en version med lager ger dem i ordning, den äldre formen ger klassad och kontinuerlig', () => {
  expect(versionensLager({ version: 1, publicerad: '', lager: LAGER }).map((l) => l.id)).toEqual(['binar', 'tre-klasser', 'sannolikhet', 'osakerhet']);
  const gammal: Version = { version: 1, publicerad: '', klassad: KLASSAD, kontinuerlig: KONT };
  const l = versionensLager(gammal, 'skog');
  expect(l.map((x) => [x.id, x.typ, x.palett])).toEqual([
    ['klassad', 'klassad', 'skog'],
    ['kontinuerlig', 'kontinuerlig', 'skog'],
  ]);
  expect(versionensLager({ version: 1, publicerad: '', klassad: null, kontinuerlig: KONT }).map((x) => x.id)).toEqual(['kontinuerlig']);
});

it('valtLager: id:t, gamla länkar med klassad/kontinuerlig ger första lagret av den typen, annars det första', () => {
  expect(valtLager(LAGER, 'osakerhet').id).toBe('osakerhet');
  expect(valtLager(LAGER, 'kontinuerlig').id).toBe('sannolikhet');
  expect(valtLager(LAGER, 'klassad').id).toBe('binar');
  expect(valtLager(LAGER, 'finns-inte').id).toBe('binar');
  expect(valtLager(LAGER, null).id).toBe('binar');
});

it('skalgranser: sannolikhet från 2:a till 98:e percentilen, andra värden lagrets min och max', () => {
  expect(skalgranser(LAGER[2])).toEqual({ min: 0.02, max: 0.3 });
  expect(skalgranser(LAGER[3])).toEqual({ min: -5, max: 2500 });
  expect(skalgranser(LAGER[0])).toEqual({ min: 0, max: 1 });
});

it('skalgranser: en sannolikhet stannar inom 0–1, och lika eller saknade percentiler ger 0–1', () => {
  const s = LAGER[2] as Extract<Lager, { typ: 'kontinuerlig' }>;
  // Nodata räknat som värde (65535 / 1000) ska inte sträcka skalan till 65.
  expect(skalgranser({ ...s, p2: 0, p98: 65.53, max: 65.53 })).toEqual({ min: 0, max: 1 });
  expect(skalgranser({ ...s, p2: 0.2, p98: 0.2 })).toEqual({ min: 0, max: 1 });
  expect(skalgranser({ ...s, p2: undefined as unknown as number, p98: undefined as unknown as number })).toEqual({ min: 0, max: 1 });
});

it('lagretsNodata och lagerNamn', () => {
  expect(lagretsNodata(LAGER[0])).toBe(255);
  expect(lagretsNodata(LAGER[2])).toBe(65535);
  expect(lagretsNodata(LAGER[3])).toBeNaN();
  expect(lagerNamn(LAGER[3], 'en')).toBe('Uncertainty');
  expect(lagerNamn(LAGER[3], 'sv')).toBe('Osäkerhet');
});
