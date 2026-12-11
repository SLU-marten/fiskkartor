// Ny karta och ändra en karta: filbläddraren, förhandsvisningen i portalens karta (riktiga COG-filer med
// Range ur en fixturmapp), faktarutan, förslagen, formuläret, översikten, Spara utkast och Publicera.
import { expect, test, type Page } from '@playwright/test';
import { copyFile, mkdir, mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { KATALOG_KOLUMNER, type Filfakta, type Forslag, type KartRad, type Rad, type Status } from '../../src/redigera/api';
import type { Karta } from '../../src/lib/katalog';
import { cartoTom, vantaKarta } from '../hjalp';
import { foljd, granska, jobbForlopp, lage, startaRedigering, svar, type Fraga, type Redigering, type Svar } from './hjalp';

const FIXTURER = resolve(dirname(fileURLToPath(import.meta.url)), '../fixtures');

// Förhandsvisningarna som "servern" har gjort: <16 hex>/<fil>, som i cachen.
const KLASSAD = 'aaaaaaaaaaaaaaaa';
const KLASSAD_3035 = 'bbbbbbbbbbbbbbbb';
const KONTINUERLIG = 'cccccccccccccccc';
let mapp = '';
test.beforeAll(async () => {
  mapp = await mkdtemp(join(tmpdir(), 'forhandsvisning-'));
  const lagg = async (nyckel: string, fil: string, kalla: string) => {
    await mkdir(join(mapp, nyckel), { recursive: true });
    await copyFile(join(FIXTURER, kalla), join(mapp, nyckel, fil));
  };
  await lagg(KLASSAD, 'visning.tif', 'test_klassad.tif');
  await lagg(KLASSAD_3035, 'visning_3006.tif', 'test_klassad.tif');
  await lagg(KONTINUERLIG, 'radata.tif', 'test_kontinuerlig.tif');
  // Den publicerade kartan i dataträdet, som servern serverar under /data/.
  await lagg('data/kartor/nmk/torsk-uppvaxt-ostkusten-2021/v1', 'visning.tif', 'test_klassad.tif');
});
test.afterAll(async () => {
  await rm(mapp, { recursive: true, force: true });
});

let r: Redigering | undefined;
test.afterEach(async () => {
  await r?.stang();
  r = undefined;
});

const FIL = 'NMK Yngel/Torsk_uppvaxt_ostkusten_2025.tif';
const KONT = 'rst/NMK Yngel/Torsk_uppvaxt_ostkusten_2025.tif';
// Ett NFD-namn, som en fil från macOS: gränssnittet ska skicka tillbaka exakt det servern listade.
const GADDA_NFD = 'Ga\u0308dda uppva\u0308xt.tif';
const GADDA = `NMK Trål/${GADDA_NFD}`;
const ID = 'torsk-uppvaxt-ostkusten-2025';

function rad(delar: Partial<Rad>): Rad {
  const r = Object.fromEntries(KATALOG_KOLUMNER.map((k) => [k, null])) as Rad;
  return Object.assign(r, delar);
}
const kartrad = (r: Rad, status: Status = 'publicerad', version: number | null = 1): KartRad => ({ rad: r, status, fel: [], version });

const ANDRA = [
  kartrad(
    rad({
      id: 'abborre-uppvaxt-ostkusten-2021', titel: 'Abborre uppväxt ostkusten', projekt: 'NMK', kalla: 'Nationell marin kartering (Yngel)',
      citering: 'Erlandsson m fl 2021', ar: '2021', licens: 'CC BY 4.0', kontakt: 'SLU-Aqua-fiskkartor@slu.se', sprak: 'sv', visas: 'ja',
      fil_klassad: 'NMK Yngel/Abborre_uppvaxt_ostkusten_2021.tif', farg: 'YlGnBu', art: 'Abborre', livsstadium: 'Uppväxt',
    }),
  ),
  kartrad(
    rad({
      id: 'torsk-vuxen-vastkusten-2024', titel: 'Torsk vuxen västkusten', projekt: 'NMK', kalla: 'Nationell marin kartering (Trål)',
      citering: 'Erlandsson m fl 2024', ar: '2024', licens: 'CC BY 4.0', kontakt: 'SLU-Aqua-fiskkartor@slu.se', sprak: 'sv', visas: 'ja',
      fil_klassad: 'NMK Trål/Torsk_vuxen.tif', farg: 'YlGnBu', art: 'Torsk', vetenskapligt_namn: 'Gadus morhua', livsstadium: 'Vuxen',
      rodlista: 'VU', simblasa: 'Ja', livsmiljo: 'Demersal (bottennära)',
    }),
  ),
];

const FAKTA: Filfakta = {
  epsg: 3006, crs: 'SWEREF99 TM', upplosning: 25, bredd: 200, hojd: 200, varden: [5, 10], min: 5, max: 10, nodata: 255,
  bytes: 38_000_000, webbBytes: 7_000_000,
  kontroll: [
    { typ: 'ok', text: 'Koordinatsystemet är SWEREF99 TM (EPSG:3006)' },
    { typ: 'ok', text: 'Tomma celler har nodata-värdet 255' },
    { typ: 'ok', text: 'Värdena är 5, 10' },
  ],
};
const FAKTA_3035: Filfakta = {
  ...FAKTA, epsg: 3035, crs: 'ETRS89-extended / LAEA Europe', bytes: 2_000_000, webbBytes: 500_000,
  kontroll: [{ typ: 'ok', text: 'Koordinatsystemet är ETRS89-extended / LAEA Europe (EPSG:3035)' }],
};
const FAKTA_KONT: Filfakta = {
  ...FAKTA, varden: null, min: 0, max: 1000, nodata: 65535, bytes: 60_000_000, webbBytes: 12_000_000,
  kontroll: [{ typ: 'ok', text: 'Värdena går från 0 till 1000' }],
};

const forslag = (fil: string): Forslag =>
  fil === GADDA
    ? { fil, titel: 'Gädda uppväxt', id: 'gadda-uppvaxt', art: 'Gädda', artKand: true, livsstadium: 'Uppväxt', omrade: null, ar: null, kontinuerlig: [] }
    : { fil, titel: 'Torsk uppväxt ostkusten', id: ID, art: 'Torsk', artKand: true, livsstadium: 'Uppväxt', omrade: 'ostkusten', ar: 2025, kontinuerlig: [KONT] };

const KRAVDA = ['id', 'titel', 'projekt', 'kalla', 'citering', 'ar', 'licens', 'kontakt', 'sprak', 'farg'] as const;
// Som validera_rad(): "<id>: <kolumn> saknas".
function kontrollera(f: Fraga) {
  const r = f.json.rad as Rad;
  const id = r.id ?? '(rad utan id)';
  const fel = KRAVDA.filter((k) => !r[k]).map((k) => `${id}: ${k} saknas`);
  if (!r.fil_klassad) fel.push(`${id}: fil_klassad saknas`);
  return { fel };
}

const jobbFor = (fil: string, delar: string) => `${delar}-${fil === KONT ? 'kont' : fil === GADDA ? 'gadda' : 'torsk'}`;
const visning = (nyckel: string, fil: string) => ({ url: `/forhandsvisning/${nyckel}/`, fil, epsg: 3006, hash: nyckel });

const API: Svar = {
  'GET /api/kartor': { kartor: ANDRA, jobb: null },
  'GET /api/filer': { mappar: ['NMK Trål', 'NMK Yngel'], filer: [] },
  'GET /api/filer?mapp=NMK Yngel': {
    mappar: [],
    filer: [
      { namn: 'Abborre_uppvaxt_ostkusten_2021.tif', bytes: 1_000_000 },
      { namn: 'Torsk_uppvaxt_ostkusten_2025.tif', bytes: 38_000_000 },
    ],
  },
  'GET /api/filer?mapp=NMK Trål': { mappar: [], filer: [{ namn: GADDA_NFD, bytes: 2_000_000 }] },
  'POST /api/forslag': (f: Fraga) => ({ forslag: (f.json.filer as string[]).map(forslag) }),
  'POST /api/kontrollera': kontrollera,
  'POST /api/filfakta': (f: Fraga) => ({ jobb: jobbFor(f.json.fil, 'fakta') }),
  ...jobbForlopp('fakta-torsk', [{ tillstand: 'pagar', typ: 'filfakta', andel: 0.1 }, { tillstand: 'klar', typ: 'filfakta', andel: 1, resultat: FAKTA }]),
  ...jobbForlopp('fakta-gadda', [{ tillstand: 'klar', typ: 'filfakta', andel: 1, resultat: FAKTA_3035 }]),
  ...jobbForlopp('fakta-kont', [{ tillstand: 'klar', typ: 'filfakta', andel: 1, resultat: FAKTA_KONT }]),
  'POST /api/forhandsvisning': (f: Fraga) => ({ jobb: jobbFor(f.json.fil, 'visning') }),
  ...jobbForlopp('visning-torsk', [
    { tillstand: 'pagar', typ: 'forhandsvisning', andel: 0.2, meddelande: 'Gör förhandsvisningen' },
    { tillstand: 'klar', typ: 'forhandsvisning', andel: 1, resultat: visning(KLASSAD, 'visning.tif') },
  ]),
  ...jobbForlopp('visning-gadda', [{ tillstand: 'klar', typ: 'forhandsvisning', andel: 1, resultat: visning(KLASSAD_3035, 'visning_3006.tif') }]),
  ...jobbForlopp('visning-kont', [{ tillstand: 'klar', typ: 'forhandsvisning', andel: 1, resultat: visning(KONTINUERLIG, 'radata.tif') }]),
};

async function oppna(page: Page, hash = '#/ny', extra: Svar = {}) {
  const rutor = await cartoTom(page);
  r = await startaRedigering(page, { ...API, ...extra }, { forhandsvisning: mapp });
  await page.goto(r.adress + hash);
  return rutor;
}

/** Väljer en fil i filbläddraren: mapparna i tur och ordning, sedan filen. */
async function valjFil(page: Page, knapp: string, mappar: string[], fil: string | RegExp) {
  await page.getByRole('button', { name: knapp, exact: true }).click();
  const dialog = page.getByRole('dialog');
  await expect(dialog).toBeVisible();
  for (const m of mappar) {
    if (m === '..') await dialog.getByRole('button', { name: 'Upp en nivå' }).click();
    else await dialog.getByRole('button', { name: m, exact: true }).click();
  }
  await dialog.getByRole('button', { name: fil }).click();
  await expect(dialog).toHaveCount(0);
}

const filen = (page: Page) => page.getByRole('region', { name: 'Filen' });
const oversikt = (page: Page) => page.getByRole('complementary', { name: 'Översikt' });
/** Värdet för en rad i översikten. */
const iOversikt = (page: Page, etikett: string) =>
  oversikt(page).locator('dl > div').filter({ has: page.locator('dt', { hasText: new RegExp(`^${etikett}$`) }) }).locator('dd');

test('välj en fil visar förhandsvisning, fakta och kontroll', async ({ page }) => {
  const rutor = await oppna(page);
  await expect(page.getByRole('heading', { level: 1, name: 'Ny karta' })).toBeVisible();
  await expect(filen(page)).toContainText('Ingen fil är vald');

  await valjFil(page, 'Välj fil', ['NMK Yngel'], /^Torsk_uppvaxt_ostkusten_2025\.tif/);
  await expect(filen(page)).toContainText('Torsk_uppvaxt_ostkusten_2025.tif');
  await expect(filen(page)).toContainText('38 MB');

  // Faktarutan och kontrollen.
  const fakta = filen(page);
  // Två faktarutor: den klassade filen och den föreslagna kontinuerliga. Den första är den klassade.
  await expect(fakta.getByText('SWEREF 99 TM (EPSG:3006)', { exact: true }).first()).toBeVisible();
  await expect(fakta).toContainText('25 m');
  await expect(fakta).toContainText('200 × 200 celler');
  await expect(fakta).toContainText('5 och 10');
  await expect(fakta).toContainText('255');
  await expect(fakta).toContainText('cirka 7 MB');
  await expect(fakta.getByRole('listitem').filter({ hasText: 'Koordinatsystemet är SWEREF99 TM (EPSG:3006)' })).toBeVisible();
  await expect(fakta.getByRole('listitem').filter({ hasText: 'Alla värden finns bland klasserna' })).toBeVisible();
  expect(r!.fragor('POST', '/api/filfakta')[0].json).toEqual({ fil: FIL });

  // Förhandsvisningen: portalens karta läser COG-filen med Range, utan CARTO-nyckel.
  await vantaKarta(page);
  const filfragor = r!.fragor('GET', `/forhandsvisning/${KLASSAD}/visning.tif`);
  expect(filfragor.length).toBeGreaterThan(0);
  expect(filfragor.some((f) => !!f.huvuden.range)).toBe(true);
  const visningar = r!.fragor('POST', '/api/forhandsvisning');
  expect(visningar).toHaveLength(1);
  expect(visningar[0].json).toEqual({ fil: FIL, roll: 'klassad', klasser: '5=Viktigt;10=Mycket viktigt', ofargadeKlasser: null, skalaKalla: null });
  // Bakgrunden är OpenStreetMap: CARTO ger rutor med "API key required" utan portalens nyckel.
  expect(rutor.length).toBeGreaterThan(0);
  expect(rutor.filter((u) => !u.startsWith('https://tile.openstreetmap.org/'))).toEqual([]);
  await expect(page.getByTestId('legend')).toContainText('Viktigt');
  await expect(page.getByTestId('legend')).toContainText('Mycket viktigt');

  // Färgen ändras i kartan direkt: en ofärgad klass försvinner ur teckenförklaringen.
  await page.getByRole('checkbox', { name: 'Värdet 5 utan färg' }).check();
  await expect(page.getByTestId('legend').getByRole('listitem')).toHaveCount(1);
  await expect(page.getByTestId('legend').getByRole('listitem')).toHaveText('Mycket viktigt');
  expect(r!.omatchade).toEqual([]);
});

test('byte av fil visar den nya filen', async ({ page }) => {
  await oppna(page);
  await valjFil(page, 'Välj fil', ['NMK Yngel'], /^Torsk_uppvaxt_ostkusten_2025\.tif/);
  await vantaKarta(page);
  await page.evaluate(() => ((window as any).__forra = (window as any).__karta));
  await expect(page.getByLabel('Titel')).toHaveValue('Torsk uppväxt ostkusten');

  // Bläddraren börjar i den valda filens mapp. Svenska tecken, mellanslag och NFD-namn skickas oförändrade.
  // Namnet visas i NFC men skickas tillbaka som servern listade det.
  await valjFil(page, 'Byt fil', ['..', 'NMK Trål'], /^Gädda uppväxt\.tif/);
  expect(r!.fragor('GET', '/api/filer').map((f) => f.fraga.mapp ?? '')).toEqual(['', 'NMK Yngel', 'NMK Yngel', '', 'NMK Trål']);
  expect(r!.fragor('POST', '/api/filfakta').at(-1)!.json).toEqual({ fil: GADDA });
  expect(r!.fragor('POST', '/api/forslag').at(-1)!.json).toEqual({ filer: [GADDA] });

  await expect(filen(page).getByText('ETRS89-extended / LAEA Europe (EPSG:3035)', { exact: true })).toBeVisible();
  await expect.poll(() => r!.fragor('GET', `/forhandsvisning/${KLASSAD_3035}/visning_3006.tif`).length).toBeGreaterThan(0);
  expect(r!.fragor('POST', '/api/forhandsvisning').at(-1)!.json.fil).toBe(GADDA);
  await expect.poll(() => page.evaluate(() => !!(window as any).__karta && (window as any).__karta !== (window as any).__forra)).toBe(true);
  // Den nya kartan har läst filen och ritat den (rendercomplete räknas bara när källan är klar).
  await vantaKarta(page);
  // Förslagen från förra filen ersätts; det som användaren skrivit står kvar.
  await expect(page.getByLabel('Titel')).toHaveValue('Gädda uppväxt');
});

test('förslag fylls i från filnamnet och märks som förslag', async ({ page }) => {
  await oppna(page);
  await valjFil(page, 'Välj fil', ['NMK Yngel'], /^Torsk_uppvaxt_ostkusten_2025\.tif/);
  expect(r!.fragor('POST', '/api/forslag')[0].json).toEqual({ filer: [FIL] });

  const titel = page.getByLabel('Titel', { exact: true });
  await expect(titel).toHaveValue('Torsk uppväxt ostkusten');
  await expect(titel).toHaveAccessibleDescription(/Förslag ur filnamnet/);
  await expect(page.getByLabel('Id', { exact: true })).toHaveValue(ID);
  await expect(page.getByLabel('Art', { exact: true })).toHaveValue('Torsk');
  await expect(page.getByLabel('Art', { exact: true })).toHaveAccessibleDescription(/Förslag ur filnamnet/);
  await expect(page.getByLabel('Art', { exact: true })).toHaveAccessibleDescription(/Finns i 1 karta/);
  await expect(page.getByLabel('Livsstadium')).toHaveValue('Uppväxt');
  await expect(page.getByLabel('År', { exact: true })).toHaveValue('2025');
  // Från andra kartor: samma mapp ger projekt och källa, samma art ger vetenskapligt namn.
  await expect(page.getByLabel('Projekt')).toHaveValue('NMK');
  await expect(page.getByLabel('Källa', { exact: true })).toHaveValue('Nationell marin kartering (Yngel)');
  await expect(page.getByLabel('Källa', { exact: true })).toHaveAccessibleDescription(/Förslag från andra kartor/);
  await expect(page.getByLabel('Vetenskapligt namn')).toHaveValue('Gadus morhua');
  await expect(page.getByLabel('Licens')).toHaveValue('CC BY 4.0');
  // Klasserna ur filens värden.
  await expect(page.getByLabel('Betydelse för värdet 5')).toHaveValue('Viktigt');
  await expect(page.getByLabel('Betydelse för värdet 10')).toHaveValue('Mycket viktigt');
  await expect(page.getByText('Fält med förslag är ifyllda från filnamnet och från andra kartor över samma art.')).toBeVisible();

  // Ändrar man ett förslag är det inte längre ett förslag. Id:t följer titeln så länge det är ett förslag.
  await titel.fill('Torsk uppväxt ostkusten norr');
  await expect(titel).not.toHaveAccessibleDescription(/Förslag/);
  await expect(page.getByLabel('Id', { exact: true })).toHaveValue('torsk-uppvaxt-ostkusten-norr-2025');
  await page.getByLabel('Id', { exact: true }).fill('torsk-norr');
  await titel.fill('Torsk uppväxt');
  await expect(page.getByLabel('Id', { exact: true })).toHaveValue('torsk-norr');
});

test('den kontinuerliga filen föreslås', async ({ page }) => {
  await oppna(page);
  await valjFil(page, 'Välj fil', ['NMK Yngel'], /^Torsk_uppvaxt_ostkusten_2025\.tif/);
  const kont = page.getByLabel('Kontinuerlig fil', { exact: true });
  await expect(kont).toHaveValue(KONT);
  await expect(kont).toHaveAccessibleDescription(/Förslag/);
  await expect(filen(page).getByRole('heading', { name: 'Om den kontinuerliga filen' })).toBeVisible();
  await expect(filen(page)).toContainText('0 till 1000');
  expect(r!.fragor('POST', '/api/filfakta').map((f) => f.json.fil)).toEqual([FIL, KONT]);
  await vantaKarta(page);

  // Förhandsvisningen växlar till den kontinuerliga filen, med formulärets skala.
  await page.getByLabel('Skala i källfilen').selectOption('1000');
  await page.evaluate(() => ((window as any).__forra = (window as any).__karta));
  await page.getByRole('radio', { name: 'Kontinuerlig' }).check();
  await expect.poll(() => r!.fragor('POST', '/api/forhandsvisning').length).toBe(2);
  expect(r!.fragor('POST', '/api/forhandsvisning')[1].json).toEqual({
    fil: KONT, roll: 'kontinuerlig', klasser: '5=Viktigt;10=Mycket viktigt', ofargadeKlasser: null, skalaKalla: '1000',
  });
  await expect.poll(() => r!.fragor('GET', `/forhandsvisning/${KONTINUERLIG}/radata.tif`).length).toBeGreaterThan(0);
  await expect.poll(() => page.evaluate(() => !!(window as any).__karta && (window as any).__karta !== (window as any).__forra)).toBe(true);
  await vantaKarta(page);
  await expect(page.getByTestId('legend')).toContainText('Sannolikhet');

  // Tillbaka till den klassade: förhandsvisningen finns redan och görs inte om.
  await page.getByRole('radio', { name: 'Klassad' }).check();
  await expect(page.getByTestId('legend')).toContainText('Mycket viktigt');
  expect(r!.fragor('POST', '/api/forhandsvisning')).toHaveLength(2);

  // Ta bort den kontinuerliga filen.
  await page.getByRole('button', { name: 'Ta bort den kontinuerliga filen' }).click();
  await expect(kont).toHaveValue('');
  await expect(page.getByRole('radio', { name: 'Kontinuerlig' })).toHaveCount(0);
});

test('översikten visar alla uppgifter och det som saknas i rött', async ({ page }) => {
  await oppna(page);
  await valjFil(page, 'Välj fil', ['NMK Yngel'], /^Torsk_uppvaxt_ostkusten_2025\.tif/);
  const publicera = page.getByRole('button', { name: 'Publicera', exact: true });

  await expect(iOversikt(page, 'Titel')).toHaveText('Torsk uppväxt ostkusten');
  await expect(iOversikt(page, 'Id')).toHaveText(ID);
  await expect(iOversikt(page, 'Art')).toHaveText('Torsk, uppväxt');
  await expect(iOversikt(page, 'Projekt')).toHaveText('NMK');
  await expect(iOversikt(page, 'Källa')).toHaveText('Nationell marin kartering (Yngel)');
  await expect(iOversikt(page, 'År')).toHaveText('2025');
  await expect(iOversikt(page, 'Licens')).toHaveText('CC BY 4.0');
  await expect(iOversikt(page, 'Kontakt')).toHaveText('SLU-Aqua-fiskkartor@slu.se');
  await expect(iOversikt(page, 'Klasser')).toHaveText('Viktigt (5), Mycket viktigt (10)');
  await expect(iOversikt(page, 'Koordinatsystem')).toHaveText('SWEREF 99 TM');
  await expect(iOversikt(page, 'Visas')).toHaveText('Ja');
  await expect(iOversikt(page, 'Kontinuerlig fil')).toHaveText(KONT);
  // Artkortet som det ser ut på webbplatsen.
  await expect(oversikt(page)).toContainText('Gadus morhua');

  // Det som saknas står i rött, och Publicera går inte att trycka på.
  await expect(iOversikt(page, 'Citering')).toHaveText('Saknas');
  await expect(iOversikt(page, 'Citering')).toHaveCSS('color', 'rgb(168, 8, 51)');
  const summering = oversikt(page).getByRole('status').filter({ hasText: 'att rätta' });
  await expect(summering).toContainText('1 sak att rätta innan kartan kan publiceras');
  await expect(publicera).toBeDisabled();
  const citering = page.getByLabel('Citering');
  await expect(citering).toHaveAttribute('aria-invalid', 'true');
  await expect(citering).toHaveAccessibleDescription(/Citering saknas/);
  await summering.getByRole('link', { name: 'Citering saknas' }).click();
  await expect(citering).toBeFocused();

  // Ett fält i Fler uppgifter som saknas: länken fäller ut gruppen.
  const fler = page.locator('summary', { hasText: 'Fler uppgifter' });
  await fler.click();
  await page.getByLabel('Färgskala').selectOption('');
  await fler.click();
  await expect(page.getByLabel('Färgskala')).toBeHidden();
  await expect(summering).toContainText('2 saker att rätta');
  await summering.getByRole('link', { name: 'Färgskala saknas' }).click();
  await expect(page.getByLabel('Färgskala')).toBeFocused();
  await page.getByLabel('Färgskala').selectOption('skog');

  await citering.fill('Florin m fl 2025');
  await expect(publicera).toBeEnabled();
  await expect(iOversikt(page, 'Citering')).toHaveText('Florin m fl 2025');
  await expect(citering).not.toHaveAttribute('aria-invalid', 'true');
  await expect(oversikt(page).getByRole('status').filter({ hasText: 'Allt är ifyllt' })).toBeVisible();
});

test('klasserna föreslås ur filens värden, och en klass utan namn måste rättas', async ({ page }) => {
  const MED_NOLL: Filfakta = { ...FAKTA, varden: [0, 5, 10], min: 0 };
  await oppna(page, '#/ny', {
    ...jobbForlopp('fakta-torsk', [{ tillstand: 'klar', typ: 'filfakta', resultat: MED_NOLL }]),
    'PUT /api/kartor/:id': ekoSpara('utkast', null),
  });
  await valjFil(page, 'Välj fil', ['NMK Yngel'], /^Torsk_uppvaxt_ostkusten_2025\.tif/);
  // Värdet 0 har inget känt namn: förslaget är tomt, så att någon måste bestämma vad det betyder.
  const noll = page.getByLabel('Betydelse för värdet 0');
  await expect(noll).toHaveValue('');
  await expect(page.getByLabel('Betydelse för värdet 5')).toHaveValue('Viktigt');
  await expect(noll).toHaveAttribute('aria-invalid', 'true');
  await expect(noll).toHaveAccessibleDescription(/Skriv vad värdet 0 betyder/);
  await expect(filen(page).getByRole('listitem').filter({ hasText: 'Värdet 0 saknar betydelse i klasserna' })).toBeVisible();
  const publicera = page.getByRole('button', { name: 'Publicera', exact: true });
  await page.getByLabel('Citering').fill('Florin m fl 2025');
  const summering = oversikt(page).getByRole('status').filter({ hasText: 'att rätta' });
  await expect(summering).toContainText('1 sak att rätta');
  await expect(publicera).toBeDisabled();

  // Samma fil igen ändrar ingenting.
  await valjFil(page, 'Byt fil', [], /^Torsk_uppvaxt_ostkusten_2025\.tif/);
  await expect(noll).toHaveValue('');
  expect(r!.fragor('POST', '/api/forslag')).toHaveLength(1);

  // Ett utkast går att spara utan namnet; raden och felet finns kvar efteråt.
  await page.getByRole('button', { name: 'Spara utkast' }).click();
  await expect(page.getByText('Utkastet är sparat.')).toBeVisible();
  expect(r!.fragor('PUT', `/api/kartor/${ID}`)[0].json.rad.klasser).toBe('5=Viktigt;10=Mycket viktigt');
  await expect(noll).toHaveValue('');
  await expect(noll).toHaveAttribute('aria-invalid', 'true');
  await expect(summering).toContainText('1 sak att rätta');
  await expect(publicera).toBeDisabled();

  // Länken i översikten leder till fältet (första raden i tabellen).
  await summering.getByRole('link', { name: 'Skriv vad värdet 0 betyder' }).click();
  await expect(noll).toBeFocused();

  await noll.fill('Ej viktigt område');
  await page.getByRole('checkbox', { name: 'Värdet 0 utan färg' }).check();
  await expect(iOversikt(page, 'Klasser')).toHaveText('Viktigt (5), Mycket viktigt (10). Värdet 0 utan färg.');
  await expect(noll).not.toHaveAttribute('aria-invalid', 'true');
  await expect(filen(page).getByRole('listitem').filter({ hasText: 'Alla värden finns bland klasserna' })).toBeVisible();
  await expect(publicera).toBeEnabled();
});

const KONT2 = 'rst2/NMK Yngel/Torsk_uppvaxt_ostkusten_2025.tif';

test('flera kontinuerliga filer med samma namn går att välja mellan', async ({ page }) => {
  await oppna(page, '#/ny', { 'POST /api/forslag': (f: Fraga) => ({ forslag: [{ ...forslag(f.json.filer[0]), kontinuerlig: [KONT, KONT2] }] }) });
  await valjFil(page, 'Välj fil', ['NMK Yngel'], /^Torsk_uppvaxt_ostkusten_2025\.tif/);
  const kont = page.getByLabel('Kontinuerlig fil', { exact: true });
  const grupp = page.getByRole('group', { name: 'Filer med samma namn i andra mappar' });
  await expect(kont).toHaveValue(KONT);
  await expect(grupp.getByRole('radio')).toHaveCount(2);
  await expect(grupp.getByRole('radio', { name: KONT })).toBeChecked();
  await expect(grupp).toContainText('2 filer har samma namn.');
  await expect(grupp).toContainText('Den första är ifylld som förslag.');

  await grupp.getByRole('radio', { name: KONT2 }).check();
  await expect(kont).toHaveValue(KONT2);
  await expect(kont).not.toHaveAccessibleDescription(/Förslag/);
  await expect(grupp).toContainText('Du har valt en av dem.');
  await expect.poll(() => r!.fragor('POST', '/api/filfakta').at(-1)!.json.fil).toBe(KONT2);

  await page.getByRole('button', { name: 'Ta bort den kontinuerliga filen' }).click();
  await expect(kont).toHaveValue('');
  await expect(grupp.getByRole('radio', { checked: true })).toHaveCount(0);
  await expect(grupp).toContainText('Ingen är vald.');
  await grupp.getByRole('radio', { name: KONT }).check();
  await expect(kont).toHaveValue(KONT);

  // En annan fil väljs i bläddraren.
  await expect(page.getByRole('button', { name: 'Välj en annan fil' })).toBeVisible();
  expect(await granska(page)).toEqual([]);
});

const PUBLICERAD_RAD = rad({
  id: 'torsk-uppvaxt-ostkusten-2021', titel: 'Torsk uppväxt ostkusten', projekt: 'NMK', kalla: 'Nationell marin kartering (Yngel)',
  citering: 'Florin m fl 2021', ar: '2021', licens: 'CC BY 4.0', kontakt: 'SLU-Aqua-fiskkartor@slu.se', sprak: 'sv', visas: 'ja',
  fil_klassad: 'NMK Yngel/Torsk_uppvaxt_ostkusten_2021.tif', farg: 'YlGnBu', art: 'Torsk', vetenskapligt_namn: 'Gadus morhua',
  livsstadium: 'Uppväxt',
});
const PUBLICERAD = {
  id: PUBLICERAD_RAD.id, titel: PUBLICERAD_RAD.titel, projekt: 'NMK', kalla: 'Nationell marin kartering (Yngel)', citering: 'Florin m fl 2021',
  ar: 2021, kvalitet: null, licens: 'CC BY 4.0', kontakt: 'SLU-Aqua-fiskkartor@slu.se', sprak: 'sv', doi: null, farg: 'YlGnBu', visas: true,
  metadata: 'kartor/nmk/torsk-uppvaxt-ostkusten-2021/metadata.json', falt: { art: 'Torsk' }, aktuellVersion: 1,
  versioner: [{ version: 1, publicerad: '2026-01-10', klassad: { fil: 'kartor/nmk/torsk-uppvaxt-ostkusten-2021/v1/visning.tif', sha256: 'a0b1c2d3e4f5a6b7', kallaSha256: 'b', bytes: 6_000_000, epsg: 3006, upplosning: 25, klasser: [] }, kontinuerlig: null }],
} as unknown as Karta;
const KARTA_SVAR = { ...kartrad(PUBLICERAD_RAD, 'publicerad', 1), publicerad: PUBLICERAD };
const KARTA_ADRESS = '#/karta/torsk-uppvaxt-ostkusten-2021';
const FAKTA_2021 = {
  'POST /api/filfakta': (f: Fraga) => ({ jobb: f.json.fil === PUBLICERAD_RAD.fil_klassad ? 'fakta-torsk' : jobbFor(f.json.fil, 'fakta') }),
  'POST /api/forhandsvisning': (f: Fraga) => ({ jobb: f.json.fil === PUBLICERAD_RAD.fil_klassad ? 'visning-torsk' : jobbFor(f.json.fil, 'visning') }),
};

test('en klass för ett värde som inte finns i filen går att ta bort', async ({ page }) => {
  const rad = { ...PUBLICERAD_RAD, klasser: '5=Viktigt;10=Mycket viktigt;20=Extra' };
  await oppna(page, KARTA_ADRESS, { 'GET /api/kartor/:id': { ...KARTA_SVAR, ...kartrad(rad, 'publicerad', 1) }, ...FAKTA_2021, 'PUT /api/kartor/:id': ekoSpara('andrad', 1) });
  // Filen har värdena 5 och 10: bara klassen 20 går att ta bort.
  const bort = page.getByRole('button', { name: 'Ta bort värdet 20' });
  await expect(bort).toBeVisible();
  await expect(bort).toHaveAccessibleDescription('Finns inte i filen.');
  await expect(page.getByRole('button', { name: /^Ta bort värdet (5|10)$/ })).toHaveCount(0);
  await bort.click();
  await expect(page.getByLabel('Betydelse för värdet 20')).toHaveCount(0);
  await page.getByRole('button', { name: 'Spara', exact: true }).click();
  await expect.poll(() => r!.fragor('PUT').at(-1)?.json.rad.klasser).toBe('5=Viktigt;10=Mycket viktigt');
});

test('en art som är skriven utan å, ä, ö får ett förslag på arten med silhuett', async ({ page }) => {
  const s = { w: 100, h: 40, d: 'M0 0 L100 10 L90 40 L0 30Z' };
  await oppna(page, '#/ny', { 'GET /api/silhuetter': { Siklöja: s, Torsk: s } });
  const art = page.getByLabel('Art', { exact: true });
  await art.fill('Sikloja');
  await expect(art).toHaveAccessibleDescription(/Silhuett saknas\. Menar du Siklöja\? Den har en silhuett\./);
  await page.getByRole('button', { name: 'Byt till Siklöja' }).click();
  await expect(art).toHaveValue('Siklöja');
  await expect(art).toHaveAccessibleDescription(/Silhuett finns\./);
  await expect(page.getByRole('button', { name: /^Byt till/ })).toHaveCount(0);
});

test('id låses för en publicerad karta', async ({ page }) => {
  await oppna(page, KARTA_ADRESS, { 'GET /api/kartor/:id': KARTA_SVAR, ...FAKTA_2021 });
  await expect(page.getByRole('heading', { level: 1, name: 'Torsk uppväxt ostkusten' })).toBeVisible();
  await expect(page.getByText('Publicerad', { exact: true })).toBeVisible();
  const id = page.getByLabel('Id', { exact: true });
  await expect(id).toHaveValue('torsk-uppvaxt-ostkusten-2021');
  await expect(id).toHaveAttribute('readonly', '');
  await expect(id).toHaveAccessibleDescription(/Kartan är publicerad, så adressen kan inte ändras/);

  // Filen och förhandsvisningen läses in direkt.
  expect(r!.fragor('POST', '/api/filfakta')[0].json).toEqual({ fil: PUBLICERAD_RAD.fil_klassad });
  await vantaKarta(page);
  await expect(page.getByText(/Kartan får en ny version/)).toHaveCount(0);

  await valjFil(page, 'Byt fil', [], /^Torsk_uppvaxt_ostkusten_2025\.tif/);
  await expect(page.getByText('Kartan får en ny version (v2)')).toBeVisible();
  // Förslagen ur filnamnet skriver inte över kartans egna uppgifter.
  await expect(page.getByLabel('Titel')).toHaveValue('Torsk uppväxt ostkusten');
  await expect(id).toHaveValue('torsk-uppvaxt-ostkusten-2021');
  await expect(page.getByLabel('År', { exact: true })).toHaveValue('2021');
});

test('en karta som aldrig publicerats går att ta bort efter en fråga', async ({ page }) => {
  const utkastRad = { ...PUBLICERAD_RAD, visas: 'utkast' };
  await oppna(page, KARTA_ADRESS, {
    'GET /api/kartor/:id': { ...kartrad(utkastRad, 'utkast', null), publicerad: null },
    'POST /api/ta-bort': (f: Fraga) => ({ borttagna: f.json.ids }),
    ...FAKTA_2021,
  });
  await expect(page.getByText('Utkast', { exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Ta bort kartan' }).click();
  const fraga = page.getByRole('alertdialog', { name: 'Ta bort kartan?' });
  await expect(fraga).toHaveAccessibleDescription('Raden tas bort ur katalogen. Dina rasterfiler rörs inte. Det går inte att ångra.');
  await expect(fraga.getByRole('button', { name: 'Avbryt' })).toBeFocused();
  await fraga.getByRole('button', { name: 'Ta bort', exact: true }).click();
  await expect(page).toHaveURL(/#\/kartor$/);
  expect(r!.fragor('POST', '/api/ta-bort')[0].json).toEqual({ ids: ['torsk-uppvaxt-ostkusten-2021'], avenPublicerade: false });
});

test('en publicerad karta går att ta bort, med en varning om webbplatsen', async ({ page }) => {
  await oppna(page, KARTA_ADRESS, { 'GET /api/kartor/:id': KARTA_SVAR, 'POST /api/ta-bort': (f: Fraga) => ({ borttagna: f.json.ids }), ...FAKTA_2021 });
  await expect(page.getByText('Publicerad', { exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Ta bort kartan' }).click();
  const fraga = page.getByRole('alertdialog', { name: 'Ta bort kartan?' });
  await expect(fraga).toHaveAccessibleDescription(/tas bort från webbplatsen när du skickar, och länkar och citeringar till den slutar fungera/);
  await expect(fraga.getByRole('button', { name: 'Avbryt' })).toBeFocused();
  await fraga.getByRole('button', { name: 'Ta bort, även från webbplatsen' }).click();
  await expect(page).toHaveURL(/#\/kartor$/);
  expect(r!.fragor('POST', '/api/ta-bort')[0].json).toEqual({ ids: ['torsk-uppvaxt-ostkusten-2021'], avenPublicerade: true });
});

const ekoSpara = (status: Status, version: number | null) => (f: Fraga) => ({ ...kartrad(f.json.rad as Rad, status, version), meddelanden: [] });

async function fyllNyKarta(page: Page) {
  await valjFil(page, 'Välj fil', ['NMK Yngel'], /^Torsk_uppvaxt_ostkusten_2025\.tif/);
  await page.getByLabel('Citering').fill('Florin m fl 2025');
  // Klasserna föreslås först när filens värden är lästa (tabellen har standardrader redan före det):
  // vänta på förslagsmärket innan raden sparas, annars sparas raden utan klasser.
  await expect(page.locator('#falt-klasser-forslag')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Publicera', exact: true })).toBeEnabled();
}

const SD = 'NMK Yngel/Torsk_sd.tif';
const FAKTA_SD: Filfakta = { ...FAKTA, varden: null, min: -2, max: 300, nodata: null, kontroll: [{ typ: 'ok', text: 'Värdena går från −2 till 300' }] };
const LAGER_API: Svar = {
  'GET /api/filer?mapp=NMK Yngel': {
    mappar: [],
    filer: [
      { namn: 'Torsk_sd.tif', bytes: 4_000_000 },
      { namn: 'Torsk_uppvaxt_ostkusten_2025.tif', bytes: 38_000_000 },
    ],
  },
  'POST /api/filfakta': (f: Fraga) => ({ jobb: f.json.fil === SD ? 'fakta-sd' : jobbFor(f.json.fil, 'fakta') }),
  ...jobbForlopp('fakta-sd', [{ tillstand: 'klar', typ: 'filfakta', andel: 1, resultat: FAKTA_SD }]),
  'POST /api/forhandsvisning': (f: Fraga) => ({ jobb: f.json.fil === SD ? 'visning-sd' : jobbFor(f.json.fil, 'visning') }),
  ...jobbForlopp('visning-sd', [{ tillstand: 'klar', typ: 'forhandsvisning', andel: 1, resultat: { ...visning(KONTINUERLIG, 'radata.tif'), min: -2, max: 300 } }]),
  // Som validera_rad(): en karta med lager behöver ingen klassad fil.
  'POST /api/kontrollera': (f: Fraga) => {
    const rd = f.json.rad as Rad;
    return { fel: kontrollera(f).fel.filter((t) => !(rd.lager && t.endsWith('fil_klassad saknas'))) };
  },
  'PUT /api/kartor/:id': ekoSpara('utkast', null),
};

test('en karta får fler lager, med egna namn, färgskalor och andra värden än sannolikheter', async ({ page }) => {
  await oppna(page, '#/ny', LAGER_API);
  await fyllNyKarta(page);
  // Den föreslagna kontinuerliga filen är kvar, och färgskalan för kartan är en rullgardin.
  await page.locator('summary', { hasText: 'Fler uppgifter' }).click();
  await expect(page.getByLabel('Färgskala')).toHaveValue('YlGnBu');
  await expect(page.getByLabel('Färgskala').locator('option:checked')).toHaveText('YlGnBu (visas som Hav)');

  // Lägg till lager: kartans två filer blir de första lagren, och filfönstret öppnas för fler.
  await filen(page).getByRole('button', { name: 'Lägg till lager' }).click();
  const dialog = page.getByRole('dialog');
  await expect(dialog).toBeVisible();
  await dialog.getByRole('checkbox', { name: /Torsk_sd\.tif/ }).check();
  await dialog.getByRole('button', { name: 'Välj 1 fil' }).click();
  await expect(dialog).toHaveCount(0);

  const lagren = page.getByRole('region', { name: 'Lager' });
  // Lagrens lista (inte förhandsvisningens eller filens rader).
  const kort = lagren.getByRole('group', { name: /^Lager/ }).getByRole('listitem');
  await expect(kort).toHaveCount(3);
  await expect(kort.nth(0)).toContainText('Klassad');
  await expect(kort.nth(1)).toContainText('Kontinuerlig');
  // Namnet föreslås ur den del av filnamnet som skiljer filen från de andra.
  await expect(kort.nth(2)).toContainText('Sd');
  await expect(kort.nth(2)).toContainText('Värden');
  await expect(lagren.getByRole('radio', { name: /Sd/ })).toBeChecked();
  // Kartans färgskala och filerna har flyttat in i lagren.
  await expect(page.getByLabel('Kontinuerlig fil', { exact: true })).toHaveCount(0);

  // Det nya lagret har andra värden (−2 till 300): de förhandsvisas som de är och färgas mellan min och max.
  await expect(lagren.getByLabel('Värden', { exact: true })).toHaveValue('andra');
  await lagren.getByLabel('Namn', { exact: true }).fill('Osäkerhet');
  await lagren.getByLabel('Namn på engelska').fill('Uncertainty');
  await lagren.getByLabel('Vad värdena är').fill('standardavvikelse');
  await lagren.getByLabel('Färgskala').selectOption('lila');
  await expect(kort.nth(2)).toContainText('Osäkerhet');
  await expect.poll(() => r!.fragor('POST', '/api/forhandsvisning').filter((f) => f.json.fil === SD).map((f) => f.json.roll)).toContain('varde');
  await expect(page.getByTestId('legend')).toContainText('Standardavvikelse');
  await expect(page.getByTestId('legend')).toContainText('−2');
  await expect(page.getByTestId('legend')).toContainText('300');

  // Ordningen går att ändra.
  await lagren.getByRole('button', { name: 'Flytta upp Osäkerhet' }).click();
  await expect(kort.nth(1)).toContainText('Osäkerhet');

  await page.getByRole('button', { name: 'Spara utkast' }).click();
  await expect(page.getByText('Utkastet är sparat.')).toBeVisible();
  const rad = r!.fragor('PUT', `/api/kartor/${ID}`)[0].json.rad as Rad;
  expect(rad).toMatchObject({ fil_klassad: null, fil_kontinuerlig: null, klasser: null, farg: 'YlGnBu' });
  expect(JSON.parse(rad.lager!)).toEqual([
    { id: 'klassad', namn: 'Klassad', namn_en: 'Classified', typ: 'klassad', fil: FIL, klasser: '5=Viktigt;10=Mycket viktigt' },
    { id: 'sd', namn: 'Osäkerhet', namn_en: 'Uncertainty', typ: 'kontinuerlig', fil: SD, enhet: 'standardavvikelse', palett: 'lila' },
    { id: 'kontinuerlig', namn: 'Kontinuerlig', namn_en: 'Continuous', typ: 'kontinuerlig', fil: KONT },
  ]);
  await expect(iOversikt(page, 'Lager')).toHaveText('Klassad, Osäkerhet, Kontinuerlig');
  expect(await granska(page)).toEqual([]);
});

test('en egen färgskala väljs med färgväljare: vid klasserna och längs skalan för andra värden', async ({ page }) => {
  await oppna(page, '#/ny', LAGER_API);
  await fyllNyKarta(page);
  // En karta utan lager: färgen vid en klass gör kartans färgskala till en egen, och de andra klasserna behåller sina färger.
  const tio = page.getByLabel('Färg för värdet 10', { exact: true });
  await expect(tio).toHaveValue('#004851');
  await tio.fill('#ff0000');
  await page.locator('summary', { hasText: 'Fler uppgifter' }).click();
  await expect(page.getByLabel('Färgskala')).toHaveValue('egen');
  await expect(page.getByText('Välj färgen vid varje klass i tabellen.')).toBeVisible();
  await expect(page.getByLabel('Färg för värdet 5', { exact: true })).toHaveValue('#00b0b9');
  // En klass utan färg tar sin färg ur skalan; de andra står kvar.
  await page.getByLabel('Värdet 5 utan färg').check();
  await expect(page.getByLabel('Färg för värdet 5', { exact: true })).toHaveCount(0);
  await expect(tio).toHaveValue('#ff0000');

  // Med lager: kartans färgskala följer med till lagren, och ett lager med andra värden får färgerna längs skalan.
  await filen(page).getByRole('button', { name: 'Lägg till lager' }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByRole('checkbox', { name: /Torsk_sd\.tif/ }).check();
  await dialog.getByRole('button', { name: 'Välj 1 fil' }).click();
  await expect(dialog).toHaveCount(0);
  const lagren = page.getByRole('region', { name: 'Lager' });
  await expect(lagren.getByLabel('Värden', { exact: true })).toHaveValue('andra');
  await lagren.getByLabel('Färgskala').selectOption('egen');
  const egna = lagren.getByRole('group', { name: 'Egna färger, från lägsta till högsta värde' });
  // Egen färgskala börjar med stegen i skalan som lagret hade (Hav).
  await expect(egna.getByLabel(/^Färg \d av 4$/)).toHaveCount(4);
  await egna.getByLabel('Färg 1 av 4').fill('#ffffff');
  await egna.getByRole('button', { name: 'Ta bort färg 2' }).click();
  await egna.getByRole('button', { name: 'Ta bort färg 2' }).click();
  await expect(egna.getByLabel(/^Färg \d av 2$/)).toHaveCount(2);
  await expect(egna.getByRole('button', { name: /Ta bort färg/ })).toHaveCount(0);
  await egna.getByRole('button', { name: 'Lägg till färg' }).click();
  await egna.getByLabel('Färg 3 av 3').fill('#000000');

  await page.getByRole('button', { name: 'Spara utkast' }).click();
  await expect(page.getByText('Utkastet är sparat.')).toBeVisible();
  const rad = r!.fragor('PUT', `/api/kartor/${ID}`)[0].json.rad as Rad;
  const lager = JSON.parse(rad.lager!) as { id: string; palett?: string; ofargade_klasser?: string }[];
  expect(lager.map((l) => [l.id, l.palett])).toEqual([
    ['klassad', '#ff0000'],
    ['kontinuerlig', '#ff0000'],
    ['sd', '#ffffff,#004851,#000000'],
  ]);
  expect(lager[0].ofargade_klasser).toContain('5');
  expect(await granska(page)).toEqual([]);
});

test('Spara utkast sparar med visas utkast', async ({ page }) => {
  await oppna(page, '#/ny', { 'PUT /api/kartor/:id': ekoSpara('utkast', null) });
  await fyllNyKarta(page);
  const lagen = r!.fragor('GET', '/api/lage').length;
  await page.getByRole('button', { name: 'Spara utkast' }).click();

  const meddelande = page.getByText('Utkastet är sparat.');
  await expect(meddelande).toBeVisible();
  await expect(meddelande).toBeFocused();
  await expect.poll(() => r!.fragor('PUT', `/api/kartor/${ID}`).length).toBe(1);
  const put = r!.fragor('PUT', `/api/kartor/${ID}`);
  expect(put[0].json.grund).toBeNull();
  expect(put[0].json.rad).toMatchObject({
    id: ID, titel: 'Torsk uppväxt ostkusten', visas: 'utkast', fil_klassad: FIL, fil_kontinuerlig: KONT, citering: 'Florin m fl 2025',
    klasser: '5=Viktigt;10=Mycket viktigt', ofargade_klasser: null, art: 'Torsk', livsstadium: 'Uppväxt', ar: '2025', sprak: 'sv',
  });
  expect(Object.keys(put[0].json.rad)).toEqual([...KATALOG_KOLUMNER]);
  // Adressen pekar nu på kartan, och sidhuvudets antal läses om.
  await expect(page).toHaveURL(new RegExp(`#/karta/${ID}$`));
  await expect.poll(() => r!.fragor('GET', '/api/lage').length).toBeGreaterThan(lagen);
  await expect(page.getByText('Utkast', { exact: true })).toBeVisible();

  // Nästa sparning har det sparade som grund.
  await page.getByLabel('Citering').fill('Florin m fl 2026');
  await page.getByRole('button', { name: 'Spara utkast' }).click();
  await expect.poll(() => r!.fragor('PUT', `/api/kartor/${ID}`).length).toBe(2);
  expect(r!.fragor('PUT', `/api/kartor/${ID}`)[1].json.grund).toEqual(put[0].json.rad);
});

test('ett NFD-namn som servern sparar i NFC är samma fil', async ({ page }) => {
  // Servern städar raden till NFC (som katalogen). Det är samma fil: inget läses eller görs om.
  const nfc = (f: Fraga) => ({ ...kartrad({ ...(f.json.rad as Rad), fil_klassad: GADDA.normalize('NFC') }, 'utkast', null), meddelanden: [] });
  await oppna(page, '#/ny', { 'PUT /api/kartor/:id': nfc });
  await valjFil(page, 'Välj fil', ['NMK Trål'], /^Gädda uppväxt\.tif/);
  await vantaKarta(page);
  expect(r!.fragor('POST', '/api/filfakta').at(-1)!.json.fil).toBe(GADDA);
  await page.evaluate(() => ((window as any).__forra = (window as any).__karta));
  await page.getByRole('button', { name: 'Spara utkast' }).click();
  await expect(page.getByText('Utkastet är sparat.')).toBeVisible();
  await page.waitForTimeout(1000);
  expect(r!.fragor('POST', '/api/filfakta')).toHaveLength(1);
  expect(r!.fragor('POST', '/api/forhandsvisning')).toHaveLength(1);
  expect(await page.evaluate(() => (window as any).__karta === (window as any).__forra)).toBe(true);
});

test('Publicera sätter visas ja, sparar och startar POST /api/publicera', async ({ page }) => {
  await oppna(page, '#/ny', {
    'PUT /api/kartor/:id': ekoSpara('utkast', null),
    'POST /api/publicera': { jobb: 'p1' },
    ...jobbForlopp('p1', [
      { tillstand: 'pagar', typ: 'publicera', andel: 0, meddelande: `Publicerar ${ID} (1 av 1)` },
      { tillstand: 'pagar', typ: 'publicera', andel: 0.5, meddelande: `Publicerar ${ID} (1 av 1)` },
      { tillstand: 'klar', typ: 'publicera', andel: 1, resultat: [{ id: ID, status: 'publicerad', meddelande: '' }] },
    ]),
  });
  await fyllNyKarta(page);
  r!.satt('GET /api/kartor/:id', () => ({ ...kartrad(r!.fragor('PUT').at(-1)!.json.rad, 'inte_skickad', 1), publicerad: PUBLICERAD }));
  await page.getByRole('button', { name: 'Publicera', exact: true }).click();

  await expect(page.getByRole('progressbar', { name: 'Publicerar' })).toBeVisible();
  await expect(page.getByText(`Publicerar ${ID} (1 av 1)`)).toBeVisible();
  const resultat = page.getByText('Kartan är publicerad (version 1). Den syns på webbplatsen när du har skickat ändringarna.');
  await expect(resultat).toBeVisible({ timeout: 10_000 });
  await expect(resultat).toBeFocused();

  const put = r!.fragor('PUT', `/api/kartor/${ID}`);
  expect(put).toHaveLength(1);
  expect(put[0].json.rad.visas).toBe('ja');
  expect(r!.fragor('POST', '/api/publicera')[0].json).toEqual({ ids: [ID] });
  // Raden läses om efter jobbet: status och version.
  await expect(page.getByText('Inte skickad', { exact: true })).toBeVisible();
  await expect(page.getByLabel('Id', { exact: true })).toHaveAttribute('readonly', '');
  expect(r!.fragor('GET', `/api/kartor/${ID}`).length).toBeGreaterThan(0);
});

/** Skriver i ett fält som ett skript; inert stoppar användaren men inte en händelse från ett skript. */
async function skrivIgenom(page: Page, etikett: string, text: string) {
  await page.getByLabel(etikett, { exact: true }).evaluate((el: HTMLInputElement, t: string) => {
    el.value = t;
    el.dispatchEvent(new Event('input', { bubbles: true }));
  }, text);
}
const last = (page: Page) => page.locator('[inert]').filter({ has: page.getByLabel('Titel', { exact: true }) });

test('formuläret är låst medan kartan sparas, och en ändring under tiden står kvar', async ({ page }) => {
  let slapp!: () => void;
  const grind = new Promise<void>((ok) => (slapp = ok));
  await oppna(page, '#/ny', {
    'PUT /api/kartor/:id': async (f: Fraga) => {
      await grind;
      return ekoSpara('utkast', null)(f);
    },
  });
  await fyllNyKarta(page);
  await page.getByRole('button', { name: 'Spara utkast' }).click();
  await expect(last(page)).toHaveCount(1);
  await expect(page.getByRole('button', { name: 'Byt fil' })).toBeDisabled();
  await expect(page.getByText('Uppgifterna är låsta medan kartan sparas.')).toBeVisible();

  await skrivIgenom(page, 'Titel', 'Torsk ändrad under sparandet');
  slapp();
  await expect(page.getByText('Utkastet är sparat.')).toBeVisible();
  await expect(page.getByLabel('Titel', { exact: true })).toHaveValue('Torsk ändrad under sparandet');
  await expect(last(page)).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Byt fil' })).toBeEnabled();
  await expect(page.getByText('Uppgifterna är låsta medan kartan sparas.')).toHaveCount(0);

  // Grunden är det sparade; ändringen skickas med nästa gång.
  await page.getByRole('button', { name: 'Spara utkast' }).click();
  await expect.poll(() => r!.fragor('PUT', `/api/kartor/${ID}`).length).toBe(2);
  const andra = r!.fragor('PUT', `/api/kartor/${ID}`)[1].json;
  expect(andra.grund.titel).toBe('Torsk uppväxt ostkusten');
  expect(andra.rad.titel).toBe('Torsk ändrad under sparandet');
});

test('formuläret är låst medan kartan publiceras, och raden läses in utan att ändringar försvinner', async ({ page }) => {
  await oppna(page, '#/ny', {
    'PUT /api/kartor/:id': ekoSpara('utkast', null),
    'POST /api/publicera': { jobb: 'p1' },
    ...jobbForlopp('p1', [
      { tillstand: 'pagar', typ: 'publicera', andel: 0.2, meddelande: `Publicerar ${ID} (1 av 1)` },
      { tillstand: 'pagar', typ: 'publicera', andel: 0.5, meddelande: `Publicerar ${ID} (1 av 1)` },
      { tillstand: 'pagar', typ: 'publicera', andel: 0.8, meddelande: `Publicerar ${ID} (1 av 1)` },
      { tillstand: 'klar', typ: 'publicera', andel: 1, resultat: [{ id: ID, status: 'publicerad', meddelande: '' }] },
    ]),
  });
  await fyllNyKarta(page);
  r!.satt('GET /api/kartor/:id', () => ({ ...kartrad(r!.fragor('PUT').at(-1)!.json.rad, 'inte_skickad', 1), publicerad: PUBLICERAD }));
  await page.getByRole('button', { name: 'Publicera', exact: true }).click();
  await expect(page.getByRole('progressbar', { name: 'Publicerar' })).toBeVisible();
  await expect(last(page)).toHaveCount(1);
  await expect(page.getByRole('button', { name: 'Byt fil' })).toBeDisabled();
  await expect(page.getByText('Uppgifterna är låsta medan kartan publiceras.')).toBeVisible();

  await skrivIgenom(page, 'Citering', 'Florin m fl 2026');
  await expect(page.getByText('Kartan är publicerad (version 1).', { exact: false })).toBeVisible({ timeout: 10_000 });
  // Status och version är inlästa, men ändringen står kvar.
  await expect(page.getByText('Inte skickad', { exact: true })).toBeVisible();
  await expect(page.getByLabel('Id', { exact: true })).toHaveAttribute('readonly', '');
  await expect(page.getByLabel('Citering')).toHaveValue('Florin m fl 2026');
  await expect(iOversikt(page, 'Citering')).toHaveText('Florin m fl 2026');
  await expect(last(page)).toHaveCount(0);
  // Nästa sparning har den inlästa raden som grund.
  await page.getByRole('button', { name: 'Spara', exact: true }).click();
  await expect.poll(() => r!.fragor('PUT', `/api/kartor/${ID}`).length).toBe(2);
  const andra = r!.fragor('PUT', `/api/kartor/${ID}`)[1].json;
  expect(andra.grund.citering).toBe('Florin m fl 2025');
  expect(andra.rad.citering).toBe('Florin m fl 2026');
});

test('att lämna vyn under Publicera lämnar jobbet till sidan', async ({ page }) => {
  let fragor = 0;
  let klart = false;
  const ny = kartrad(rad({ id: ID, titel: 'Torsk uppväxt ostkusten', projekt: 'NMK', visas: 'ja' }), 'inte_skickad', 1);
  await oppna(page, '#/ny', {
    'PUT /api/kartor/:id': ekoSpara('utkast', null),
    'POST /api/publicera': { jobb: 'p2' },
    'GET /api/jobb/p2': () => {
      fragor++;
      if (fragor < 8) return { id: 'p2', typ: 'publicera', tillstand: 'pagar', andel: 0.3, meddelande: `Publicerar ${ID} (1 av 1)`, resultat: null };
      klart = true;
      return { id: 'p2', typ: 'publicera', tillstand: 'klar', andel: 1, meddelande: '', resultat: [{ id: ID, status: 'publicerad', meddelande: '' }] };
    },
    'GET /api/kartor': () => ({ kartor: klart ? [...ANDRA, ny] : ANDRA, jobb: null }),
  });
  await fyllNyKarta(page);
  const lagen = r!.fragor('GET', '/api/lage').length;
  await page.getByRole('button', { name: 'Publicera', exact: true }).click();
  await expect(page.getByRole('progressbar', { name: 'Publicerar' })).toBeVisible();
  await page.getByRole('navigation', { name: 'Redigering' }).getByRole('link', { name: 'Kartor' }).click();
  await expect(page.getByRole('heading', { level: 1, name: 'Kartor' })).toBeVisible();

  const skal = page.getByRole('region', { name: 'Pågående arbete' });
  await expect(skal.getByRole('progressbar', { name: 'Publicerar' })).toBeVisible();
  await expect(skal).toContainText(`${ID}: publicerad`, { timeout: 10_000 });
  // Listan och sidhuvudet läses om när jobbet är klart.
  await expect(page.locator('tbody tr').filter({ hasText: 'Torsk uppväxt ostkusten' })).toContainText('Inte skickad');
  await expect.poll(() => r!.fragor('GET', '/api/lage').length).toBeGreaterThan(lagen);
  expect(r!.fragor('POST', '/api/publicera')).toHaveLength(1);
});

test('ett jobb som redan pågår stoppar Publicera, och det sägs att raden är sparad', async ({ page }) => {
  await oppna(page, '#/ny', {
    'PUT /api/kartor/:id': ekoSpara('utkast', null),
    'POST /api/publicera': svar(409, { fel: 'Ett jobb pågår redan. Vänta tills det är klart.' }),
  });
  await fyllNyKarta(page);
  await page.getByRole('button', { name: 'Publicera', exact: true }).click();
  const fel = page.getByRole('alert').filter({ hasText: 'Ett jobb pågår redan' });
  await expect(fel).toHaveText('Raden är sparad, men kartan publicerades inte: Ett jobb pågår redan. Vänta tills det är klart.');
  await expect(fel).toBeFocused();
  await expect(page.getByRole('button', { name: 'Publicera', exact: true })).toBeEnabled();
});

test('409 när raden har ändrats i Excel', async ({ page }) => {
  const text = 'Raden torsk-uppvaxt-ostkusten-2021 har ändrats i Excel sedan du öppnade den. Läs in den på nytt.';
  await oppna(page, KARTA_ADRESS, { 'GET /api/kartor/:id': KARTA_SVAR, ...FAKTA_2021, 'PUT /api/kartor/:id': svar(409, { fel: text }) });
  const titel = page.getByLabel('Titel', { exact: true });
  await expect(titel).toHaveValue('Torsk uppväxt ostkusten');
  await titel.fill('Torsk uppväxt ostkusten (min ändring)');
  await page.getByRole('button', { name: 'Spara', exact: true }).click();

  const fel = page.getByRole('alert').filter({ hasText: text });
  await expect(fel).toBeVisible();
  const put = r!.fragor('PUT', '/api/kartor/torsk-uppvaxt-ostkusten-2021');
  expect(put[0].json.grund).toEqual(PUBLICERAD_RAD);
  expect(put[0].json.rad.titel).toBe('Torsk uppväxt ostkusten (min ändring)');

  r!.satt('GET /api/kartor/:id', { ...KARTA_SVAR, rad: { ...PUBLICERAD_RAD, titel: 'Torsk uppväxt ostkusten (ändrad i Excel)' } });
  await fel.getByRole('button', { name: 'Läs in raden igen' }).click();
  await expect(titel).toHaveValue('Torsk uppväxt ostkusten (ändrad i Excel)');
  await expect(page.getByRole('alert').filter({ hasText: text })).toHaveCount(0);
  expect(r!.fragor('GET', '/api/kartor/torsk-uppvaxt-ostkusten-2021')).toHaveLength(2);
});

test('en fil utan giltiga värden eller med fel koordinatsystem visar kontrollens fel', async ({ page }) => {
  const TOM: Filfakta = {
    epsg: 3006, crs: 'SWEREF99 TM', upplosning: 25, bredd: 200, hojd: 200, varden: [], min: null, max: null, nodata: 255, bytes: 1535, webbBytes: 307,
    kontroll: [{ typ: 'fel', text: 'Rastret innehåller inga giltiga värden (bara nodata)' }],
  };
  const UTAN_CRS: Filfakta = {
    epsg: null, crs: '', upplosning: 25, bredd: 200, hojd: 200, varden: [5, 10], min: 5, max: 10, nodata: 255, bytes: 1535, webbBytes: 307,
    kontroll: [{ typ: 'fel', text: 'Rastret saknar koordinatsystem' }, { typ: 'ok', text: 'Tomma celler har nodata-värdet 255' }],
  };
  await oppna(page, '#/ny', {
    'POST /api/filfakta': (f: Fraga) => ({ jobb: f.json.fil === GADDA ? 'fakta-crs' : f.json.fil === KONT ? 'fakta-kont' : 'fakta-tom' }),
    ...jobbForlopp('fakta-tom', [{ tillstand: 'klar', typ: 'filfakta', resultat: TOM }]),
    ...jobbForlopp('fakta-crs', [{ tillstand: 'klar', typ: 'filfakta', resultat: UTAN_CRS }]),
    'POST /api/forhandsvisning': (f: Fraga) => ({ jobb: f.json.fil === GADDA ? 'visning-crs' : 'visning-tom' }),
    ...jobbForlopp('visning-tom', [{ tillstand: 'fel', typ: 'forhandsvisning', meddelande: `${FIL}: rastret innehåller inga giltiga värden (bara nodata)` }]),
    ...jobbForlopp('visning-crs', [{ tillstand: 'fel', typ: 'forhandsvisning', meddelande: `${GADDA}: rastret saknar koordinatsystem` }]),
  });
  await valjFil(page, 'Välj fil', ['NMK Yngel'], /^Torsk_uppvaxt_ostkusten_2025\.tif/);
  await expect(filen(page).getByRole('listitem').filter({ hasText: 'Rastret innehåller inga giltiga värden (bara nodata)' })).toContainText('Fel:');
  await expect(filen(page)).toContainText('Inga giltiga värden');
  await expect(filen(page).getByRole('alert')).toContainText('Förhandsvisningen gick inte att göra');
  await expect(filen(page).getByRole('alert')).toContainText('rastret innehåller inga giltiga värden');

  await valjFil(page, 'Byt fil', ['..', 'NMK Trål'], /^Gädda uppväxt\.tif/);
  await expect(filen(page).getByRole('listitem').filter({ hasText: 'Rastret saknar koordinatsystem' })).toContainText('Fel:');
  await expect(filen(page)).toContainText('Okänt');
  await expect(filen(page).getByRole('alert')).toContainText('rastret saknar koordinatsystem');
  expect(r!.omatchade).toEqual([]);
});

test('filbläddraren går att använda med tangentbordet', async ({ page }) => {
  await oppna(page, '#/ny', { 'GET /api/filer': foljd(svar(400, { fel: 'Den gemensamma disken (N:/kartor) går inte att nå.' }), API['GET /api/filer']) });
  const knapp = page.getByRole('button', { name: 'Välj fil', exact: true });
  await knapp.focus();
  await page.keyboard.press('Enter');
  const dialog = page.getByRole('dialog', { name: 'Välj den klassade filen' });
  await expect(dialog).toBeVisible();
  // Ett fel från servern visas i dialogen, med Försök igen.
  await expect(dialog.getByRole('alert')).toContainText('Den gemensamma disken (N:/kartor) går inte att nå.');
  await dialog.getByRole('button', { name: 'Försök igen' }).click();
  await expect(dialog.getByRole('heading', { name: 'Mappar' })).toBeVisible();
  await dialog.getByRole('button', { name: 'NMK Yngel', exact: true }).focus();
  await page.keyboard.press('Enter');
  await expect(dialog.getByText('Mapp: NMK Yngel')).toBeFocused();
  await expect(dialog.getByRole('button', { name: /^Torsk_uppvaxt_ostkusten_2025\.tif/ })).toBeVisible();
  expect(await granska(page)).toEqual([]);
  await page.keyboard.press('Escape');
  await expect(dialog).toHaveCount(0);
  await expect(knapp).toBeFocused();
});

test('axe utan anmärkningar', async ({ page }) => {
  await oppna(page);
  await expect(page.getByRole('heading', { level: 1, name: 'Ny karta' })).toBeVisible();
  expect(await granska(page)).toEqual([]);
  await valjFil(page, 'Välj fil', ['NMK Yngel'], /^Torsk_uppvaxt_ostkusten_2025\.tif/);
  await vantaKarta(page);
  // Fel i formuläret: citering saknas och ett id som inte går att använda.
  await expect(page.getByLabel('Citering')).toHaveAttribute('aria-invalid', 'true');
  await page.locator('summary', { hasText: 'Fler uppgifter' }).click();
  expect(await granska(page)).toEqual([]);
  await page.getByRole('button', { name: 'Byt fil' }).click();
  await expect(page.getByRole('dialog')).toBeVisible();
  expect(await granska(page)).toEqual([]);
});

// ---- Datorns filfönster (Windows och macOS) -------------------------------------------------------

const PA_SERVERN = '//slu.se/fiskkartor/NMK Yngel/Torsk_uppvaxt_ostkusten_2025.tif';

test('med datorns filfönster väljs filen var som helst, utan filbläddraren', async ({ page }) => {
  await oppna(page, '#/ny', {
    'GET /api/lage': lage({ mappdialog: true, installningar: { repo: 'C:/fiskkartor', filrot: '', data: 'C:/fiskkartor-data' } }),
    'POST /api/valj-filer': foljd(
      async () => {
        await new Promise((k) => setTimeout(k, 300));
        return { filer: [PA_SERVERN], ovriga: [] };
      },
      { filer: [], ovriga: ['bild.png'] },
      { filer: [], ovriga: [] },
    ),
  });
  await expect(filen(page)).toContainText('Välj den klassade filen, på din dator eller på servern.');
  await page.getByRole('button', { name: 'Välj fil', exact: true }).click();
  // Medan filfönstret är öppet säger rutan var det är.
  const ruta = page.getByRole('dialog', { name: 'Välj den klassade filen' });
  await expect(ruta).toContainText('Välj filen i fönstret som öppnades');
  await expect(ruta).toHaveCount(0);
  await expect(filen(page)).toContainText('Torsk_uppvaxt_ostkusten_2025.tif');
  await expect(filen(page)).toContainText(PA_SERVERN);
  expect(r!.fragor('POST', '/api/valj-filer')[0].json).toEqual({ rubrik: 'Välj den klassade filen', flera: false, start: null });
  expect(r!.fragor('POST', '/api/filfakta')[0].json).toEqual({ fil: PA_SERVERN });
  expect(r!.fragor('POST', '/api/forslag')[0].json).toEqual({ filer: [PA_SERVERN] });
  await expect(page.getByLabel('Titel')).toHaveValue('Torsk uppväxt ostkusten');

  // Byt fil börjar i filens mapp. En fil som inte är .tif sägs, och filen står kvar.
  await page.getByRole('button', { name: 'Byt fil', exact: true }).click();
  await expect(ruta.getByRole('alert')).toHaveText('bild.png är inte en .tif- eller .tiff-fil. Välj en rasterfil.');
  expect(r!.fragor('POST', '/api/valj-filer')[1].json).toEqual({ rubrik: 'Välj den klassade filen', flera: false, start: '//slu.se/fiskkartor/NMK Yngel' });
  expect(await granska(page)).toEqual([]);
  // Välj igen öppnar fönstret på nytt; avbryter man där stängs rutan.
  await ruta.getByRole('button', { name: 'Välj igen' }).click();
  await expect(ruta).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Byt fil', exact: true })).toBeFocused();
  await expect(filen(page)).toContainText(PA_SERVERN);
  expect(r!.fragor('GET', '/api/filer')).toEqual([]);
});

test('filfönstret som inte går att öppna ger ett fel och Avbryt', async ({ page }) => {
  await oppna(page, '#/ny', {
    'GET /api/lage': lage({ mappdialog: true }),
    'POST /api/valj-filer': svar(500, { fel: 'Filfönstret gick inte att öppna: trasig' }),
  });
  await page.getByRole('button', { name: 'Välj fil', exact: true }).click();
  const ruta = page.getByRole('dialog', { name: 'Välj den klassade filen' });
  await expect(ruta.getByRole('alert')).toHaveText('Filfönstret gick inte att öppna: trasig');
  await ruta.getByRole('button', { name: 'Avbryt' }).click();
  await expect(ruta).toHaveCount(0);
  await expect(filen(page)).toContainText('Ingen fil är vald');
});

test('en publicerad karta vars original inte hittas visar den publicerade kartan och säger att det inte gör något', async ({ page }) => {
  const saknas: Filfakta = {
    ...FAKTA,
    epsg: null,
    crs: '',
    upplosning: null,
    bredd: null,
    hojd: null,
    varden: null,
    min: null,
    max: null,
    nodata: null,
    bytes: 0,
    webbBytes: 0,
    finns: false,
    kontroll: [{ typ: 'fel', text: 'Hittar inte filen' }],
  };
  await oppna(page, KARTA_ADRESS, {
    'GET /api/kartor/:id': KARTA_SVAR,
    ...FAKTA_2021,
    'POST /api/forhandsvisning': (f: Fraga) =>
      f.json.fil === PUBLICERAD_RAD.fil_klassad ? svar(404, { fel: `Hittar inte filen ${f.json.fil}.` }) : { jobb: jobbFor(f.json.fil, 'visning') },
    ...jobbForlopp('fakta-torsk', [{ tillstand: 'klar', typ: 'filfakta', andel: 1, resultat: saknas }]),
  });
  await expect(page.getByRole('heading', { level: 1, name: 'Torsk uppväxt ostkusten' })).toBeVisible();
  const notis = page.locator('#original-saknas');
  await expect(notis).toContainText('Originalfilen hittas inte på den här datorn, så förhandsvisningen visar den publicerade kartan. Det gör inget');
  await expect(notis.getByRole('link', { name: 'Inställningar' })).toHaveAttribute('href', '#/installningar');

  // Förhandsvisningen läser den publicerade filen ur dataträdet, utan jobb och utan fel.
  await vantaKarta(page);
  const fil = '/data/kartor/nmk/torsk-uppvaxt-ostkusten-2021/v1/visning.tif';
  expect(r!.fragor('GET', fil).some((f) => !!f.huvuden.range)).toBe(true);
  expect(r!.fragor('GET', fil).every((f) => f.fraga.h === 'a0b1c2d3e4f5')).toBe(true);
  expect(r!.fragor('POST', '/api/forhandsvisning')).toHaveLength(1);
  await expect(filen(page).getByRole('alert')).toHaveCount(0);
  await expect(page.getByTestId('legend')).toContainText('Mycket viktigt');

  // Ingen faktaruta med "Hittar inte filen" och 0 kB: koordinatsystem och storlek kommer från de publicerade filerna.
  await expect(filen(page)).not.toContainText('Hittar inte filen');
  await expect(filen(page)).not.toContainText('0 kB');
  await expect(filen(page).getByRole('heading', { name: 'Om filen' })).toHaveCount(0);
  await expect(iOversikt(page, 'Koordinatsystem')).toHaveText('SWEREF 99 TM');
  await expect(iOversikt(page, 'På webben')).toHaveText('cirka 6 MB');

  // Ändrade klasser frågar inte servern igen: den publicerade kartan står kvar.
  await page.getByRole('checkbox', { name: 'Värdet 5 utan färg' }).check();
  await expect(page.getByTestId('legend').getByRole('listitem')).toHaveCount(1);
  await page.waitForTimeout(800);
  expect(r!.fragor('POST', '/api/forhandsvisning')).toHaveLength(1);
  await expect(filen(page).getByRole('alert')).toHaveCount(0);

  await valjFil(page, 'Byt fil', [], /^Torsk_uppvaxt_ostkusten_2025\.tif/);
  await expect(notis).toHaveCount(0);
  await expect(page.getByText('Kartan får en ny version (v2)')).toBeVisible();
  await expect.poll(() => r!.fragor('GET', `/forhandsvisning/${KLASSAD}/visning.tif`).length).toBeGreaterThan(0);
  // En nyvald fil får sin faktaruta igen.
  await expect(filen(page).getByRole('heading', { name: /^Om (den klassade )?filen$/ })).toBeVisible();
  expect(r!.omatchade).toEqual([]);
});
