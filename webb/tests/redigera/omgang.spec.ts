// Ny omgång: välj många klassade filer, fyll i de gemensamma uppgifterna en gång, en rad per karta med
// miniatyr, förslag ur filnamnet, kontinuerlig fil och kontroll, Fyll i från Excel, en vald karta större
// (förhandsvisningen läser en riktig COG-fil med Range ur en fixturmapp) och Publicera N kartor.
import { expect, test, type Page } from '@playwright/test';
import { copyFile, mkdir, mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { KATALOG_KOLUMNER, type Filfakta, type Forslag, type Jobb, type KartRad, type Rad, type Status } from '../../src/redigera/api';
import { cartoTom, TOM_PNG, vantaKarta } from '../hjalp';
import { fil, foljd, granska, jobbForlopp, lage, startaRedigering, svar, type Fraga, type Redigering, type Svar } from './hjalp';

const FIXTURER = resolve(dirname(fileURLToPath(import.meta.url)), '../fixtures');
const KLASSAD = 'aaaaaaaaaaaaaaaa';
let mapp = '';
test.beforeAll(async () => {
  mapp = await mkdtemp(join(tmpdir(), 'omgang-'));
  await mkdir(join(mapp, KLASSAD), { recursive: true });
  await copyFile(join(FIXTURER, 'test_klassad.tif'), join(mapp, KLASSAD, 'visning.tif'));
});
test.afterAll(async () => {
  await rm(mapp, { recursive: true, force: true });
});

let r: Redigering | undefined;
test.afterEach(async () => {
  await r?.stang();
  r = undefined;
});

const MAPP = 'NMK Trål';
const TORSK = 'Torsk_vuxen_vastkusten_2025.tif';
const KOLJA = 'Kolja_vuxen_vastkusten_2025.tif';
const BLAVITLING = 'Blavitling_vuxen_vastkusten_2025.tif';
const LYRTORSK = 'Lyrtorsk_vuxen_vastkusten_2025.tif';
// Ett NFD-namn, som en fil från macOS: gränssnittet ska skicka tillbaka exakt det servern listade.
const GADDA = 'Gädda_uppväxt_ostkusten_2025.tif';
const FYRA = [TORSK, KOLJA, BLAVITLING, LYRTORSK];
const sokvag = (namn: string) => `${MAPP}/${namn}`;

function rad(delar: Partial<Rad>): Rad {
  return Object.assign(Object.fromEntries(KATALOG_KOLUMNER.map((k) => [k, null])) as Rad, delar);
}
const kartrad = (x: Rad, status: Status = 'publicerad', version: number | null = 1): KartRad => ({ rad: x, status, fel: [], version });

const GEMENSAMT = { projekt: 'NMK', kalla: 'Nationell marin kartering (Trål)', licens: 'CC BY 4.0', kontakt: 'SLU-Aqua-fiskkartor@slu.se', sprak: 'sv', farg: 'YlGnBu' };
const ANDRA = [
  kartrad(rad({ ...GEMENSAMT, id: 'torsk-vuxen-2024', titel: 'Torsk vuxen', citering: 'Erlandsson 2024', ar: '2024', visas: 'ja', fil_klassad: `${MAPP}/Torsk_2024.tif`, art: 'Torsk', vetenskapligt_namn: 'Gadus morhua', klasser: '5=Viktigt;10=Mycket viktigt' })),
  kartrad(rad({ ...GEMENSAMT, id: 'kolja-vuxen-2024', titel: 'Kolja vuxen', citering: 'Erlandsson 2024', ar: '2024', visas: 'ja', fil_klassad: `${MAPP}/Kolja_2024.tif`, art: 'Kolja', vetenskapligt_namn: 'Melanogrammus aeglefinus', klasser: '5=Viktigt;10=Mycket viktigt' })),
];

const ARTER: Record<string, [string, string, string]> = {
  Torsk: ['Torsk', 'Vuxen', 'västkusten'],
  Kolja: ['Kolja', 'Vuxen', 'västkusten'],
  Blavitling: ['Blåvitling', 'Vuxen', 'västkusten'],
  Lyrtorsk: ['Lyrtorsk', 'Vuxen', 'västkusten'],
  Gädda: ['Gädda', 'Uppväxt', 'ostkusten'],
};
function forslag(f: string): Forslag {
  const namn = f.split('/').pop()!.normalize('NFC');
  const [art, stadium, omrade] = ARTER[namn.split('_')[0]] ?? [namn.split('_')[0], 'Vuxen', 'västkusten'];
  const titel = `${art} ${stadium.toLowerCase()} ${omrade}`;
  const id = titel.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, '-') + '-2025';
  const kontinuerlig = namn.startsWith('Torsk') ? [`rst/${f}`] : [];
  return { fil: f, titel, id, art, artKand: art !== 'Blåvitling', livsstadium: stadium, omrade, ar: 2025, kontinuerlig };
}
const ID = (namn: string) => forslag(sokvag(namn)).id!;
const TITEL = (namn: string) => forslag(sokvag(namn)).titel!;

const FAKTA: Filfakta = {
  epsg: 3006, crs: 'SWEREF99 TM', upplosning: 25, bredd: 200, hojd: 200, varden: [5, 10], min: 5, max: 10, nodata: 255,
  bytes: 38_000_000, webbBytes: 7_000_000, kontroll: [{ typ: 'ok', text: 'Koordinatsystemet är SWEREF99 TM (EPSG:3006)' }],
};
// Lyrtorsk har ett fel i filen, så att en rad i omgången har något att rätta.
const faktaFor = (f: string): Filfakta => (f.includes('Lyrtorsk') ? { ...FAKTA, kontroll: [{ typ: 'fel', text: 'Rastret saknar koordinatsystem' }] } : FAKTA);

const KRAVDA = ['id', 'titel', 'projekt', 'kalla', 'citering', 'ar', 'licens', 'kontakt', 'sprak', 'farg'] as const;
// Som validera_rad(): "<id>: <kolumn> saknas".
function kontrollera(f: Fraga) {
  const x = f.json.rad as Rad;
  const id = x.id ?? '(rad utan id)';
  return { fel: KRAVDA.filter((k) => !x[k]).map((k) => `${id}: ${k} saknas`) };
}
const ekoSpara = (f: Fraga) => ({ ...kartrad(f.json.rad as Rad, (f.json.rad as Rad).visas === 'utkast' ? 'utkast' : 'andrad', null), meddelanden: [] });

const MINI = (n: number) => `/miniatyr/${String(n).padStart(16, '0')}.png`;
const klar = (id: string, typ: string, resultat: unknown): Jobb => ({ id, typ, tillstand: 'klar', andel: 1, meddelande: 'Klart', resultat });

/** Låtsas-API:et. Filfakta och miniatyrer är jobb; kontrollen och förslagen svarar direkt. */
function api(filer: string[] = [...FYRA, GADDA], fakta: (fil: string) => Filfakta = faktaFor): Svar {
  const faktajobb = new Map<string, string>();
  return {
    'GET /api/kartor': { kartor: ANDRA, jobb: null },
    'GET /api/filer': { mappar: [MAPP, 'NMK Yngel'], filer: [] },
    [`GET /api/filer?mapp=${MAPP}`]: { mappar: [], filer: filer.map((namn) => ({ namn, bytes: 38_000_000 })) },
    'POST /api/forslag': (f: Fraga) => ({ forslag: (f.json.filer as string[]).map(forslag) }),
    'POST /api/kontrollera': kontrollera,
    'POST /api/filfakta': (f: Fraga) => {
      const id = `fakta-${faktajobb.size}`;
      faktajobb.set(id, f.json.fil);
      return { jobb: id };
    },
    'GET /api/jobb/:id': (f: Fraga) => {
      const id = f.sokvag.split('/').pop()!;
      const fil_ = faktajobb.get(id);
      return fil_ ? klar(id, 'filfakta', fakta(fil_)) : svar(404, { fel: `Okänt jobb ${id}` });
    },
    'POST /api/miniatyrer': { jobb: 'mini' },
    ...jobbForlopp('mini', [
      { tillstand: 'pagar', typ: 'miniatyrer', andel: 0.2, meddelande: 'Gör miniatyr 1 av 5' },
      { tillstand: 'pagar', typ: 'miniatyrer', andel: 0.6, meddelande: 'Gör miniatyr 3 av 5' },
      {
        tillstand: 'klar', typ: 'miniatyrer', andel: 1,
        resultat: Object.fromEntries(filer.map((namn, i) => [sokvag(namn), namn.startsWith('Lyrtorsk') ? null : MINI(i)])),
      },
    ]),
    ...Object.fromEntries(filer.map((_, i) => [`GET ${MINI(i)}`, fil(TOM_PNG, 'image/png')])),
    'POST /api/forhandsvisning': { jobb: 'visning' },
    ...jobbForlopp('visning', [{ tillstand: 'klar', typ: 'forhandsvisning', resultat: { url: `/forhandsvisning/${KLASSAD}/`, fil: 'visning.tif', epsg: 3006, hash: KLASSAD } }]),
    'PUT /api/kartor/:id': ekoSpara,
  };
}

async function oppna(page: Page, extra: Svar = {}, filer?: string[], fakta?: (fil: string) => Filfakta) {
  await cartoTom(page);
  r = await startaRedigering(page, { ...api(filer, fakta), ...extra }, { forhandsvisning: mapp });
  await page.goto(r.adress + '#/omgang');
  await expect(page.getByRole('heading', { level: 1, name: 'Ny omgång' })).toBeVisible();
}

