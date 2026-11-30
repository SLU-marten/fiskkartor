// Låtsas-API:et självt: frågor med svenska tecken och blanksteg, och förhandsvisningsfiler med Range.
import { expect, test } from '@playwright/test';
import { mkdtempSync, mkdirSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { startaRedigering, type Redigering } from './hjalp';

let r: Redigering | undefined;
test.afterEach(async () => {
  await r?.stang();
  r = undefined;
});

const MAPP = 'Data not in app/data/rst/NMK Trål/Gädda uppväxt';

test('en nyckel med svenska tecken och blanksteg i frågan matchar, även med NFD och kodade tecken', async ({ page }) => {
  r = await startaRedigering(page, {
    [`GET /api/filer?mapp=${MAPP}`]: { mappar: [], filer: [{ namn: 'Gädda uppväxt.tif', bytes: 1 }] },
  });
  await page.goto(r.adress);
  for (const mapp of [MAPP, MAPP.normalize('NFD')]) {
    const svar = await page.evaluate(async (m) => (await fetch(`/api/filer?mapp=${encodeURIComponent(m)}`)).json(), mapp);
    expect(svar.filer[0].namn).toBe('Gädda uppväxt.tif');
  }
  expect(r.omatchade).toEqual([]);
  expect(r.fragor('GET', '/api/filer')[1].fraga.mapp.normalize('NFC')).toBe(MAPP);
});

test('förhandsvisningar serveras med Range ur en fixturmapp', async ({ page }) => {
  const mapp = mkdtempSync(join(tmpdir(), 'fk-fv-'));
  const bytes = Buffer.from(Array.from({ length: 300 }, (_, i) => i % 256));
  mkdirSync(join(mapp, '0123456789abcdef'));
  writeFileSync(join(mapp, '0123456789abcdef', 'visning_3006.tif'), bytes);
  try {
    r = await startaRedigering(page, {}, { forhandsvisning: mapp });
    await page.goto(r.adress);
    const svar = await page.evaluate(async () => {
      const s = await fetch('/forhandsvisning/0123456789abcdef/visning_3006.tif', { headers: { Range: 'bytes=10-19' } });
      return { status: s.status, range: s.headers.get('content-range'), kropp: Array.from(new Uint8Array(await s.arrayBuffer())) };
    });
    expect(svar.status).toBe(206);
    expect(svar.range).toBe('bytes 10-19/300');
    expect(svar.kropp).toEqual(Array.from(bytes.subarray(10, 20)));
    const saknas = await page.evaluate(async () => (await fetch('/forhandsvisning/0123456789abcdef/radata.tif')).status);
    expect(saknas).toBe(404);
  } finally {
    rmSync(mapp, { recursive: true, force: true });
  }
});
