import { expect, it } from 'vitest';
import { TEXT, sidtitel, t } from '../src/lib/text';

it('varje text finns på svenska och engelska', () => {
  for (const [nyckel, varde] of Object.entries(TEXT)) {
    expect(varde.sv.trim(), `${nyckel} (sv)`).not.toBe('');
    expect(varde.en.trim(), `${nyckel} (en)`).not.toBe('');
  }
});

it('t ger texten på valt språk', () => {
  expect(t('portalnamn', 'sv')).toBe('Fiskkartor');
  expect(t('portalnamn', 'en')).toBe('Fish maps');
});

it('sidtitel: vyn först, sedan portalens namn', () => {
  expect(sidtitel('Om portalen', 'sv')).toBe('Om portalen – Fiskkartor');
  expect(sidtitel(null, 'en')).toBe('Fish maps');
});

it('skaltal: högst tre värdesiffror, hela heltalsdelen och sidans decimaltecken', async () => {
  const { skaltal } = await import('../src/lib/text');
  expect(skaltal(0, 'sv')).toBe('0');
  expect(skaltal(0.5, 'sv')).toBe('0,5');
  expect(skaltal(0.5, 'en')).toBe('0.5');
  expect(skaltal(0.012345, 'sv')).toBe('0,0123');
  expect(skaltal(2500, 'en')).toBe('2,500');
  expect(skaltal(-5, 'sv')).toBe('−5');
  expect(skaltal(Number.NaN, 'sv')).toBe('—');
});

it('lagerEnhet: sannolikhet på sidans språk, annars lagrets egen enhet med stor bokstav', async () => {
  const { lagerEnhet } = await import('../src/lib/text');
  const bas = { fil: '', sha256: '', kallaSha256: '', bytes: 0, epsg: 3006 as const, upplosning: 25, id: 'a', namn: 'A', namn_en: 'A' };
  const kont = { ...bas, typ: 'kontinuerlig' as const, skala: 1 as const, min: 0, max: 1, p2: 0, p98: 1 };
  expect(lagerEnhet({ ...kont, enhet: 'sannolikhet' }, 'en')).toBe('Probability');
  expect(lagerEnhet({ ...kont, enhet: 'standardavvikelse' }, 'sv')).toBe('Standardavvikelse');
  expect(lagerEnhet({ ...bas, typ: 'klassad', klasser: [] }, 'sv')).toBe('Sannolikhet');
});
