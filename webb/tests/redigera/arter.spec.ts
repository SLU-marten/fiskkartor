// Arter och nya silhuetter (Red-NyArt): arterna med silhuett eller "Saknar silhuett", uppladdning av bilden från
// Artfakta, kontrollen, ikonerna och artkortet, och att silhuetten sparas under katalogens namn.
// Låtsas-API:et följer servern (publicering/R/api.R: .api_arter, .api_silhuetter, .api_granska_silhuett,
// .api_spara_silhuett): bilden kommer som råa byte med bildens Content-Type (PNG eller JPEG efter första byte, högst
// 20 MB), PUT kräver ?art=, ett fel är { fel } med status 400 (ingen bild) eller 409 (ett jobb pågår).
// Testbilderna görs här; ingen bild från Artfakta ligger i repot.
import { expect, test, type Page } from '@playwright/test';
import { deflateSync } from 'node:zlib';
import { granska, lage, startaRedigering, svar, type Fraga, type Redigering } from './hjalp';

let r: Redigering | undefined;
test.afterEach(async () => {
  await r?.stang();
  r = undefined;
});

// En grå PNG (w × h) med en mörk ellips på vit bakgrund.
function crc32(b: Buffer): number {
  let c = ~0;
  for (const x of b) {
    c ^= x;
    for (let k = 0; k < 8; k++) c = (c >>> 1) ^ (0xedb88320 & -(c & 1));
  }
  return ~c >>> 0;
}
function chunk(typ: string, data: Buffer): Buffer {
  const t = Buffer.concat([Buffer.from(typ, 'latin1'), data]);
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(t));
  return Buffer.concat([len, t, crc]);
}
function png(w = 60, h = 26): Buffer {
  const rader: Buffer[] = [];
  for (let y = 0; y < h; y++) {
    const rad = Buffer.alloc(w + 1);
    for (let x = 0; x < w; x++) {
      const dx = (x - w / 2) / (w / 2.6);
      const dy = (y - h / 2) / (h / 2.6);
      rad[x + 1] = dx * dx + dy * dy < 1 ? 60 : 255;
    }
    rader.push(rad);
  }
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(w, 0);
  ihdr.writeUInt32BE(h, 4);
  ihdr[8] = 8; // bitdjup
  ihdr[9] = 0; // gråskala
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk('IHDR', ihdr),
    chunk('IDAT', deflateSync(Buffer.concat(rader))),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}
const BILD = png();

const D = 'M0 0 L80 20 L60 40 L0 30Z';
const NY = { w: 80, h: 40, d: D };
const ABBORRE = { w: 100, h: 40, d: 'M0 0 L100 10 L90 40 L0 30Z' };

type Art = { namn: string; latin: string | null; antal: number; silhuett: boolean };
const ARTER: Art[] = [
  { namn: 'Abborre', latin: 'Perca fluviatilis', antal: 3, silhuett: true },
  { namn: 'Blåvitling', latin: null, antal: 1, silhuett: false },
  { namn: 'Hälleflundra', latin: 'Hippoglossus hippoglossus', antal: 1, silhuett: false },
];

const bildFel = (f: Fraga) => {
  const b = f.kropp;
  if (!b || b.length === 0) return svar(400, { fel: 'Filen är tom.' });
  const typ = (f.huvuden['content-type'] ?? '').split(';')[0];
  const magi = b[0] === 0x89 || (b[0] === 0xff && b[1] === 0xd8);
  if (!magi && !['image/png', 'image/jpeg'].includes(typ)) return svar(400, { fel: 'Filen är inte en bild (PNG eller JPEG).' });
  if (!magi) return svar(400, { fel: 'Bilden gick inte att läsa' });
  return null;
};

/** POST /api/silhuett: { w, h, d, kontroll } (granska_silhuett). */
const granskaOk = (f: Fraga) =>
  bildFel(f) ?? { ...NY, kontroll: [{ typ: 'ok', text: 'Bakgrunden är vit och skildes från fisken' }, { typ: 'ok', text: 'En sammanhängande form' }] };

type Tillstand = { arter: Art[]; silhuetter: Record<string, typeof NY> };
function tillstand(): Tillstand {
  return { arter: ARTER.map((a) => ({ ...a })), silhuetter: { Abborre: ABBORRE } };
}