/** Väljer filer i mappen NMK Trål i filbläddraren (alla när `namn` saknas). */
async function valjFiler(page: Page, namn?: string[]) {
  await page.getByRole('button', { name: 'Välj filer', exact: true }).click();
  const dialog = page.getByRole('dialog', { name: 'Välj de klassade filerna' });
  await dialog.getByRole('button', { name: MAPP, exact: true }).click();
  if (namn) {
    for (const n of namn) await dialog.getByRole('checkbox', { name: new RegExp(`^${n.normalize('NFC').replace(/\./g, '\\.')}`) }).check();
  } else {
    await dialog.getByRole('button', { name: 'Markera alla filer i mappen' }).click();
  }
  await dialog.getByRole('button', { name: /^Välj \d+ fil(er)?$/ }).click();
  await expect(dialog).toHaveCount(0);
}

/** Steg 2: citeringen saknas i de andra kartorna, så den fylls i här. */
async function gemensamt(page: Page, citering = 'Florin m fl 2025') {
  await page.getByLabel('Citering').fill(citering);
  await page.getByRole('button', { name: 'Fortsätt' }).click();
  await expect(page.getByRole('table')).toBeVisible();
}

const steg = (page: Page) => page.getByRole('list', { name: 'Steg' }).getByRole('listitem');
// Skiftlägeskänsligt, så att Torsk_… inte också träffar Lyrtorsk_….
const raden = (page: Page, namn: string) =>
  page.locator('tbody tr').filter({ hasText: new RegExp(namn.normalize('NFC').replace(/[.*+?^${}()|[\]\\]/g, '\\$&')) });
const kontroll = (page: Page, namn: string) => raden(page, namn).locator('td').last();
const fot = (page: Page) => page.getByRole('region', { name: 'Kontrollera och publicera' });
const vald = (page: Page) => page.getByRole('complementary');
const iVald = (page: Page, etikett: string) =>
  vald(page).locator('dl').first().locator(':scope > div').filter({ has: page.locator('dt', { hasText: new RegExp(`^${etikett}$`) }) }).locator('dd');

test('stegen visar var man är', async ({ page }) => {
  await oppna(page);
  await expect(steg(page)).toHaveText([/Välj filer$/, /Gemensamma uppgifter$/, /Uppgifter per karta$/, /Kontrollera och publicera$/]);
  await expect(steg(page).nth(0)).toHaveAttribute('aria-current', 'step');
  await expect(page.locator('[aria-current="step"]')).toHaveCount(1);

  await valjFiler(page, [TORSK, KOLJA]);
  await expect(page.getByRole('heading', { level: 1, name: 'Ny omgång: 2 filer' })).toBeVisible();
  await expect(steg(page).nth(1)).toHaveAttribute('aria-current', 'step');
  await expect(steg(page).nth(0)).toContainText('(klart)');
  await expect(steg(page).nth(0)).not.toHaveAttribute('aria-current', 'step');

  await gemensamt(page);
  await expect(steg(page).nth(2)).toHaveAttribute('aria-current', 'step');
  await expect(steg(page).nth(1)).toContainText('(klart)');

  // Ändra de gemensamma uppgifterna och tillbaka.
  await page.getByRole('region', { name: 'Gemensamt för alla 2 kartor' }).getByRole('button', { name: 'Ändra' }).click();
  await expect(steg(page).nth(1)).toHaveAttribute('aria-current', 'step');
  await expect(page.getByRole('heading', { level: 2, name: 'Gemensamt för alla 2 kartor' })).toBeFocused();
  await page.getByRole('button', { name: 'Fortsätt' }).click();
  await expect(steg(page).nth(2)).toHaveAttribute('aria-current', 'step');
  await expect(page.locator('[aria-current="step"]')).toHaveCount(1);
});

test('de gemensamma uppgifterna gäller alla rader', async ({ page }) => {
  await oppna(page);
  await valjFiler(page, [TORSK, KOLJA]);
  // Förslag från andra kartor i samma mapp.
  await expect(page.getByLabel('Projekt')).toHaveValue('NMK');
  await expect(page.getByLabel('Källa', { exact: true })).toHaveValue('Nationell marin kartering (Trål)');
  await expect(page.getByLabel('Källa', { exact: true })).toHaveAccessibleDescription(/Förslag från andra kartor/);
  await expect(page.getByLabel('Betydelse för värdet 5')).toHaveValue('Viktigt');
  // Titel och art fylls i per karta, inte här.
  await expect(page.getByLabel('Titel', { exact: true })).toHaveCount(0);
  await gemensamt(page);

  const gem = page.getByRole('region', { name: 'Gemensamt för alla 2 kartor' });
  await expect(gem).toContainText('Florin m fl 2025');
  await expect(gem).toContainText('Viktigt (5), Mycket viktigt (10)');
  await expect(gem).toContainText('Nationell marin kartering (Trål)');
  // Året är tomt här men finns i varje filnamn.
  await expect(gem.locator('dl > div').filter({ hasText: /^År/ }).locator('dd')).toHaveText('Ur filnamnen');

  // Båda raderna kontrolleras med de gemensamma uppgifterna.
  await expect.poll(() => new Set(r!.fragor('POST', '/api/kontrollera').map((f) => f.json.rad.fil_klassad)).size).toBe(2);
  for (const f of r!.fragor('POST', '/api/kontrollera')) {
    expect(f.json.rad).toMatchObject({ projekt: 'NMK', citering: 'Florin m fl 2025', licens: 'CC BY 4.0', sprak: 'sv', visas: 'ja' });
  }
  await expect(kontroll(page, TORSK)).toHaveText('Klar');
  await expect(kontroll(page, KOLJA)).toHaveText('Klar');

  // En ändring av det gemensamma gäller alla rader.
  await gem.getByRole('button', { name: 'Ändra' }).click();
  await page.getByLabel('Citering').fill('Florin m fl 2026');
  await page.getByRole('button', { name: 'Fortsätt' }).click();
  await expect(gem).toContainText('Florin m fl 2026');
  await expect.poll(() => r!.fragor('POST', '/api/kontrollera').filter((f) => f.json.rad.citering === 'Florin m fl 2026').length).toBe(2);
  await raden(page, KOLJA).getByRole('button', { name: `Visa ${KOLJA} större` }).click();
  await expect(iVald(page, 'Citering')).toHaveText('Florin m fl 2026');

  // Ett tomt gemensamt fält ger ett fel på varje rad.
  await gem.getByRole('button', { name: 'Ändra' }).click();
  await page.getByLabel('Citering').fill('');
  await page.getByRole('button', { name: 'Fortsätt' }).click();
  await expect(kontroll(page, TORSK)).toHaveText('Att rätta: Citering saknas');
  await expect(kontroll(page, KOLJA)).toHaveText('Att rätta: Citering saknas');
  await expect(fot(page)).toContainText('2 att rätta');
});

test('ett inskrivet gemensamt år går före året ur filnamnet, och året syns och går att ändra per rad', async ({ page }) => {
  await oppna(page);
  await valjFiler(page, [TORSK, KOLJA]);
  await page.getByLabel('År', { exact: true }).fill('2023');
  await gemensamt(page);
  const gem = page.getByRole('region', { name: 'Gemensamt för alla 2 kartor' });
  await expect(gem.locator('dl > div').filter({ hasText: /^År/ }).locator('dd')).toHaveText('2023');
  await expect(page.getByLabel(`År för ${TORSK}`)).toHaveValue('2023');
  await expect(page.getByLabel(`År för ${KOLJA}`)).toHaveValue('2023');
  await expect(page.getByLabel(`År för ${TORSK}`)).not.toHaveAccessibleDescription(/Förslag/);
  const torsk2023 = ID(TORSK).replace(/2025$/, '2023');
  await expect.poll(() => r!.fragor('POST', '/api/kontrollera').some((f) => f.json.rad.id === torsk2023 && f.json.rad.ar === '2023')).toBe(true);

  // Ett år som skrivs på raden går före det gemensamma.
  await page.getByLabel(`År för ${KOLJA}`).fill('2021');
  await expect.poll(() => r!.fragor('POST', '/api/kontrollera').some((f) => f.json.rad.fil_klassad === sokvag(KOLJA) && f.json.rad.ar === '2021')).toBe(true);
  await expect(page.getByLabel(`År för ${TORSK}`)).toHaveValue('2023');

  // Utan gemensamt år får raderna året ur filnamnet igen (utom den som har ett eget).
  await gem.getByRole('button', { name: 'Ändra' }).click();
  await page.getByLabel('År', { exact: true }).fill('');
  await page.getByRole('button', { name: 'Fortsätt' }).click();
  await expect(page.getByLabel(`År för ${TORSK}`)).toHaveValue('2025');
  await expect(page.getByLabel(`År för ${TORSK}`)).toHaveAccessibleDescription(/Förslag ur filnamnet/);
  await expect(page.getByLabel(`År för ${KOLJA}`)).toHaveValue('2021');
  expect(await granska(page)).toEqual([]);
});

