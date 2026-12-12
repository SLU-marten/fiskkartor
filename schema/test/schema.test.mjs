import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import Ajv2020 from 'ajv/dist/2020.js';
import addFormats from 'ajv-formats';

const las = (p) => JSON.parse(readFileSync(new URL(p, import.meta.url), 'utf8'));
const schema = las('../katalog.schema.json');
const exempel = las('../exempel/katalog.json');
const ajv = new Ajv2020({ allErrors: true });
addFormats(ajv);
const validera = ajv.compile(schema);
const kopia = () => structuredClone(exempel);

test('exempel validerar', () => {
  assert.equal(validera(exempel), true, JSON.stringify(validera.errors));
});

test('id måste vara slug', () => {
  const k = kopia(); k.kartor[0].id = 'Torsk Större';
  assert.equal(validera(k), false);
});

test('klassad krävs', () => {
  const k = kopia(); delete k.kartor[0].versioner[0].klassad;
  assert.equal(validera(k), false);
});

test('klassad får vara null när kontinuerlig finns', () => {
  const k = kopia(); k.kartor[0].versioner[0].klassad = null;
  assert.equal(validera(k), true, JSON.stringify(validera.errors));
});

test('klassad och kontinuerlig får inte båda vara null', () => {
  const k = kopia(); k.kartor[0].versioner[0].klassad = null; k.kartor[0].versioner[0].kontinuerlig = null;
  assert.equal(validera(k), false);
});

test('en version med lager validerar, och lager kan inte blandas med klassad', () => {
  const k = kopia();
  const v = k.kartor[0].versioner[0];
  const lager = [
    { id: 'binar', namn: 'Binär', namn_en: 'Binary', typ: 'klassad', ...v.klassad },
    { id: 'sannolikhet', namn: 'Sannolikhet', namn_en: 'Probability', typ: 'kontinuerlig', palett: 'hav', ...v.kontinuerlig },
  ];
  delete v.klassad; delete v.kontinuerlig; v.lager = lager;
  assert.equal(validera(k), true, JSON.stringify(validera.errors));
  v.klassad = null;
  assert.equal(validera(k), false);
  delete v.klassad; v.lager[1].palett = 'regnbåge';
  assert.equal(validera(k), false);
  // En egen färgskala: färger som #rrggbb (gemener) med komma emellan.
  v.lager[1].palett = '#fde725,#21918c,#440154'; v.lager[0].palett = '#ff0000';
  assert.equal(validera(k), true, JSON.stringify(validera.errors));
  for (const fel of ['#FDE725,#21918c', '#fde725, #21918c', '#12345', '#fde725,']) {
    v.lager[1].palett = fel;
    assert.equal(validera(k), false, fel);
  }
  v.lager[1].palett = 'lila'; v.lager[0].palett = 'skog';
  // Ett lager med andra värden än sannolikheter lagras med skala 1 (float32).
  v.lager[1].skala = 1; v.lager[1].enhet = 'standardavvikelse'; v.lager[1].max = 2500;
  assert.equal(validera(k), true, JSON.stringify(validera.errors));
  v.lager[1].skala = 10;
  assert.equal(validera(k), false);
  v.lager[1].skala = 1; v.lager[0].id = 'Binär';
  assert.equal(validera(k), false);
});

test('en version i den äldre formen har alltid skala 1000', () => {
  const k = kopia(); k.kartor[0].versioner[0].kontinuerlig.skala = 1;
  assert.equal(validera(k), false);
});

test('kontinuerlig får vara null', () => {
  const k = kopia(); k.kartor[0].versioner[0].kontinuerlig = null;
  assert.equal(validera(k), true, JSON.stringify(validera.errors));
});

test('skala måste vara 1000', () => {
  const k = kopia(); k.kartor[0].versioner[0].kontinuerlig.skala = 1;
  assert.equal(validera(k), false);
});

test('båda hasharna krävs', () => {
  const k = kopia(); delete k.kartor[0].versioner[0].klassad.kallaSha256;
  assert.equal(validera(k), false);
});

test('farg krävs', () => {
  const k = kopia(); delete k.kartor[0].farg;
  assert.equal(validera(k), false);
});

test('format på en version är ett heltal från 1', () => {
  const k = kopia(); k.kartor[0].versioner[0].format = 2;
  assert.equal(validera(k), true, JSON.stringify(validera.errors));
  k.kartor[0].versioner[0].format = 0;
  assert.equal(validera(k), false);
  k.kartor[0].versioner[0].format = 1.5;
  assert.equal(validera(k), false);
});

test('vy3006 kräver fil, sha256 och bytes', () => {
  const k = kopia();
  const f = k.kartor[0].versioner[0].klassad;
  f.vy3006 = { fil: 'kartor/x/v1/visning_3006.tif', sha256: 'c'.repeat(64), bytes: 10 };
  assert.equal(validera(k), true, JSON.stringify(validera.errors));
  delete f.vy3006.sha256;
  assert.equal(validera(k), false);
});