/** PUT /api/silhuett?art=…: { w, h, d } (spara_silhuett), och arterna och silhuetterna uppdateras som på servern. */
const spara = (t: Tillstand, ok: (f: Fraga) => unknown = granskaOk) => (f: Fraga) => {
  const art = f.fraga.art;
  if (!art) return svar(400, { fel: 'Ange arten (?art=...).' });
  const g = ok(f) as { w?: number; kontroll?: { typ: string; text: string }[] } | ReturnType<typeof svar>;
  if ('status' in (g as object)) return g;
  const fel = (g as { kontroll: { typ: string; text: string }[] }).kontroll.find((k) => k.typ === 'fel');
  if (fel) return svar(400, { fel: fel.text });
  t.silhuetter[art] = NY;
  const a = t.arter.find((x) => x.namn === art);
  if (a) a.silhuett = true;
  return { ...NY };
};

async function oppna(page: Page, extra: Parameters<typeof startaRedigering>[1] = {}, t = tillstand()) {
  r = await startaRedigering(page, {
    'GET /api/arter': () => ({ arter: t.arter }),
    'GET /api/silhuetter': () => t.silhuetter,
    'POST /api/silhuett': granskaOk,
    'PUT /api/silhuett': spara(t),
    ...extra,
  });
  await page.goto(`${r.adress}#/arter`);
  await expect(page.getByRole('heading', { level: 1, name: 'Arter' })).toBeVisible();
  return t;
}

const lista = (page: Page) => page.getByRole('list', { name: 'Arter i katalogen' });
const ladda = (page: Page, buffer = BILD, namn = 'Hälleflundra.png', mimeType = 'image/png') =>
  page.getByLabel('Välj bilden från Artfakta').setInputFiles({ name: namn, mimeType, buffer });

test('arterna visas med silhuett eller Saknar silhuett', async ({ page }) => {
  await oppna(page);
  await expect(page.getByText('3 arter i katalogen. 2 saknar silhuett.')).toBeVisible();
  const rader = lista(page).getByRole('listitem');
  await expect(rader).toHaveCount(3);
  await expect(rader.nth(0)).toContainText('Abborre');
  await expect(rader.nth(0)).toContainText('3 kartor');
  await expect(rader.nth(0).getByRole('img', { name: 'Silhuett av Abborre' })).toBeVisible();
  await expect(rader.nth(0)).not.toContainText('Saknar silhuett');
  await expect(rader.nth(1)).toContainText('Blåvitling');
  await expect(rader.nth(1)).toContainText('Saknar silhuett');
  await expect(rader.nth(2)).toContainText('Saknar silhuett');
  // Den första arten som saknar silhuett är vald, och uppladdningen gäller den.
  await expect(page.getByRole('heading', { level: 2, name: 'Blåvitling' })).toBeVisible();
  await expect(page.getByLabel('Välj bilden från Artfakta')).toBeVisible();
  expect(r!.fragor('GET', '/api/arter')).toHaveLength(1);
  expect(r!.omatchade).toEqual([]);
});