test('en rad per karta med miniatyr, förslag och kontroll', async ({ page }) => {
  await oppna(page);
  await valjFiler(page);
  await expect(page.getByRole('heading', { level: 1, name: 'Ny omgång: 5 filer' })).toBeVisible();
  await gemensamt(page);
  await expect(page.locator('tbody tr')).toHaveCount(5);
  await expect(page.getByRole('table')).toHaveAccessibleName(/Kartorna i omgången/);
  await expect(page.getByRole('columnheader')).toHaveText(['Karta', 'Fil och titel', 'Art', 'Livsstadium', 'År', 'Kontroll']);
  await expect(page.getByLabel(`År för ${TORSK}`)).toHaveValue('2025');
  await expect(page.getByLabel(`År för ${TORSK}`)).toHaveAccessibleDescription(/Förslag ur filnamnet/);

  // Ett anrop för förslagen och ett jobb för miniatyrerna, med sökvägarna exakt som servern listade dem.
  const alla = [...FYRA, GADDA].map(sokvag);
  expect(r!.fragor('POST', '/api/forslag')).toHaveLength(1);
  expect(r!.fragor('POST', '/api/forslag')[0].json.filer.slice().sort()).toEqual(alla.slice().sort());
  expect(r!.fragor('POST', '/api/miniatyrer')).toHaveLength(1);
  expect(r!.fragor('POST', '/api/miniatyrer')[0].json.filer.slice().sort()).toEqual(alla.slice().sort());
  await expect.poll(() => r!.fragor('POST', '/api/filfakta').map((f) => f.json.fil)).toContain(sokvag(GADDA));

  // Förslagen ur filnamnen: titel, art och livsstadium.
  await expect(page.getByLabel(TORSK, { exact: true })).toHaveValue(TITEL(TORSK));
  await expect(page.getByLabel(TORSK, { exact: true })).toHaveAccessibleDescription(/Förslag ur filnamnet/);
  await expect(page.getByLabel(`Art för ${TORSK}`)).toHaveValue('Torsk');
  await expect(page.getByLabel(`Livsstadium för ${TORSK}`)).toHaveValue('Vuxen');
  const gadda = GADDA.normalize('NFC');
  await expect(page.getByLabel(gadda, { exact: true })).toHaveValue('Gädda uppväxt ostkusten');
  await expect(page.getByLabel(`Livsstadium för ${gadda}`)).toHaveValue('Uppväxt');

  // Miniatyrerna dyker upp när jobbet är klart; en fil utan miniatyr får en tom ruta.
  await expect(raden(page, TORSK).locator('img')).toHaveAttribute('src', MINI(0), { timeout: 10_000 });
  await expect(raden(page, gadda).locator('img')).toHaveAttribute('src', MINI(4));
  await expect(raden(page, LYRTORSK)).toContainText('Ingen bild');
  await expect(raden(page, LYRTORSK).locator('img')).toHaveCount(0);
  await expect(page.getByRole('progressbar', { name: 'Gör miniatyrerna' })).toHaveCount(0);

  // Den kontinuerliga filen paras som för en karta.
  await expect(raden(page, TORSK)).toContainText(`Kontinuerlig fil: ${TORSK}`);
  await expect(raden(page, KOLJA)).toContainText('Ingen kontinuerlig fil hittades');

  // Kontrollen: text och ikon, inte bara färg.
  await expect(kontroll(page, TORSK)).toHaveText('Klar');
  await expect(kontroll(page, BLAVITLING)).toHaveText('Varning: Arten saknar silhuett. Lägg till');
  await expect(kontroll(page, BLAVITLING).getByRole('link', { name: 'Lägg till' })).toHaveAttribute('href', '#/arter');
  await expect(kontroll(page, LYRTORSK)).toHaveText('Att rätta: Rastret saknar koordinatsystem');
  await expect(fot(page)).toContainText('3 klara');
  await expect(fot(page)).toContainText('1 med varning');
  await expect(fot(page)).toContainText('1 att rätta');

  // En ändrad titel kontrolleras igen, och id:t följer titeln.
  await page.getByLabel(TORSK, { exact: true }).fill('Torsk vuxen Skagerrak');
  await expect.poll(() => r!.fragor('POST', '/api/kontrollera').some((f) => f.json.rad.id === 'torsk-vuxen-skagerrak-2025')).toBe(true);
  await expect(page.getByLabel(TORSK, { exact: true })).not.toHaveAccessibleDescription(/Förslag/);
  expect(r!.omatchade).toEqual([]);
});

const XLSX = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

test('Fyll i från Excel skriver över förslagen', async ({ page }) => {
  const tabell = [
    rad({ fil_klassad: sokvag(TORSK), titel: 'Torsk vuxen Skagerrak', citering: 'Tabell 2025', livsstadium: 'Vuxen', visas: 'ja' }),
    rad({ fil_klassad: sokvag(GADDA).normalize('NFC'), titel: 'Gädda (tabell)', livsstadium: 'Vuxen' }),
    rad({ fil_klassad: `${MAPP}/Finns_inte.tif`, titel: 'Okänd' }),
  ];
  await oppna(page, { 'POST /api/excel': { rader: tabell } });
  await valjFiler(page, [TORSK, KOLJA, GADDA]);
  await gemensamt(page);
  // Det man skriver på raden skrivs också över av tabellen.
  await page.getByLabel(TORSK, { exact: true }).fill('Min egen titel');

  const innehall = Buffer.from('PK\u0003\u0004 en tabell');
  const val = page.waitForEvent('filechooser');
  await page.getByRole('button', { name: 'Fyll i från Excel' }).click();
  await (await val).setFiles({ name: 'omgang.xlsx', mimeType: XLSX, buffer: innehall });

  const meddelande = page.getByRole('status').filter({ hasText: 'Tabellen' });
  await expect(meddelande).toContainText('Tabellen fyllde i uppgifter för 2 kartor.');
  await expect(meddelande).toContainText('1 rad i tabellen gäller en fil som inte finns i omgången:');
  await expect(meddelande).toContainText(`${MAPP}/Finns_inte.tif`);
  const excel = r!.fragor('POST', '/api/excel');
  expect(excel).toHaveLength(1);
  expect(excel[0].huvuden['content-type']).toBe(XLSX);
  expect(excel[0].kropp?.equals(innehall)).toBe(true);

  const titel = page.getByLabel(TORSK, { exact: true });
  await expect(titel).toHaveValue('Torsk vuxen Skagerrak');
  await expect(titel).toHaveAccessibleDescription(/Från Excel/);
  await expect(raden(page, TORSK).getByText('Från Excel').first()).toBeVisible();
  const gadda = GADDA.normalize('NFC');
  await expect(page.getByLabel(gadda, { exact: true })).toHaveValue('Gädda (tabell)');
  await expect(page.getByLabel(`Livsstadium för ${gadda}`)).toHaveValue('Vuxen');
  // Kolja fanns inte i tabellen: förslagen står kvar.
  await expect(page.getByLabel(KOLJA, { exact: true })).toHaveValue(TITEL(KOLJA));
  await expect(page.getByLabel(KOLJA, { exact: true })).toHaveAccessibleDescription(/Förslag ur filnamnet/);

  // Tabellens citering gäller bara den raden.
  await raden(page, TORSK).getByRole('button', { name: `Visa ${TORSK} större` }).click();
  await expect(iVald(page, 'Citering')).toHaveText('Tabell 2025');
  await expect(iVald(page, 'Id')).toHaveText('torsk-vuxen-skagerrak-2025');
  await page.getByRole('button', { name: 'Nästa fil' }).click();
  await expect(iVald(page, 'Citering')).toHaveText('Florin m fl 2025');
  expect(await granska(page)).toEqual([]);
});

test('vald rad visas större med alla uppgifter', async ({ page }) => {
  await oppna(page);
  await valjFiler(page, FYRA);
  await gemensamt(page);
  // Ingen full förhandsvisning förrän en karta öppnas.
  await expect(vald(page)).toContainText('Välj en karta i tabellen');
  expect(r!.fragor('POST', '/api/forhandsvisning')).toHaveLength(0);

  await raden(page, KOLJA).getByRole('button', { name: `Visa ${KOLJA} större` }).click();
  await expect(vald(page).getByRole('heading', { level: 2 })).toHaveText(TITEL(KOLJA));
  await expect(raden(page, KOLJA).getByRole('button', { name: `Visa ${KOLJA} större` })).toHaveAttribute('aria-current', 'true');
  await expect(iVald(page, 'Fil')).toHaveText(sokvag(KOLJA));
  await expect(iVald(page, 'Id')).toHaveText(ID(KOLJA));
  await expect(iVald(page, 'Art')).toHaveText('Kolja (Melanogrammus aeglefinus), vuxen');
  await expect(iVald(page, 'Projekt')).toHaveText('NMK');
  await expect(iVald(page, 'Källa')).toHaveText('Nationell marin kartering (Trål)');
  await expect(iVald(page, 'Citering')).toHaveText('Florin m fl 2025');
  await expect(iVald(page, 'År')).toHaveText('2025');
  await expect(iVald(page, 'Licens')).toHaveText('CC BY 4.0');
  await expect(iVald(page, 'Klasser')).toHaveText('Viktigt (5), Mycket viktigt (10)');
  await expect(iVald(page, 'Koordinatsystem')).toHaveText('SWEREF 99 TM');
  await expect(iVald(page, 'Kontroll')).toHaveText('Klar att publicera');

  // Den fulla förhandsvisningen görs först nu.
  await expect.poll(() => r!.fragor('POST', '/api/forhandsvisning').length).toBe(1);
  expect(r!.fragor('POST', '/api/forhandsvisning')[0].json).toMatchObject({ fil: sokvag(KOLJA), roll: 'klassad' });
  await vantaKarta(page);
  await expect(page.getByTestId('legend')).toContainText('Mycket viktigt');

  // Nästa och Föregående byter rad.
  await page.getByRole('button', { name: 'Nästa fil' }).click();
  await expect(vald(page).getByRole('heading', { level: 2 })).toHaveText(TITEL(BLAVITLING));
  await expect(iVald(page, 'Kontroll')).toContainText('Arten saknar silhuett.');
  await page.getByRole('button', { name: 'Nästa fil' }).click();
  await expect(vald(page).getByRole('heading', { level: 2 })).toHaveText(TITEL(LYRTORSK));
  await expect(iVald(page, 'Kontroll')).toContainText('Rastret saknar koordinatsystem');
  await expect(page.getByRole('button', { name: 'Nästa fil' })).toBeDisabled();
  await page.getByRole('button', { name: 'Föregående fil' }).click();
  await page.getByRole('button', { name: 'Föregående fil' }).click();
  await expect(vald(page).getByRole('heading', { level: 2 })).toHaveText(TITEL(KOLJA));
  await page.getByRole('button', { name: 'Föregående fil' }).click();
  await expect(vald(page).getByRole('heading', { level: 2 })).toHaveText(TITEL(TORSK));
  await expect(page.getByRole('button', { name: 'Föregående fil' })).toBeDisabled();
  await expect(vald(page).getByRole('status').filter({ hasText: 'Karta 1 av 4' })).toHaveText(`Karta 1 av 4: ${TITEL(TORSK)}`);

  // Alla uppgifter för kartan går att ändra i en dialog; det gäller bara den kartan.
  const oppnaKnapp = vald(page).getByRole('button', { name: 'Öppna alla uppgifter för den här kartan' });
  await oppnaKnapp.click();
  const dialog = page.getByRole('dialog', { name: `Alla uppgifter: ${TITEL(TORSK)}` });
  await expect(dialog).toBeVisible();
  await expect(dialog.getByLabel('Vetenskapligt namn')).toHaveValue('Gadus morhua');
  await expect(dialog.getByLabel('Kontinuerlig fil', { exact: true })).toHaveValue(`rst/${sokvag(TORSK)}`);
  await dialog.locator('summary', { hasText: 'Fler uppgifter' }).click();
  await dialog.getByLabel('Rödlistan').fill('VU');
  await dialog.getByLabel('Citering').fill('Egen citering 2025');
  expect(await granska(page)).toEqual([]);
  await dialog.getByRole('button', { name: 'Klar' }).click();
  await expect(dialog).toHaveCount(0);
  await expect(oppnaKnapp).toBeFocused();
  await expect(iVald(page, 'Citering')).toHaveText('Egen citering 2025');
  await expect(iVald(page, 'Rödlistan')).toHaveText('VU');
  await page.getByRole('button', { name: 'Nästa fil' }).click();
  await expect(iVald(page, 'Citering')).toHaveText('Florin m fl 2025');
});

