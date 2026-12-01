import { expect, it } from 'vitest';
import { anvandSilhuetter, artnyckel, arVuxen, liknandeArt, silhuettFor, type Silhuett } from '../src/lib/arter';
import silhuetter from '../src/assets/arter/silhuetter.json';

it('artnyckel hittar arten trots skiftläge, blanksteg och snedstreck', () => {
  expect(artnyckel('Torsk')).toBe('Torsk');
  expect(artnyckel(' torsk ')).toBe('Torsk');
  expect(artnyckel('Braxen/björkna')).toBe('Braxen');
  expect(artnyckel('Hummer')).toBe('Europeisk hummer');
  expect(artnyckel('Östersjöflundra')).toBe('Skrubbskädda');
});

it('artnyckel ger null för okänd eller tom art, aldrig en annan art', () => {
  expect(artnyckel('Fisk som inte finns')).toBeNull();
  expect(artnyckel('')).toBeNull();
  expect(artnyckel('  ')).toBeNull();
  expect(artnyckel(null)).toBeNull();
  expect(artnyckel(undefined)).toBeNull();
});

it('liknandeArt föreslår arten med silhuett när namnet är skrivet utan å, ä, ö', () => {
  const s: Silhuett = { w: 2, h: 1, d: 'M0 0' };
  try {
    anvandSilhuetter({ Siklöja: s, Gädda: s, Torsk: s });
    expect(liknandeArt('Sikloja')).toBe('Siklöja');
    expect(liknandeArt(' sikloja / vendace')).toBe('Siklöja');
    expect(liknandeArt('Gadda')).toBe('Gädda');
    // Ett namn med å, ä eller ö, en art utan liknande namn och en tom art ger inget förslag.
    expect(liknandeArt('Siklöja')).toBeNull();
    expect(liknandeArt('Torsk')).toBeNull();
    expect(liknandeArt('Sikl')).toBeNull();
    expect(liknandeArt('')).toBeNull();
    expect(liknandeArt(null)).toBeNull();
    // artnyckel gissar aldrig.
    expect(artnyckel('Sikloja')).toBeNull();
    // Har den felstavade arten fått en egen silhuett föreslås ändå stavningen med ö, men inte tvärtom.
    anvandSilhuetter({ Siklöja: s, Sikloja: s });
    expect(liknandeArt('Sikloja')).toBe('Siklöja');
    expect(liknandeArt('Siklöja')).toBeNull();
  } finally {
    anvandSilhuetter(silhuetter as Record<string, Silhuett>);
  }
});

it('silhuettFor ger artens mått och sökväg', () => {
  const s = silhuettFor('Torsk')!;
  expect(s.w).toBeGreaterThan(s.h);
  expect(s.d).toMatch(/^M\d/);
  expect(silhuettFor('Fisk som inte finns')).toBeNull();
});

it('arVuxen gäller bara vuxen', () => {
  expect(arVuxen('Vuxen')).toBe(true);
  expect(arVuxen(' vuxen')).toBe(true);
  for (const s of ['Uppväxt', 'uppväxt', 'Lek', '', null, undefined]) expect(arVuxen(s)).toBe(false);
});

it('anvandSilhuetter byter de inbyggda silhuetterna', () => {
  const inbyggd = silhuettFor('Torsk');
  expect(inbyggd).not.toBeNull();
  try {
    anvandSilhuetter({ Nyfisk: { w: 1, h: 2, d: 'M0 0' } });
    expect(silhuettFor('nyfisk')).toEqual({ w: 1, h: 2, d: 'M0 0' });
    expect(silhuettFor('Torsk')).toBeNull();
  } finally {
    anvandSilhuetter(silhuetter as Record<string, Silhuett>);
  }
});