test('en uppladdad bild visar silhuetten, kontrollen och ikonerna', async ({ page }) => {
  await oppna(page);
  await lista(page).getByRole('button', { name: /Hälleflundra/ }).click();
  await expect(page.getByRole('heading', { level: 2, name: 'Hälleflundra' })).toBeVisible();
  await expect(page.getByText('Ny art i 1 karta.')).toBeVisible();

  await ladda(page);
  // Bilden skickas som råa byte med bildens Content-Type, och ändrar inget (POST).
  await expect(page.getByRole('group', { name: 'Kontroll av bilden' })).toBeFocused();
  const post = r!.fragor('POST', '/api/silhuett');
  expect(post).toHaveLength(1);
  expect(post[0].huvuden['content-type']).toBe('image/png');
  expect(post[0].kropp!.equals(BILD)).toBe(true);
  expect(r!.fragor('PUT', '/api/silhuett')).toHaveLength(0);

  // Bilden och silhuetten bredvid varandra, kontrollen som text.
  await expect(page.getByRole('img', { name: 'Bilden från Artfakta: Hälleflundra.png' })).toBeVisible();
  await expect(page.getByRole('img', { name: 'Silhuetten som gjordes av bilden' })).toBeVisible();
  const kontroll = page.getByRole('group', { name: 'Kontroll av bilden' });
  await expect(kontroll.getByRole('listitem')).toHaveText([/Ok:\sBakgrunden är vit och skildes från fisken/, /Ok:\sEn sammanhängande form/]);

  // Liten och stor ikon, och artkortet, med den nya silhuetten (inte den inbyggda).
  const app = page.getByRole('region', { name: 'Så här ser den ut i appen' });
  await expect(app.getByText('Lek och uppväxt')).toBeVisible();
  await expect(app.getByText('Vuxen')).toBeVisible();
  await expect(app.locator('.artikon svg')).toHaveCount(2);
  const stor = app.locator('.artikon svg').nth(1);
  expect(await app.locator('.artikon svg path').evaluateAll((s) => s.map((p) => p.getAttribute('d')))).toEqual([D, D]);
  expect(Number(await stor.getAttribute('width'))).toBeGreaterThan(Number(await app.locator('.artikon svg').nth(0).getAttribute('width')));
  const kort = app.locator('article.artkort');
  await expect(kort.getByRole('heading', { level: 3, name: 'Hälleflundra' })).toBeVisible();
  await expect(kort.getByText('Hippoglossus hippoglossus')).toBeVisible();
  await expect(kort.locator('svg path')).toHaveAttribute('d', D);
  await expect(page.getByRole('button', { name: 'Spara silhuetten' })).toBeEnabled();
  // Inget av arterna har ändrats förrän man sparar.
  await expect(lista(page).getByRole('listitem').nth(2)).toContainText('Saknar silhuett');
});

test('en varning visas som text och hindrar inte Spara', async ({ page }) => {
  await oppna(page, { 'POST /api/silhuett': { ...NY, kontroll: [{ typ: 'ok', text: 'Bakgrunden är vit och skildes från fisken' }, { typ: 'varning', text: '2 delar' }] } });
  await ladda(page);
  const kontroll = page.getByRole('group', { name: 'Kontroll av bilden' });
  await expect(kontroll.getByRole('listitem').nth(1)).toHaveText(/Varning:\s2 delar/);
  await expect(page.getByRole('button', { name: 'Spara silhuetten' })).toBeEnabled();
});