test('Publicera N kartor publicerar bara de klara', async ({ page }) => {
  let slapp!: () => void;
  const grind = new Promise<void>((ok) => (slapp = ok));
  await oppna(page, {
    'PUT /api/kartor/:id': async (f: Fraga) => {
      await grind;
      return ekoSpara(f);
    },
    'POST /api/publicera': { jobb: 'p1' },
    ...jobbForlopp('p1', [
      { tillstand: 'pagar', typ: 'publicera', andel: 0.3, meddelande: `Publicerar ${ID(TORSK)} (1 av 3)` },
      { tillstand: 'pagar', typ: 'publicera', andel: 0.6, meddelande: `Publicerar ${ID(KOLJA)} (2 av 3)` },
      {
        tillstand: 'klar', typ: 'publicera', andel: 1,
        resultat: [ID(TORSK), ID(KOLJA), ID(BLAVITLING)].map((id) => ({ id, status: 'publicerad', meddelande: '' })),
      },
    ]),
  });
  await valjFiler(page, FYRA);
  await gemensamt(page);

  await expect(fot(page)).toContainText('2 klara');
  await expect(fot(page)).toContainText('1 med varning');
  await expect(fot(page)).toContainText('1 att rätta');
  await expect(fot(page)).toContainText('Kartan med fel väntar som utkast tills den är rättad.');
  const publicera = fot(page).getByRole('button', { name: 'Publicera 3 kartor' });
  await expect(publicera).toBeEnabled();
  await publicera.click();

  // Medan kartorna sparas är uppgifterna låsta, och en ändring under tiden står kvar.
  await expect(page.locator('[inert] table')).toHaveCount(1);
  await expect(page.getByText('Uppgifterna är låsta medan kartorna publiceras.', { exact: false })).toBeVisible();
  await expect(steg(page).nth(3)).toHaveAttribute('aria-current', 'step');
  await page.getByLabel(TORSK, { exact: true }).evaluate((el: HTMLInputElement) => {
    el.value = 'Torsk ändrad under tiden';
    el.dispatchEvent(new Event('input', { bubbles: true }));
  });
  slapp();

  await expect(fot(page).getByRole('progressbar', { name: 'Publicerar' })).toBeVisible();
  const utfall = fot(page).getByRole('status').filter({ hasText: 'publicerade' });
  await expect(utfall).toContainText('3 kartor är publicerade. 1 karta är sparad som utkast.', { timeout: 10_000 });
  await expect(utfall).toBeFocused();
  await expect(utfall.getByRole('listitem')).toHaveText([
    `${TITEL(TORSK)}: publicerad`,
    `${TITEL(KOLJA)}: publicerad`,
    `${TITEL(BLAVITLING)}: publicerad`,
    `${TITEL(LYRTORSK)}: sparad som utkast. Att rätta: Rastret saknar koordinatsystem`,
  ]);

  // Alla rader sparas som nya rader; de klara med visas ja och den med fel som utkast.
  const put = r!.fragor('PUT');
  expect(put.map((f) => f.sokvag)).toEqual(FYRA.map((n) => `/api/kartor/${ID(n)}`));
  expect(put.map((f) => f.json.rad.visas)).toEqual(['ja', 'ja', 'ja', 'utkast']);
  expect(put.every((f) => f.json.grund === null)).toBe(true);
  expect(put.map((f) => f.json.rad.fil_klassad)).toEqual(FYRA.map(sokvag));
  expect(Object.keys(put[0].json.rad)).toEqual([...KATALOG_KOLUMNER]);
  expect(r!.fragor('POST', '/api/publicera')).toHaveLength(1);
  expect(r!.fragor('POST', '/api/publicera')[0].json).toEqual({ ids: [ID(TORSK), ID(KOLJA), ID(BLAVITLING)] });

  // Ändringen under sparandet står kvar, och nästa sparning har den sparade raden som grund.
  await expect(page.getByLabel(TORSK, { exact: true })).toHaveValue('Torsk ändrad under tiden');
  await expect(page.locator('[inert] table')).toHaveCount(0);
  await fot(page).getByRole('button', { name: 'Spara utkast' }).click();
  await expect.poll(() => r!.fragor('PUT').length).toBe(8);
  const andra = r!.fragor('PUT')[4].json;
  expect(r!.fragor('PUT')[4].sokvag).toBe(`/api/kartor/${ID(TORSK)}`);
  expect(andra.grund.titel).toBe(TITEL(TORSK));
  expect(andra.rad.titel).toBe('Torsk ändrad under tiden');
  // En publicerad karta blir inte ett utkast igen.
  expect(andra.rad.visas).toBe('ja');
  expect(r!.fragor('PUT')[7].json.rad.visas).toBe('utkast');
});

test('en kontinuerlig fil blir en kontinuerlig karta utan klasser och sparas som fil_kontinuerlig', async ({ page }) => {
  // Torsk är en sannolikhetskarta (flyttal med många värden), Kolja är klassad.
  const kont = (f: string): Filfakta => (f.includes('Torsk') ? { ...FAKTA, varden: null, min: 0.0013, max: 0.02, nodata: null } : FAKTA);
  await oppna(page, { 'POST /api/publicera': { jobb: 'p1' }, ...jobbForlopp('p1', [{ tillstand: 'klar', typ: 'publicera', andel: 1, resultat: [] }]) }, undefined, kont);
  await valjFiler(page, [TORSK, KOLJA]);
  await gemensamt(page);

  await expect(raden(page, TORSK)).toContainText('Kontinuerlig karta (utan klasser)');
  await expect(raden(page, KOLJA)).toContainText('Ingen kontinuerlig fil hittades');
  await expect(fot(page)).toContainText('2 klara');
  await fot(page).getByRole('button', { name: 'Publicera 2 kartor' }).click();
  await expect.poll(() => r!.fragor('PUT').length).toBe(2);
  const [torsk, kolja] = r!.fragor('PUT').map((f) => f.json.rad as Rad);
  expect(torsk).toMatchObject({ fil_klassad: null, fil_kontinuerlig: sokvag(TORSK), klasser: null });
  expect(kolja).toMatchObject({ fil_klassad: sokvag(KOLJA), fil_kontinuerlig: null });
});

test('en fil som inte gick att läsa första gången läses en gång till', async ({ page }) => {
  // Det första jobbet för Elritsas sannolikhet dör (som när många jobb startar samtidigt); det andra går.
  const filer = ['Elritsa', 'Gärs'].flatMap((a) => [`${a}_ensemble_binary_d0-6m.tif`, `${a}_ensemble_wmean_d0-6m.tif`]);
  const fakta = (f: string): Filfakta =>
    f.includes('wmean') ? { ...FAKTA, varden: null, min: 0.001, max: 0.92, nodata: null } : { ...FAKTA, varden: [0, 1], min: 0, max: 1 };
  const jobb = new Map<string, string>();
  let dott = false;
  await oppna(
    page,
    {
      'POST /api/filfakta': (f: Fraga) => {
        const id = `fakta-${jobb.size}`;
        jobb.set(id, f.json.fil);
        return { jobb: id };
      },
      'GET /api/jobb/:id': (f: Fraga) => {
        const id = f.sokvag.split('/').pop()!;
        const fil_ = jobb.get(id);
        if (!fil_) return svar(404, { fel: `Okänt jobb ${id}` });
        if (fil_.includes('Elritsa_ensemble_wmean') && !dott) {
          dott = true;
          return { id, typ: 'filfakta', tillstand: 'fel', andel: null, meddelande: 'Jobbets process stannade oväntat.', resultat: null };
        }
        return klar(id, 'filfakta', fakta(fil_));
      },
    },
    filer,
    fakta,
  );
  await valjFiler(page);
  const binary = page.getByRole('group', { name: 'Lager' }).getByRole('region', { name: /Filer med ”binary”/ });
  await binary.getByLabel('Betydelse för värdet 1 i lagret Binary').fill('Lämpligt');
  await binary.getByLabel('Betydelse för värdet 0 i lagret Binary').fill('Inte lämpligt');
  await gemensamt(page);
  await expect(kontroll(page, 'Elritsa_ensemble')).toHaveText('Klar');
  await expect(kontroll(page, 'Gärs_ensemble')).toHaveText('Klar');
  expect(dott).toBe(true);
  expect([...jobb.values()].filter((f) => f.includes('Elritsa_ensemble_wmean'))).toHaveLength(2);
});

test('ett lager vars fil inte har några värden visar det, inte att typen saknas', async ({ page }) => {
  // Elritsas sannolikhet har bara nodata: lagrets typ går inte att avgöra. Kontrollen (som i R) säger att
  // typen saknas, men raden visar vad som är fel med filen.
  const filer = ['Elritsa', 'Gärs'].flatMap((a) => [`${a}_ensemble_binary_d0-6m.tif`, `${a}_ensemble_wmean_d0-6m.tif`]);
  const tom: Filfakta = { ...FAKTA, varden: [], min: null, max: null, kontroll: [{ typ: 'fel', text: 'Rastret innehåller inga giltiga värden (bara nodata)' }] };
  const fakta = (f: string): Filfakta =>
    f.includes('wmean') ? (f.startsWith('Elritsa') || f.includes('/Elritsa') ? tom : { ...FAKTA, varden: null, min: 0.001, max: 0.92, nodata: null }) : { ...FAKTA, varden: [0, 1], min: 0, max: 1 };
  const medTyp = (f: Fraga) => {
    const x = f.json.rad as Rad;
    const lager = x.lager ? (JSON.parse(x.lager) as { namn: string; typ?: string }[]) : [];
    return { fel: [...kontrollera(f).fel, ...lager.filter((l) => !l.typ).map((l) => `${x.id}: lagret ${l.namn}: typ saknas: lagret ska vara klassat eller kontinuerligt`)] };
  };
  await oppna(page, { 'POST /api/kontrollera': medTyp }, filer, fakta);
  await valjFiler(page);
  await page.getByRole('group', { name: 'Lager' }).getByRole('region', { name: /Filer med ”binary”/ }).getByLabel('Betydelse för värdet 1 i lagret Binary').fill('Lämpligt');
  await page.getByRole('group', { name: 'Lager' }).getByRole('region', { name: /Filer med ”binary”/ }).getByLabel('Betydelse för värdet 0 i lagret Binary').fill('Inte lämpligt');
  await gemensamt(page);
  await expect(kontroll(page, 'Gärs_ensemble')).toHaveText('Klar');
  await expect(kontroll(page, 'Elritsa_ensemble')).toContainText('Lagret Wmean: Rastret innehåller inga giltiga värden (bara nodata)');
  await expect(kontroll(page, 'Elritsa_ensemble')).not.toContainText('typ');
  await expect(kontroll(page, 'Elritsa_ensemble')).not.toContainText('NA');
});

test('filer från samma modell blir en karta med ett lager per fil, med namn och färgskala som användaren väljer', async ({ page }) => {
  // Två arter med tre filer var: klassad (0/1), sannolikhet och osäkerhet med helt andra värden. Filen med
  // osäkerheten har ett annat namn än de andra två, men samma art: den blir ändå ett lager.
  const filer = ['Torsk', 'Kolja'].flatMap((a) => [`${a}_ensemble_binary_d0-6m.tif`, `${a}_ensemble_sd.tif`, `${a}_ensemble_wmean_d0-6m.tif`]);
  const fakta = (f: string): Filfakta =>
    f.includes('wmean')
      ? { ...FAKTA, varden: null, min: 0.001, max: 0.92, nodata: null }
      : f.includes('_sd')
        ? { ...FAKTA, varden: null, min: -3.5, max: 240, nodata: null }
        : { ...FAKTA, varden: [0, 1], min: 0, max: 1 };
  await oppna(page, { 'POST /api/publicera': { jobb: 'p1' }, ...jobbForlopp('p1', [{ tillstand: 'klar', typ: 'publicera', andel: 1, resultat: [] }]) }, filer, fakta);
  await valjFiler(page);
  await expect(page.getByRole('heading', { level: 1, name: 'Ny omgång: 6 filer' })).toBeVisible();

  // Ett kort per lager, med förslag ur filnamnen och inga bestämda ord.
  const lagren = page.getByRole('group', { name: 'Lager' });
  const kort = (nyckel: string) => lagren.getByRole('region', { name: new RegExp(`Filer med ”${nyckel}”`) });
  await expect(kort('binary')).toContainText('2 kartor, klassade');
  await expect(kort('wmean')).toContainText('kontinuerliga');
  await expect(kort('binary').getByLabel('Lagrets namn')).toHaveValue('Binary');
  await kort('binary').getByLabel('Lagrets namn').fill('Lämpligt område');
  await kort('binary').getByLabel('Betydelse för värdet 0 i lagret Lämpligt område').fill('Inte lämpligt');
  await kort('binary').getByLabel('Betydelse för värdet 1 i lagret Lämpligt område').fill('Lämpligt');
  await kort('binary').getByLabel('Värdet 0 utan färg i lagret Lämpligt område').check();
  // En egen färg för klassen, ur färgväljaren.
  await kort('binary').getByLabel('Färg för värdet 1 i lagret Lämpligt område').fill('#e66101');
  await expect(kort('binary').getByLabel('Färgskala')).toHaveValue('egen');
  await kort('wmean').getByLabel('Lagrets namn').fill('Sannolikhet');
  await kort('wmean').getByLabel('Färgskala').selectOption('skog');
  await expect(kort('wmean').getByLabel('Värden', { exact: true })).toHaveValue('sannolikhet');
  // Värden som inte ligger mellan 0 och 1 är andra värden än sannolikheter.
  await kort('sd').getByLabel('Lagrets namn').fill('Osäkerhet');
  await expect(kort('sd').getByLabel('Värden', { exact: true })).toHaveValue('andra');
  await kort('sd').getByLabel('Vad värdena är').fill('standardavvikelse');
  await kort('sd').getByLabel('Färgskala').selectOption('lila');
  await gemensamt(page);

  await expect(page.getByRole('table').locator('tbody tr')).toHaveCount(2);
  await expect(raden(page, 'Torsk_ensemble')).toContainText('3 lager: Lämpligt område, Osäkerhet, Sannolikhet');
  await expect(page.getByText('Lämpligt område, Sannolikhet, Osäkerhet')).toHaveCount(0);

  // Den valda kartan visar lagren, och vilket lager som visas går att välja.
  await raden(page, 'Torsk_ensemble').getByRole('button', { name: /större/ }).click();
  await expect(iVald(page, 'Lager')).toHaveText('Lämpligt område (klassad); Osäkerhet (värden: standardavvikelse); Sannolikhet (sannolikhet)');
  const visas = vald(page).getByLabel('Lager som visas');
  await expect(visas.locator('option')).toHaveText(['Lämpligt område', 'Osäkerhet', 'Sannolikhet']);
  await visas.selectOption({ label: 'Osäkerhet' });
  await expect(visas).toHaveValue('sd');

  // Utan bock blir varje fil en egen karta; med bock blir de lager igen, med samma namn.
  const bock = page.getByRole('checkbox', { name: /Filer från samma modell blir en karta med flera lager/ });
  await bock.uncheck();
  await expect(page.getByRole('table').locator('tbody tr')).toHaveCount(6);
  await bock.check();
  await expect(page.getByRole('table').locator('tbody tr')).toHaveCount(2);
  await expect(raden(page, 'Kolja_ensemble')).toContainText('3 lager: Lämpligt område, Osäkerhet, Sannolikhet');

  // Förslaget är bara ett förslag: ett lager blir en egen karta, och en annan fil i omgången blir lager.
  await raden(page, 'Kolja_ensemble').getByRole('button', { name: /större/ }).click();
  const filerIKartan = vald(page).getByRole('region', { name: 'Filer i kartan' });
  await expect(filerIKartan.getByRole('listitem')).toHaveCount(3);
  await filerIKartan.getByRole('button', { name: 'Gör Kolja_ensemble_sd.tif till en egen karta' }).click();
  await expect(page.getByRole('table').locator('tbody tr')).toHaveCount(3);
  await expect(raden(page, 'Kolja_ensemble_binary')).toContainText('2 lager: Lämpligt område, Sannolikhet');
  await expect(raden(page, 'Kolja_ensemble_sd')).not.toContainText('lager');
  await vald(page).getByLabel('Lägg till en annan fil i omgången som lager').selectOption({ label: 'Kolja_ensemble_sd.tif' });
  await vald(page).getByRole('button', { name: 'Lägg till som lager' }).click();
  await expect(page.getByRole('table').locator('tbody tr')).toHaveCount(2);
  await expect(raden(page, 'Kolja_ensemble')).toContainText('3 lager: Lämpligt område, Sannolikhet, Osäkerhet');

  await expect(fot(page)).toContainText('2 klara');
  await fot(page).getByRole('button', { name: 'Publicera 2 kartor' }).click();
  await expect.poll(() => r!.fragor('PUT').length).toBe(2);
  const torsk = r!.fragor('PUT').map((f) => f.json.rad as Rad).find((x) => x.art === 'Torsk')!;
  expect(torsk).toMatchObject({ fil_klassad: null, fil_kontinuerlig: null, klasser: null, enhet: null });
  const lager = JSON.parse(torsk.lager!) as Record<string, unknown>[];
  expect(lager.map((l) => [l.id, l.namn, l.typ, l.fil, l.palett ?? null])).toEqual([
    ['binary', 'Lämpligt område', 'klassad', sokvag('Torsk_ensemble_binary_d0-6m.tif'), '#e66101'],
    ['sd', 'Osäkerhet', 'kontinuerlig', sokvag('Torsk_ensemble_sd.tif'), 'lila'],
    ['wmean', 'Sannolikhet', 'kontinuerlig', sokvag('Torsk_ensemble_wmean_d0-6m.tif'), 'skog'],
  ]);
  expect(lager[0]).toMatchObject({ klasser: '0=Inte lämpligt;1=Lämpligt', ofargade_klasser: '0' });
  expect(lager[1]).toMatchObject({ enhet: 'standardavvikelse' });
  expect(lager[2].enhet ?? null).toBeNull();
});