test('Spara silhuetten sparar under katalogens namn', async ({ page }) => {
  await oppna(page, { 'GET /api/lage': lage({ ejSkickade: 0 }) });
  await lista(page).getByRole('button', { name: /Hälleflundra/ }).click();
  await ladda(page);
  await expect(page.getByRole('button', { name: 'Spara silhuetten' })).toBeEnabled();
  r!.satt('GET /api/lage', lage({ ejSkickade: 1 }));
  const laget = r!.fragor('GET', '/api/lage').length;
  await page.getByRole('button', { name: 'Spara silhuetten' }).click();

  const put = r!.fragor('PUT', '/api/silhuett');
  expect(put).toHaveLength(1);
  expect(put[0].fraga).toEqual({ art: 'Hälleflundra' });
  expect(put[0].huvuden['content-type']).toBe('image/png');
  expect(put[0].kropp!.equals(BILD)).toBe(true);

  // Bekräftelsen får fokus, listan visar silhuetten utan omladdning, och sidhuvudets antal läses om.
  const klart = page.getByRole('status').filter({ hasText: 'Silhuetten för Hälleflundra är sparad.' });
  await expect(klart).toBeVisible();
  await expect(klart).toBeFocused();
  const rad = lista(page).getByRole('listitem').nth(2);
  await expect(rad).not.toContainText('Saknar silhuett');
  await expect(rad.getByRole('img', { name: 'Silhuett av Hälleflundra' })).toBeVisible();
  await expect(page.getByText('3 arter i katalogen. 1 saknar silhuett.')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Spara silhuetten' })).toHaveCount(0);
  await expect(page.getByLabel('Välj bilden från Artfakta')).toHaveCount(0);
  await expect.poll(() => r!.fragor('GET', '/api/lage').length).toBeGreaterThan(laget);
  await expect(page.getByRole('status').filter({ hasText: '1 ändring är inte skickad' })).toBeVisible();
  // Arten har nu en silhuett i artkortet.
  await expect(page.locator('article.artkort svg path')).toHaveAttribute('d', D);
  expect(r!.omatchade).toEqual([]);
  expect(r!.utanHuvud).toEqual([]);
});

test('en bild där bakgrunden inte går att skilja visar felet och inaktiverar Spara', async ({ page }) => {
  await oppna(page, {
    'POST /api/silhuett': { w: null, h: null, d: null, kontroll: [{ typ: 'fel', text: 'Bakgrunden gick inte att skilja från fisken' }] },
  });
  await ladda(page);
  const kontroll = page.getByRole('group', { name: 'Kontroll av bilden' });
  await expect(kontroll).toBeFocused();
  await expect(kontroll.getByRole('listitem')).toHaveText(/Fel:\sBakgrunden gick inte att skilja från fisken/);
  await expect(page.getByRole('button', { name: 'Spara silhuetten' })).toBeDisabled();
  await expect(page.getByText('Ingen silhuett kunde göras av bilden.')).toBeVisible();
  await expect(page.getByRole('region', { name: 'Så här ser den ut i appen' })).toHaveCount(0);
  expect(r!.fragor('PUT', '/api/silhuett')).toHaveLength(0);
});

test('en fil som inte är en bild (400) och ett jobb som pågår (409) visas som fel', async ({ page }) => {
  await oppna(page);
  await ladda(page, Buffer.from('det här är text'), 'anteckning.txt', 'text/plain');
  const fel = page.getByRole('alert').filter({ hasText: 'Filen är inte en bild (PNG eller JPEG).' });
  await expect(fel).toBeVisible();
  await expect(page.getByRole('button', { name: 'Spara silhuetten' })).toHaveCount(0);
  await expect(page.getByRole('img', { name: /Bilden från Artfakta/ })).toHaveCount(0);

  // En giltig bild ersätter felet, och ett 409 vid sparandet lämnar bilden kvar så att man kan försöka igen.
  r!.satt('PUT /api/silhuett', svar(409, { fel: 'Ett jobb pågår redan. Vänta tills det är klart.' }));
  await ladda(page);
  await expect(page.getByRole('group', { name: 'Kontroll av bilden' })).toBeFocused();
  await expect(fel).toHaveCount(0);
  await page.getByRole('button', { name: 'Spara silhuetten' }).click();
  await expect(page.getByRole('alert').filter({ hasText: 'Ett jobb pågår redan. Vänta tills det är klart.' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Spara silhuetten' })).toBeEnabled();
  await expect(lista(page).getByRole('listitem').nth(1)).toContainText('Saknar silhuett');
});

test('när verktyget inte nås visas felet', async ({ page }) => {
  await oppna(page);
  await page.route((u) => u.pathname === '/api/silhuett', (route) => route.abort('failed'));
  await ladda(page);
  await expect(page.getByRole('alert')).toContainText('Det går inte att nå verktyget');
});

test('arterna som inte går att hämta ger ett fel med Försök igen', async ({ page }) => {
  let nr = 0;
  const t = tillstand();
  r = await startaRedigering(page, {
    'GET /api/arter': () => (nr++ === 0 ? svar(500, { fel: 'Katalogen gick inte att läsa.' }) : { arter: t.arter }),
    'GET /api/silhuetter': () => t.silhuetter,
  });
  await page.goto(`${r.adress}#/arter`);
  await expect(page.getByRole('alert')).toContainText('Katalogen gick inte att läsa.');
  await page.getByRole('button', { name: 'Försök igen' }).click();
  await expect(lista(page).getByRole('listitem')).toHaveCount(3);
});

test('axe utan anmärkningar', async ({ page }) => {
  await oppna(page);
  expect(await granska(page)).toEqual([]);
  await ladda(page);
  await expect(page.getByRole('group', { name: 'Kontroll av bilden' })).toBeFocused();
  expect(await granska(page)).toEqual([]);
  await page.getByRole('button', { name: 'Spara silhuetten' }).click();
  await expect(page.getByRole('status').filter({ hasText: 'är sparad' })).toBeFocused();
  expect(await granska(page)).toEqual([]);
});