test('ett fel på en rad stoppar inte de andra', async ({ page }) => {
  const upptaget = `Det finns redan en karta med id:t ${ID(KOLJA)}.`;
  await oppna(page, {
    'PUT /api/kartor/:id': (f: Fraga) => (f.json.rad.id === ID(KOLJA) ? svar(409, { fel: upptaget }) : ekoSpara(f)),
    'POST /api/publicera': { jobb: 'p1' },
    ...jobbForlopp('p1', [
      {
        tillstand: 'klar', typ: 'publicera', andel: 1,
        resultat: [
          { id: ID(TORSK), status: 'publicerad', meddelande: '' },
          { id: ID(BLAVITLING), status: 'fel', meddelande: 'Rastret saknar koordinatsystem' },
        ],
      },
    ]),
  });
  await valjFiler(page, FYRA);
  await gemensamt(page);
  await fot(page).getByRole('button', { name: 'Publicera 3 kartor' }).click();

  const utfall = fot(page).getByRole('status').filter({ hasText: 'publicerad' });
  await expect(utfall).toContainText(
    '1 karta är publicerad. 1 karta är sparad som utkast. 1 karta är sparad men inte publicerad. 1 karta gick inte att spara.',
    { timeout: 10_000 },
  );
  await expect(utfall.getByRole('listitem')).toHaveText([
    `${TITEL(TORSK)}: publicerad`,
    `${TITEL(KOLJA)}: gick inte att spara: ${upptaget}`,
    `${TITEL(BLAVITLING)}: sparad, men inte publicerad: Rastret saknar koordinatsystem`,
    `${TITEL(LYRTORSK)}: sparad som utkast. Att rätta: Rastret saknar koordinatsystem`,
  ]);
  expect(r!.fragor('PUT')).toHaveLength(4);
  expect(r!.fragor('POST', '/api/publicera')[0].json).toEqual({ ids: [ID(TORSK), ID(BLAVITLING)] });

  // Ett jobb som redan pågår: raderna är sparade, men inget publiceras.
  r!.satt('POST /api/publicera', svar(409, { fel: 'Ett jobb pågår redan. Vänta tills det är klart.' }));
  r!.satt('PUT /api/kartor/:id', ekoSpara);
  await fot(page).getByRole('button', { name: 'Publicera 3 kartor' }).click();
  await expect(utfall.getByRole('listitem').first()).toHaveText(`${TITEL(TORSK)}: sparad, men inte publicerad: Ett jobb pågår redan. Vänta tills det är klart.`);
  // Den sparade raden har sin grund; Kolja sparas fortfarande som ny.
  const put = r!.fragor('PUT').slice(4);
  expect(put.map((f) => f.sokvag)).toEqual(FYRA.map((n) => `/api/kartor/${ID(n)}`));
  expect(put[0].json.grund.id).toBe(ID(TORSK));
  expect(put[1].json.grund).toBeNull();
});

test('att lämna vyn under Publicera lämnar jobbet till sidan', async ({ page }) => {
  let fragor = 0;
  await oppna(page, {
    'POST /api/publicera': { jobb: 'p2' },
    'GET /api/jobb/p2': () => {
      fragor++;
      if (fragor < 6) return { id: 'p2', typ: 'publicera', tillstand: 'pagar', andel: 0.3, meddelande: 'Publicerar', resultat: null };
      return klar('p2', 'publicera', [{ id: ID(TORSK), status: 'publicerad', meddelande: '' }, { id: ID(KOLJA), status: 'publicerad', meddelande: '' }]);
    },
  });
  await valjFiler(page, [TORSK, KOLJA]);
  await gemensamt(page);
  await fot(page).getByRole('button', { name: 'Publicera 2 kartor' }).click();
  await expect(fot(page).getByRole('progressbar', { name: 'Publicerar' })).toBeVisible();
  await page.getByRole('navigation', { name: 'Redigering' }).getByRole('link', { name: 'Kartor' }).click();
  await expect(page.getByRole('heading', { level: 1, name: 'Kartor' })).toBeVisible();

  const skal = page.getByRole('region', { name: 'Pågående arbete' });
  await expect(skal.getByRole('progressbar', { name: 'Publicerar' })).toBeVisible();
  await expect(skal).toContainText(`${ID(TORSK)}: publicerad`, { timeout: 10_000 });
  await expect(skal).toContainText(`${ID(KOLJA)}: publicerad`);
  expect(r!.fragor('POST', '/api/publicera')).toHaveLength(1);

  // Omgången är lämnad: nästa gång börjar en ny.
  await page.goto(r!.adress + '#/omgang');
  await expect(steg(page).nth(0)).toHaveAttribute('aria-current', 'step');
});

test('att lämna vyn medan kartorna sparas lämnar publiceringen till sidan', async ({ page }) => {
  let slapp!: () => void;
  const grind = new Promise<void>((ok) => (slapp = ok));
  await oppna(page, {
    'PUT /api/kartor/:id': async (f: Fraga) => {
      await grind;
      return ekoSpara(f);
    },
    'POST /api/publicera': { jobb: 'p3' },
    ...jobbForlopp('p3', [
      { tillstand: 'pagar', typ: 'publicera', andel: 0.5, meddelande: 'Publicerar' },
      { tillstand: 'klar', typ: 'publicera', andel: 1, resultat: [{ id: ID(TORSK), status: 'publicerad', meddelande: '' }] },
    ]),
  });
  await valjFiler(page, [TORSK]);
  await gemensamt(page);
  await fot(page).getByRole('button', { name: 'Publicera 1 karta' }).click();
  await expect(fot(page).getByRole('progressbar', { name: 'Sparar kartorna' })).toBeVisible();
  await page.getByRole('navigation', { name: 'Redigering' }).getByRole('link', { name: 'Kartor' }).click();
  await expect(page.getByRole('heading', { level: 1, name: 'Kartor' })).toBeVisible();
  slapp();

  // Sparningen blir klar, och sidans jobbrad följer publiceringen.
  const skal = page.getByRole('region', { name: 'Pågående arbete' });
  await expect(skal).toContainText(`${ID(TORSK)}: publicerad`, { timeout: 10_000 });
  expect(r!.fragor('PUT')).toHaveLength(1);
  expect(r!.fragor('POST', '/api/publicera')).toHaveLength(1);
  await page.goto(r!.adress + '#/omgang');
  await expect(steg(page).nth(0)).toHaveAttribute('aria-current', 'step');
});

test('att lämna vyn under Publicera behåller raderna som inte publiceras', async ({ page }) => {
  const upptaget = `Det finns redan en karta med id:t ${ID(KOLJA)}.`;
  let fragor = 0;
  await oppna(page, {
    'PUT /api/kartor/:id': (f: Fraga) => (f.json.rad.fil_klassad === sokvag(KOLJA) ? svar(409, { fel: upptaget }) : ekoSpara(f)),
    'POST /api/publicera': { jobb: 'p2' },
    'GET /api/jobb/p2': () => {
      fragor++;
      if (fragor < 6) return { id: 'p2', typ: 'publicera', tillstand: 'pagar', andel: 0.3, meddelande: 'Publicerar', resultat: null };
      return klar('p2', 'publicera', [{ id: ID(TORSK), status: 'publicerad', meddelande: '' }]);
    },
  });
  await valjFiler(page, [TORSK, KOLJA]);
  await gemensamt(page);
  await page.getByLabel(`Art för ${KOLJA}`).fill('Kolja (egen)');
  await fot(page).getByRole('button', { name: 'Publicera 2 kartor' }).click();
  await expect(fot(page).getByRole('progressbar', { name: 'Publicerar' })).toBeVisible();
  await page.getByRole('navigation', { name: 'Redigering' }).getByRole('link', { name: 'Kartor' }).click();
  const skal = page.getByRole('region', { name: 'Pågående arbete' });
  await expect(skal).toContainText(`${ID(TORSK)}: publicerad`, { timeout: 10_000 });

  // Raden som inte gick att spara finns kvar i omgången, med det man skrev och varför.
  await page.goto(r!.adress + '#/omgang');
  await expect(page.getByRole('heading', { level: 1, name: 'Ny omgång: 1 fil' })).toBeVisible();
  await expect(page.locator('tbody tr')).toHaveCount(1);
  await expect(page.getByLabel(`Art för ${KOLJA}`)).toHaveValue('Kolja (egen)');
  const utfall = fot(page).getByRole('status').filter({ hasText: 'gick inte att spara' });
  await expect(utfall.getByRole('listitem')).toHaveText([`${TITEL(KOLJA)}: gick inte att spara: ${upptaget}`]);
  await expect(page.locator('[inert] table')).toHaveCount(0);
});

test('Välj andra filer behåller raderna och frågar innan något försvinner', async ({ page }) => {
  await oppna(page);
  await valjFiler(page, [TORSK, KOLJA]);
  await gemensamt(page);
  await page.getByLabel(TORSK, { exact: true }).fill('Torsk min titel');
  const gem = () => page.getByRole('region', { name: /^Gemensamt för alla/ });
  const bladdra = async () => {
    await gem().getByRole('button', { name: 'Ändra' }).click();
    await page.getByRole('button', { name: 'Välj andra filer' }).click();
    return page.getByRole('dialog', { name: 'Välj de klassade filerna' });
  };

  // Bläddraren börjar i filernas mapp, med de valda filerna ikryssade.
  let dialog = await bladdra();
  await expect(dialog.getByRole('checkbox', { name: /^Torsk_vuxen/ })).toBeChecked();
  await expect(dialog.getByRole('checkbox', { name: /^Kolja_vuxen/ })).toBeChecked();
  await expect(dialog.getByRole('checkbox', { name: /^Blavitling/ })).not.toBeChecked();
  await dialog.getByRole('checkbox', { name: /^Blavitling/ }).check();
  await dialog.getByRole('button', { name: 'Välj 3 filer' }).click();
  await expect(page.getByRole('heading', { level: 1, name: 'Ny omgång: 3 filer' })).toBeVisible();
  await page.getByRole('button', { name: 'Fortsätt' }).click();
  await expect(page.getByLabel(TORSK, { exact: true })).toHaveValue('Torsk min titel');
  await expect(page.getByLabel(BLAVITLING, { exact: true })).toHaveValue(TITEL(BLAVITLING));
  expect(r!.fragor('POST', '/api/forslag').map((f) => f.json.filer)).toEqual([[sokvag(TORSK), sokvag(KOLJA)], [sokvag(BLAVITLING)]]);

  // Torsk har en egen titel: verktyget frågar innan raden tas bort.
  dialog = await bladdra();
  await dialog.getByRole('checkbox', { name: /^Torsk_vuxen/ }).uncheck();
  await dialog.getByRole('button', { name: 'Välj 2 filer' }).click();
  const fraga = page.getByRole('alertdialog', { name: 'Ta bort 1 karta ur omgången?' });
  await expect(fraga).toContainText(TORSK);
  expect(await granska(page)).toEqual([]);
  await fraga.getByRole('button', { name: 'Behåll omgången som den är' }).click();
  await expect(fraga).toHaveCount(0);
  await expect(page.getByRole('heading', { level: 1, name: 'Ny omgång: 3 filer' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Välj andra filer' })).toBeFocused();

  // Kolja har bara förslag och tas bort utan fråga; Torsk tas bort när man svarar ja.
  await page.getByRole('button', { name: 'Välj andra filer' }).click();
  dialog = page.getByRole('dialog', { name: 'Välj de klassade filerna' });
  await dialog.getByRole('checkbox', { name: /^Torsk_vuxen/ }).uncheck();
  await dialog.getByRole('checkbox', { name: /^Kolja_vuxen/ }).uncheck();
  await dialog.getByRole('button', { name: 'Välj 1 fil' }).click();
  await page.getByRole('alertdialog', { name: 'Ta bort 1 karta ur omgången?' }).getByRole('button', { name: 'Ta bort ur omgången' }).click();
  await expect(page.getByRole('heading', { level: 1, name: 'Ny omgång: 1 fil' })).toBeVisible();
  await page.getByRole('button', { name: 'Fortsätt' }).click();
  await expect(page.locator('tbody tr')).toHaveCount(1);
  await expect(page.getByLabel(BLAVITLING, { exact: true })).toBeVisible();
});

test('med datorns filfönster väljs filerna var som helst, och filer i andra mappar läggs till', async ({ page }) => {
  const server = '//slu.se/fiskkartor/NMK Trål';
  const lokalt = 'C:/Users/marten/Kartor';
  await oppna(page, {
    'GET /api/lage': lage({ mappdialog: true }),
    'POST /api/valj-filer': foljd(
      { filer: [`${server}/${TORSK}`, `${server}/${KOLJA}`], ovriga: ['notering.txt'] },
      { filer: [`${lokalt}/${GADDA}`], ovriga: [] },
      { filer: [], ovriga: [] },
    ),
  });
  await expect(page.getByText('Välj de klassade filerna för omgången, på din dator eller på servern.')).toBeVisible();
  await page.getByRole('button', { name: 'Välj filer', exact: true }).click();
  const ruta = page.getByRole('dialog', { name: 'Välj de klassade filerna' });
  await expect(ruta.getByRole('alert')).toHaveText('notering.txt hoppades över. Bara .tif- och .tiff-filer kan väljas.');
  await expect(page.getByRole('heading', { level: 1, name: 'Ny omgång: 2 filer' })).toBeVisible();
  await ruta.getByRole('button', { name: 'OK' }).click();
  await expect(ruta).toHaveCount(0);
  expect(r!.fragor('POST', '/api/valj-filer')[0].json).toEqual({ rubrik: 'Välj de klassade filerna', flera: true, start: null });

  // Lägg till filer behåller raderna och lägger de nya efter, och börjar i den första filens mapp.
  await page.getByRole('button', { name: 'Lägg till filer' }).click();
  await expect(page.getByRole('heading', { level: 1, name: 'Ny omgång: 3 filer' })).toBeVisible();
  await expect(page.locator('#h-steg2')).toBeFocused();
  expect(r!.fragor('POST', '/api/valj-filer')[1].json).toEqual({ rubrik: 'Lägg till klassade filer', flera: true, start: server });
  expect(r!.fragor('POST', '/api/forslag').map((f) => f.json.filer)).toEqual([[`${server}/${TORSK}`, `${server}/${KOLJA}`], [`${lokalt}/${GADDA}`]]);

  // Avbryter man filfönstret ändras inget, och fokus går tillbaka till knappen.
  await page.getByRole('button', { name: 'Lägg till filer' }).click();
  await expect(page.getByRole('button', { name: 'Lägg till filer' })).toBeFocused();
  await expect(page.getByRole('heading', { level: 1, name: 'Ny omgång: 3 filer' })).toBeVisible();
  await page.getByLabel('Citering').fill('Florin m fl 2025');
  await page.getByRole('button', { name: 'Fortsätt' }).click();
  await expect(page.locator('tbody tr')).toHaveCount(3);
  expect(r!.fragor('GET', '/api/filer')).toEqual([]);
});

test('de gemensamma klasserna får filernas värden, och ett värde utan namn stoppar Publicera', async ({ page }) => {
  const MED_NOLL: Filfakta = { ...FAKTA, varden: [0, 5, 10], min: 0 };
  await oppna(page, {}, undefined, (f) => (f.includes('Torsk') ? MED_NOLL : FAKTA));
  await valjFiler(page, [TORSK, KOLJA]);
  // Värdet 0 finns i en av filerna: det läggs till utan namn bland de gemensamma klasserna.
  const noll = page.getByLabel('Betydelse för värdet 0');
  await expect(noll).toHaveValue('');
  await expect(noll).toHaveAttribute('aria-invalid', 'true');
  await expect(noll).toHaveAccessibleDescription(/Skriv vad värdet 0 betyder/);
  await expect(page.getByLabel('Betydelse för värdet 5')).toHaveValue('Viktigt');
  await gemensamt(page);

  await expect(kontroll(page, TORSK)).toHaveText('Att rätta: Värdet 0 finns inte bland klasserna');
  await expect(kontroll(page, KOLJA)).toHaveText('Klar');
  const knapp = fot(page).getByRole('button', { name: 'Publicera 1 karta' });
  await expect(knapp).toBeDisabled();
  await expect(knapp).toHaveAccessibleDescription('Skriv vad värdet 0 betyder under Gemensamt för alla innan kartorna publiceras.');
  const gem = page.getByRole('region', { name: 'Gemensamt för alla 2 kartor' });
  await expect(gem).toContainText('Värdet 0 saknar namn');

  // Ett namn för 0 gäller alla kartor.
  await gem.getByRole('button', { name: 'Ändra' }).click();
  await noll.fill('Ej viktigt område');
  await page.getByRole('button', { name: 'Fortsätt' }).click();
  await expect(kontroll(page, TORSK)).toHaveText('Klar');
  await expect(fot(page).getByRole('button', { name: 'Publicera 2 kartor' })).toBeEnabled();
  await expect.poll(() => r!.fragor('POST', '/api/kontrollera').filter((f) => f.json.rad.klasser === '0=Ej viktigt område;5=Viktigt;10=Mycket viktigt').length).toBe(2);
});

test('klasserna kommer bara från filernas värden: 5 och 10 följer inte med när filerna har andra värden', async ({ page }) => {
  // Andra kartor i samma mapp har 5 och 10, men filerna i omgången har 0, 1 och 2.
  const TRE: Filfakta = { ...FAKTA, varden: [0, 1, 2], min: 0, max: 2 };
  await oppna(page, {}, undefined, () => TRE);
  await valjFiler(page, [TORSK, KOLJA]);
  for (const v of [0, 1, 2]) await expect(page.getByLabel(`Betydelse för värdet ${v}`)).toHaveValue('');
  await expect(page.getByLabel('Betydelse för värdet 5')).toHaveCount(0);
  await expect(page.getByLabel('Betydelse för värdet 10')).toHaveCount(0);
  await page.getByLabel('Betydelse för värdet 0').fill('Ej lämpligt');
  await page.getByLabel('Betydelse för värdet 1').fill('Lämpligt');
  await page.getByLabel('Betydelse för värdet 2').fill('Mycket lämpligt');
  await gemensamt(page);
  await expect(kontroll(page, TORSK)).toHaveText('Klar');
  await expect.poll(() => r!.fragor('POST', '/api/kontrollera').filter((f) => f.json.rad.klasser === '0=Ej lämpligt;1=Lämpligt;2=Mycket lämpligt').length).toBe(2);
});

test('miniatyrerna dyker upp en i taget medan jobbet pågår', async ({ page }) => {
  let klara = 0;
  const filer = [TORSK, KOLJA, LYRTORSK];
  // Som jobbet miniatyrer: bara de miniatyrer som är klara, med null för en som inte gick att göra.
  const res = (n: number) => Object.fromEntries(filer.slice(0, n).map((f) => [sokvag(f), f === LYRTORSK ? null : MINI(FYRA.indexOf(f))]));
  await oppna(page, {
    'GET /api/jobb/mini': () =>
      klara < 3
        ? { id: 'mini', typ: 'miniatyrer', tillstand: 'pagar', andel: klara / 3, meddelande: `${klara} av 3 miniatyrer är klara`, resultat: klara ? res(klara) : null }
        : klar('mini', 'miniatyrer', res(3)),
  });
  await valjFiler(page, filer);
  await gemensamt(page);
  await expect(raden(page, TORSK)).toContainText('Skapas …');
  await expect(raden(page, KOLJA)).toContainText('Skapas …');
  await expect(page.getByRole('progressbar', { name: 'Gör miniatyrerna' })).toBeVisible();

  klara = 1;
  await expect(raden(page, TORSK).locator('img')).toHaveAttribute('src', MINI(0));
  await expect(raden(page, KOLJA)).toContainText('Skapas …');
  klara = 2;
  await expect(raden(page, KOLJA).locator('img')).toHaveAttribute('src', MINI(1));
  await expect(raden(page, LYRTORSK)).toContainText('Skapas …');
  await expect(page.getByRole('progressbar', { name: 'Gör miniatyrerna' })).toBeVisible();
  klara = 3;
  await expect(raden(page, LYRTORSK)).toContainText('Ingen bild');
  await expect(raden(page, LYRTORSK)).not.toContainText('Skapas');
  await expect(page.getByRole('progressbar', { name: 'Gör miniatyrerna' })).toHaveCount(0);
  expect(r!.fragor('POST', '/api/miniatyrer')).toHaveLength(1);
});

test('omgången finns kvar när man går till Arter och tillbaka', async ({ page }) => {
  await oppna(page);
  await valjFiler(page, FYRA);
  await gemensamt(page);
  await page.getByLabel(TORSK, { exact: true }).fill('Torsk min titel');
  await expect(raden(page, TORSK).locator('img')).toHaveAttribute('src', MINI(0), { timeout: 10_000 });
  await kontroll(page, BLAVITLING).getByRole('link', { name: 'Lägg till' }).click();
  await expect(page.getByRole('heading', { level: 1, name: 'Arter' })).toBeVisible();
  await page.goBack();
  await expect(page.getByLabel(TORSK, { exact: true })).toHaveValue('Torsk min titel');
  await expect(raden(page, TORSK).locator('img')).toHaveAttribute('src', MINI(0));
  await expect(steg(page).nth(2)).toHaveAttribute('aria-current', 'step');
  // Inget görs om: förslagen, miniatyrerna och filerna är redan lästa.
  expect(r!.fragor('POST', '/api/forslag')).toHaveLength(1);
  expect(r!.fragor('POST', '/api/miniatyrer')).toHaveLength(1);
  expect(r!.fragor('POST', '/api/filfakta')).toHaveLength(4);
});

test('femtio filer: ett jobb för miniatyrerna och få anrop samtidigt', async ({ page }) => {
  const filer = Array.from({ length: 60 }, (_, i) => `Torsk_vuxen_${String(i).padStart(2, '0')}.tif`);
  let faktaNu = 0;
  let faktaMest = 0;
  let kontrollNu = 0;
  let kontrollMest = 0;
  const vila = (ms: number) => new Promise((ok) => setTimeout(ok, ms));
  const faktajobb = new Set<string>();
  await oppna(
    page,
    {
      'POST /api/forslag': (f: Fraga) => ({
        forslag: (f.json.filer as string[]).map((x) => ({ ...forslag(x), titel: `Torsk vuxen ${x.slice(-6, -4)}`, id: null, kontinuerlig: [] })),
      }),
      'POST /api/filfakta': (f: Fraga) => {
        faktaNu++;
        faktaMest = Math.max(faktaMest, faktaNu);
        const id = `fakta-${faktajobb.size}`;
        faktajobb.add(id);
        return { jobb: id };
      },
      'GET /api/jobb/:id': async (f: Fraga) => {
        const id = f.sokvag.split('/').pop()!;
        await vila(60);
        faktaNu--;
        return klar(id, 'filfakta', FAKTA);
      },
      'POST /api/kontrollera': async (f: Fraga) => {
        kontrollNu++;
        kontrollMest = Math.max(kontrollMest, kontrollNu);
        await vila(30);
        kontrollNu--;
        return kontrollera(f);
      },
    },
    filer,
  );
  await valjFiler(page);
  await expect(page.getByRole('heading', { level: 1, name: 'Ny omgång: 60 filer' })).toBeVisible();
  await gemensamt(page);
  await expect(page.locator('tbody tr')).toHaveCount(60);
  await expect(fot(page)).toContainText('60 klara', { timeout: 60_000 });
  expect(r!.fragor('POST', '/api/miniatyrer')).toHaveLength(1);
  expect(r!.fragor('POST', '/api/miniatyrer')[0].json.filer).toHaveLength(60);
  expect(r!.fragor('POST', '/api/forslag')).toHaveLength(1);
  expect(r!.fragor('POST', '/api/filfakta')).toHaveLength(60);
  expect(faktaMest).toBeLessThanOrEqual(3);
  expect(kontrollMest).toBeLessThanOrEqual(4);
  expect(r!.fragor('POST', '/api/kontrollera').length).toBeLessThan(80);

  // Att skriva på en rad kontrollerar bara den raden igen.
  const fore = r!.fragor('POST', '/api/kontrollera').length;
  const namn = filer[30];
  await page.getByLabel(namn, { exact: true }).fill('Torsk vuxen trettio');
  await expect(page.getByLabel(namn, { exact: true })).toHaveValue('Torsk vuxen trettio');
  await expect.poll(() => r!.fragor('POST', '/api/kontrollera').some((f) => f.json.rad.titel === 'Torsk vuxen trettio')).toBe(true);
  await page.waitForTimeout(500);
  expect(r!.fragor('POST', '/api/kontrollera').length - fore).toBe(1);
  await expect(fot(page).getByRole('button', { name: 'Publicera 60 kartor' })).toBeEnabled();
});

test('axe utan anmärkningar', async ({ page }) => {
  await oppna(page, {
    'POST /api/excel': { rader: [rad({ fil_klassad: `${MAPP}/Finns_inte.tif` }), rad({ fil_klassad: sokvag(TORSK), citering: 'Tabell 2025' })] },
    'POST /api/publicera': { jobb: 'p1' },
    ...jobbForlopp('p1', [{ tillstand: 'klar', typ: 'publicera', resultat: [ID(TORSK), ID(KOLJA), ID(BLAVITLING)].map((id) => ({ id, status: 'publicerad', meddelande: '' })) }]),
  });
  expect(await granska(page)).toEqual([]);
  await page.getByRole('button', { name: 'Välj filer', exact: true }).click();
  await page.getByRole('dialog').getByRole('button', { name: MAPP, exact: true }).click();
  await expect(page.getByRole('dialog').getByRole('checkbox')).toHaveCount(5);
  expect(await granska(page)).toEqual([]);
  await page.keyboard.press('Escape');
  await valjFiler(page, FYRA);
  await page.locator('summary', { hasText: 'Fler uppgifter' }).click();
  expect(await granska(page)).toEqual([]);
  await gemensamt(page);
  expect(await granska(page)).toEqual([]);
  await expect(kontroll(page, LYRTORSK)).toHaveText('Att rätta: Rastret saknar koordinatsystem');
  await raden(page, KOLJA).getByRole('button', { name: `Visa ${KOLJA} större` }).click();
  await vantaKarta(page);
  const val = page.waitForEvent('filechooser');
  await page.getByRole('button', { name: 'Fyll i från Excel' }).click();
  await (await val).setFiles({ name: 'omgang.xlsx', mimeType: XLSX, buffer: Buffer.from('PK') });
  await expect(page.getByRole('status').filter({ hasText: 'Tabellen' })).toContainText('Tabellen fyllde i uppgifter för 1 karta.');
  expect(await granska(page)).toEqual([]);
  await fot(page).getByRole('button', { name: 'Publicera 3 kartor' }).click();
  await expect(fot(page).getByRole('status').filter({ hasText: 'publicerade' })).toBeVisible({ timeout: 10_000 });
  expect(await granska(page)).toEqual([]);
});
