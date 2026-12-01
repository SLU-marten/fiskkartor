// Redigeringsverktyget från början till slut: den riktiga R-servern och det byggda gränssnittet, utan
// låtsassvar. publicering/inst/skript/testmiljo-redigera.R bygger en testmiljö i en tillfällig mapp (repo med
// katalogen, filrot med testraster, dataträd och ett bart origin, se helper-redigera.R), installerar paketet i
// mappen och startar redigera() med egna inställningar och egen cache. Testerna körs i ordning mot samma
// server: en ny karta, Ändra fält i två kartor, en ny silhuett, Skicka (som ska nå origin), en ny omgång med
// en rad från Excel och till sist Börja om, när någon annan har hunnit skicka, med de nya kartorna inlästa
// igen ur Excelfilen som Börja om sparade.
// Dataträdet saknar grundfilerna (REDIGERA_UTAN_GRUND=1), som ett träd hämtat med en äldre version:
// verktyget ger det en grund vid starten, så att den publicerade kartan står som Publicerad.
//
// Kräver R med paketets beroenden och git, och hoppas därför över utan REDIGERA_R=1:
//   cd webb && REDIGERA_R=1 npx playwright test tests/redigera/hela.spec.ts
import { expect, test, type Page } from '@playwright/test';
import { execFileSync, spawn, type ChildProcess } from 'node:child_process';
import { copyFileSync, existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { mkdtemp, rm } from 'node:fs/promises';
import { createServer } from 'node:net';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { cartoTom, vantaKarta } from '../hjalp';
import { granska, png } from './hjalp';

const REPO = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
const SKRIPT = join(REPO, 'publicering', 'inst', 'skript', 'testmiljo-redigera.R');

test.skip(!process.env.REDIGERA_R, 'Kräver R och git. Kör med REDIGERA_R=1.');
test.describe.configure({ mode: 'serial' });

// Testmiljöns kartor (helper-redigera.R) och kartan som testet lägger till.
const TORSK = 'Torsk större än 20 cm, uppväxt, västkusten';
const GADDA = 'Gädda uppväxt';
const NY_TITEL = 'Gädda uppväxt i Östersjön';
const NY_ID = 'gadda-uppvaxt-ostersjon-2024';
const PROJEKT = 'Kustfiskövervakning';

let mapp = '';
let adress = '';
let r: ChildProcess | null = null;
let utskrift = '';

async function ledigPort(): Promise<number> {
  return new Promise((ok, fel) => {
    const s = createServer();
    s.once('error', fel);
    s.listen(0, '127.0.0.1', () => {
      const port = (s.address() as { port: number }).port;
      s.close(() => ok(port));
    });
  });
}

/** Startar skriptet och väntar på <mapp>/adress.txt. Avslutas R först visas utskriften. */
async function startaServer(): Promise<string> {
  mapp = await mkdtemp(join(tmpdir(), 'redigera-hela-'));
  const port = await ledigPort();
  const lang = /utf-?8/i.test(process.env.LANG ?? '') ? process.env.LANG : 'C.UTF-8';
  r = spawn('Rscript', [SKRIPT, mapp, String(port)], {
    cwd: REPO,
    env: { ...process.env, LANG: lang, REDIGERA_UTAN_GRUND: '1' },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  r.stdout!.on('data', (d) => (utskrift += d));
  r.stderr!.on('data', (d) => (utskrift += d));
  let slut: number | null = null;
  r.on('exit', (kod) => (slut = kod ?? -1));
  const fil = join(mapp, 'adress.txt');
  const grans = Date.now() + 170_000;
  while (!existsSync(fil)) {
    if (slut !== null) throw new Error(`testmiljo-redigera.R avslutades (${slut}):\n${utskrift}`);
    if (Date.now() > grans) throw new Error(`Ingen adress.txt efter 170 s:\n${utskrift}`);
    await new Promise((ok) => setTimeout(ok, 250));
  }
  return readFileSync(fil, 'utf8').trim();
}

test.beforeAll(async ({}, testInfo) => {
  testInfo.setTimeout(180_000);
  adress = await startaServer();
  expect(adress).toMatch(/^http:\/\/127\.0\.0\.1:\d+\/\?nyckel=[0-9a-f]{32}$/);
});

// Vid fel: serverns utskrift och bakgrundsjobbens felutskrifter (<mapp>/cache/jobb/<id>/stderr.log).
test.afterEach(async ({}, testInfo) => {
  if (testInfo.status === testInfo.expectedStatus) return;
  console.log(`--- R-servern (sista raderna) ---\n${utskrift.split('\n').slice(-60).join('\n')}`);
  const jobb = join(mapp, 'cache', 'jobb');
  for (const id of existsSync(jobb) ? readdirSync(jobb) : []) {
    const logg = join(jobb, id, 'stderr.log');
    const text = existsSync(logg) ? readFileSync(logg, 'utf8').trim() : '';
    if (text) console.log(`--- jobbet ${id} ---\n${text.split('\n').slice(-30).join('\n')}`);
  }
});

test.afterAll(async () => {
  if (r && r.exitCode === null) {
    const slut = new Promise((ok) => r!.once('exit', ok));
    r.kill('SIGTERM');
    await Promise.race([slut, new Promise((ok) => setTimeout(ok, 5000))]);
  }
  if (mapp) await rm(mapp, { recursive: true, force: true });
});

/** Öppnar adressen med nyckeln: servern sätter kakan och skickar vidare till /. CARTO:s rutor blir tomma bilder. */
async function oppna(page: Page) {
  await cartoTom(page);
  await page.goto(adress);
  await expect(page).toHaveURL(/127\.0\.0\.1:\d+\/(#.*)?$/);
}

const rader = (page: Page) => page.locator('tbody tr');
const raden = (page: Page, titel: string) => rader(page).filter({ has: page.getByRole('link', { name: titel, exact: true }) });

/** Väljer en fil i filbläddraren: mapparna i tur och ordning, sedan filen. */
async function valjFil(page: Page, mappar: string[], fil: RegExp) {
  await page.getByRole('button', { name: 'Välj fil', exact: true }).click();
  const dialog = page.getByRole('dialog');
  await expect(dialog).toBeVisible();
  for (const m of mappar) await dialog.getByRole('button', { name: m, exact: true }).click();
  await dialog.getByRole('button', { name: fil }).click();
  await expect(dialog).toHaveCount(0);
}

function git(...args: string[]): string {
  return execFileSync('git', ['--git-dir', join(mapp, 'origin.git'), ...args], { encoding: 'utf8' });
}

test('ny karta: en fil med svenska tecken förhandsvisas med Range, sparas som utkast och publiceras', async ({ page }) => {
  // Förhandsvisningens filer, som kartan läser med Range från servern.
  const filsvar: { status: number; range: string | undefined; innehall: string | undefined }[] = [];
  page.on('response', async (s) => {
    if (!new URL(s.url()).pathname.startsWith('/forhandsvisning/')) return;
    try {
      filsvar.push({ status: s.status(), range: (await s.request().allHeaders()).range, innehall: (await s.allHeaders())['content-range'] });
    } catch {
      // Sidan stängdes medan huvudena lästes (testets slut).
    }
  });

  // Bakgrundskartans rutor (OpenStreetMap) begärs med sidans ursprung som Referer, fast servern
  // annars säger no-referrer.
  const referer: (string | undefined)[] = [];
  page.on('request', async (q) => {
    if (q.url().startsWith('https://tile.openstreetmap.org/')) referer.push((await q.allHeaders()).referer);
  });

  await oppna(page);
  await expect(page.getByRole('heading', { level: 1, name: 'Kartor' })).toBeVisible();
  // Källfilerna hashas först (Kontrolleras), sedan läses listan om. Grunden skrevs vid starten.
  await expect(raden(page, TORSK)).toContainText('Publicerad', { timeout: 30_000 });
  expect(existsSync(join(mapp, 'data', '.fiskkartor-grund'))).toBe(true);
  await expect(page.getByRole('status').filter({ hasText: 'Inga ändringar väntar på att skickas' })).toBeVisible();
  await expect(raden(page, GADDA)).toContainText('Utkast');
  expect(await granska(page)).toEqual([]);

  await page.getByRole('link', { name: 'Ny karta', exact: true }).click();
  await expect(page.getByRole('heading', { level: 1, name: 'Ny karta' })).toBeVisible();
  // Mappen och filen har svenska tecken och mellanslag, och NFD-namn på disken (som från en Mac).
  await valjFil(page, ['NMK Trål'], /^Gädda uppväxt\.tif/);
  const filen = page.getByRole('region', { name: 'Filen' });
  await expect(filen).toContainText('Gädda uppväxt.tif');
  await expect(filen.getByText('SWEREF 99 TM (EPSG:3006)', { exact: true })).toBeVisible({ timeout: 30_000 });
  await expect(filen).toContainText('5 och 10');

  // Förhandsvisningen: portalens karta läser COG-filen från servern med Range.
  await vantaKarta(page);
  await expect.poll(() => filsvar.some((s) => s.status === 206 && !!s.range && /^bytes \d+-\d+\/\d+$/.test(s.innehall ?? ''))).toBe(true);
  await expect.poll(() => referer.length).toBeGreaterThan(0);
  expect(new Set(referer)).toEqual(new Set([`${new URL(page.url()).origin}/`]));
  expect(filsvar.filter((s) => s.status >= 400)).toEqual([]);
  await expect(page.getByTestId('legend')).toContainText('Mycket viktigt');

  // Förslagen ur filnamnet och från den andra gäddkartan; resten fylls i.
  await expect(page.getByLabel('Art', { exact: true })).toHaveValue('Gädda');
  await expect(page.locator('#falt-klasser-forslag')).toBeVisible();
  await page.getByLabel('Titel', { exact: true }).fill(NY_TITEL);
  await page.getByLabel('Id', { exact: true }).fill(NY_ID);
  await page.getByLabel('År', { exact: true }).fill('2024');
  await page.getByLabel('Citering').fill('Florin m fl 2024');
  const publicera = page.getByRole('button', { name: 'Publicera', exact: true });
  await expect(publicera).toBeEnabled();
  expect(await granska(page)).toEqual([]);

  await page.getByRole('button', { name: 'Spara utkast' }).click();
  await expect(page.getByText('Utkastet är sparat.')).toBeVisible();
  await expect(page).toHaveURL(new RegExp(`#/karta/${NY_ID}$`));
  await expect(page.getByText('Utkast', { exact: true })).toBeVisible();

  await publicera.click();
  await expect(page.getByRole('progressbar', { name: 'Publicerar' })).toBeVisible();
  const klart = page.getByText('Kartan är publicerad (version 1). Den syns på webbplatsen när du har skickat ändringarna.');
  await expect(klart).toBeVisible({ timeout: 90_000 });
  await expect(page.getByText('Inte skickad', { exact: true })).toBeVisible();
  await expect(page.getByLabel('Id', { exact: true })).toHaveAttribute('readonly', '');

  // Kartlistan visar den nya kartan.
  await page.getByRole('navigation', { name: 'Redigering' }).getByRole('link', { name: 'Kartor' }).click();
  await expect(raden(page, NY_TITEL)).toContainText('Inte skickad');
  await expect(raden(page, NY_TITEL)).toContainText('v1');
  await expect(raden(page, NY_TITEL)).toContainText(NY_ID);
  expect(await granska(page)).toEqual([]);
});

test('ändra fält i två kartor: förhandsvisningen visar ändringarna och listan följer med', async ({ page }) => {
  await oppna(page);
  await expect(raden(page, TORSK)).toContainText('Publicerad', { timeout: 30_000 });
  await page.getByRole('checkbox', { name: `Markera ${TORSK}`, exact: true }).check();
  await page.getByRole('checkbox', { name: `Markera ${GADDA}`, exact: true }).check();
  await page.getByRole('region', { name: 'Markerade kartor' }).getByRole('link', { name: 'Ändra fält' }).click();
  await expect(page.getByRole('heading', { level: 1, name: 'Ändra fält i 2 kartor' })).toBeVisible();
  await expect(page.getByLabel('Projekt', { exact: true })).toHaveAccessibleDescription('NMK Ryssja (alla 2)');

  await page.getByLabel('Projekt', { exact: true }).fill(PROJEKT);
  await page.getByLabel('År', { exact: true }).fill('2022');
  await page.getByRole('button', { name: 'Förhandsvisa ändringar' }).click();
  await expect(page.getByRole('heading', { level: 2, name: 'Förhandsvisning: 4 ändringar i 2 kartor' })).toBeVisible();
  const tabell = page.getByRole('table', { name: /Ändringar/ });
  await expect(tabell.locator('tbody tr')).toHaveCount(4);
  const torsk = tabell.locator('tbody tr').filter({ hasText: TORSK });
  await expect(torsk.filter({ hasText: 'Projekt' }).locator('del')).toHaveText('NMK Ryssja');
  await expect(torsk.filter({ hasText: 'Projekt' })).toContainText(PROJEKT);
  await expect(torsk.filter({ hasText: 'År' }).locator('del')).toHaveText('2021');
  await expect(tabell.locator('tbody tr').filter({ hasText: GADDA }).filter({ hasText: 'År' }).locator('del')).toHaveText('2020');
  expect(await granska(page)).toEqual([]);

  await page.getByRole('button', { name: 'Spara ändringar i 2 kartor' }).click();
  await expect(page.getByRole('heading', { level: 2, name: 'Ändringarna är sparade' })).toBeVisible();
  await expect(page.getByText('2 kartor ändrades.')).toBeVisible();
  await page.getByRole('link', { name: 'Till kartlistan' }).click();

  await expect(raden(page, TORSK)).toContainText(PROJEKT);
  await expect(raden(page, TORSK)).toContainText('2022');
  // Den publicerade kartans text skiljer sig nu från den publicerade versionen.
  await expect(raden(page, TORSK)).toContainText('Ändrad');
  await expect(raden(page, GADDA)).toContainText(PROJEKT);
  await expect(raden(page, GADDA)).toContainText('2022');
  await expect(raden(page, GADDA)).toContainText('Utkast');
  await expect(raden(page, NY_TITEL)).toContainText('NMK Ryssja');
  await expect(raden(page, NY_TITEL)).toContainText('Inte skickad');
});

test('arter: en ny silhuett laddas upp och sparas för en art som saknar silhuett', async ({ page }) => {
  await oppna(page);
  await page.getByRole('navigation', { name: 'Redigering' }).getByRole('link', { name: 'Arter' }).click();
  await expect(page.getByRole('heading', { level: 1, name: 'Arter' })).toBeVisible();
  const lista = page.getByRole('list', { name: 'Arter i katalogen' });
  const gadda = lista.getByRole('listitem').filter({ hasText: 'Gädda' });
  await expect(gadda).toContainText('Saknar silhuett');
  // Den första arten utan silhuett är vald.
  await expect(page.getByRole('heading', { level: 2, name: 'Gädda' })).toBeVisible();
  await expect(page.getByText('Ny art i 2 kartor.')).toBeVisible();

  await page.getByLabel('Välj bilden från Artfakta').setInputFiles({ name: 'Gädda.png', mimeType: 'image/png', buffer: png() });
  const kontroll = page.getByRole('group', { name: 'Kontroll av bilden' });
  await expect(kontroll).toBeVisible({ timeout: 30_000 });
  await expect(kontroll.getByRole('listitem').first()).toHaveText(/Ok:\sBakgrunden är vit och skildes från fisken/);
  await expect(page.getByRole('img', { name: 'Silhuetten som gjordes av bilden' })).toBeVisible();
  expect(await granska(page)).toEqual([]);

  await page.getByRole('button', { name: 'Spara silhuetten' }).click();
  await expect(page.getByText('Silhuetten för Gädda är sparad. Den syns i listan och ändringen väntar på att skickas.')).toBeVisible();
  await expect(gadda.getByRole('img', { name: 'Silhuett av Gädda' })).toBeVisible();
  await expect(gadda).not.toContainText('Saknar silhuett');
  const json = JSON.parse(readFileSync(join(mapp, 'repo', 'webb', 'src', 'assets', 'arter', 'silhuetter.json'), 'utf8'));
  expect(Object.keys(json)).toEqual(['Gädda', 'Torsk']);
});

test('skicka: origin får grenen data med kartan och main den nya raden i katalog.csv', async ({ page }) => {
  await oppna(page);
  await expect(page.getByRole('status').filter({ hasText: /ändringar är inte skickade/ })).toBeVisible();
  await page.getByRole('button', { name: 'Skicka till webbplatsen' }).click();
  const dialog = page.getByRole('dialog', { name: 'Skicka till webbplatsen' });
  await expect(dialog).toContainText('Det här skickas till webbplatsen:');
  await expect(dialog.getByRole('listitem').filter({ hasText: /^Kartor \(1\)/ })).toContainText(NY_TITEL);
  await expect(dialog.getByRole('listitem').filter({ hasText: /^Katalogen$/ })).toBeVisible();
  await expect(dialog.getByRole('listitem').filter({ hasText: /^Silhuetter/ })).toContainText('Gädda');
  expect(await granska(page)).toEqual([]);

  await dialog.getByRole('button', { name: 'Skicka', exact: true }).click();
  await expect(dialog.getByRole('progressbar', { name: 'Skickar till webbplatsen' })).toBeVisible();
  await expect(dialog.getByRole('status').filter({ hasText: /^Klart$/ })).toBeVisible({ timeout: 90_000 });
  expect(await granska(page)).toEqual([]);
  await dialog.getByRole('button', { name: 'Stäng' }).click();
  await expect(page.getByRole('status').filter({ hasText: 'Inga ändringar väntar på att skickas' })).toBeVisible();
  await expect(raden(page, NY_TITEL)).toContainText('Publicerad', { timeout: 30_000 });

  // Grenen data i origin har kartan, och main har katalogen med den nya raden och ändringarna.
  const data = JSON.parse(git('show', 'data:katalog/katalog.json'));
  const post = data.kartor.find((k: { id: string }) => k.id === NY_ID);
  expect(post).toMatchObject({ id: NY_ID, titel: NY_TITEL, aktuellVersion: 1 });
  const filer = git('ls-tree', '-r', '--name-only', 'data').split('\n');
  expect(filer.some((f) => f.includes(`/${NY_ID}/v1/`) && f.endsWith('.tif'))).toBe(true);
  const csv = git('show', 'main:katalog/katalog.csv');
  const nyRad = csv.split('\n').find((l) => l.includes(NY_ID));
  expect(nyRad).toBeDefined();
  expect(nyRad).toContain(NY_TITEL);
  expect(csv.split('\n').filter((l) => l.includes(PROJEKT))).toHaveLength(2);
  expect(Object.keys(JSON.parse(git('show', 'main:webb/src/assets/arter/silhuetter.json')))).toContain('Gädda');

  // Inget gick till GitHub (gh anropades aldrig), och inget hamnade i användarens egna R-mappar.
  expect(existsSync(join(mapp, 'gh-anrop.txt'))).toBe(false);
  for (const m of ['r-config', 'r-cache', 'r-data']) {
    expect(existsSync(join(mapp, m)) ? readdirSync(join(mapp, m)) : []).toEqual([]);
  }
});

// Ny omgång: två kopior av torskrastret i en mapp med å i namnet. Den ena raden får titel och livsmiljö ur en
// Excelfil (gjord med R), och båda publiceras tillsammans.
const OMGANG = 'Omgång 2025';
const LEK = 'Torsk_lek_vastkusten_2025.tif';
const VUXEN = 'Torsk_vuxen_vastkusten_2025.tif';
const LEK_TITEL = 'Torsk lek västkusten (tabell)';

/** Skriver en Excelfil med R (writexl) och ger sökvägen. */
function excel(namn: string, rader: Record<string, string>[]): string {
  const fil = join(mapp, namn);
  const kolumner = Object.keys(rader[0]);
  const df = kolumner.map((k) => `${k} = c(${rader.map((r) => JSON.stringify(r[k])).join(', ')})`).join(', ');
  execFileSync('Rscript', ['-e', `writexl::write_xlsx(data.frame(${df}, check.names = FALSE), ${JSON.stringify(fil)})`], {
    env: { ...process.env, LANG: 'C.UTF-8' },
  });
  return fil;
}

/** Väljer alla filer i en mapp i filbläddraren för flera filer. `fil` är en av filerna i mappen. */
async function valjMapp(page: Page, namn: string, fil: string, antal: number) {
  await page.getByRole('button', { name: 'Välj filer', exact: true }).click();
  const dialog = page.getByRole('dialog', { name: 'Välj de klassade filerna' });
  await dialog.getByRole('button', { name: namn, exact: true }).click();
  // Vänta på mappens lista: Markera alla gäller filerna som visas.
  await expect(dialog.getByRole('checkbox', { name: new RegExp(`^${fil.replace(/\./g, '\\.')}`) })).toBeVisible();
  await dialog.getByRole('button', { name: 'Markera alla filer i mappen' }).click();
  await dialog.getByRole('button', { name: `Välj ${antal} filer` }).click();
  await expect(dialog).toHaveCount(0);
}

const fot = (page: Page) => page.getByRole('region', { name: 'Kontrollera och publicera' });

async function fyllFranExcel(page: Page, fil: string) {
  const val = page.waitForEvent('filechooser');
  await page.getByRole('button', { name: 'Fyll i från Excel' }).click();
  await (await val).setFiles(fil);
}

test('ny omgång: två filer, en rad ur Excel, publiceras tillsammans', async ({ page }) => {
  const filrot = join(mapp, 'filrot');
  mkdirSync(join(filrot, OMGANG));
  for (const f of [LEK, VUXEN]) copyFileSync(join(filrot, 'Torsk större än 20 cm_uppväxt.tif'), join(filrot, OMGANG, f));
  const tabell = excel('omgang.xlsx', [{ fil_klassad: `${OMGANG}/${LEK}`, titel: LEK_TITEL, livsmiljo: 'Pelagisk' }]);

  await oppna(page);
  await page.getByRole('link', { name: 'Ny omgång', exact: true }).click();
  await expect(page.getByRole('heading', { level: 1, name: 'Ny omgång' })).toBeVisible();
  await valjMapp(page, OMGANG, LEK, 2);
  await expect(page.getByRole('heading', { level: 1, name: 'Ny omgång: 2 filer' })).toBeVisible();
  await page.getByLabel('Projekt', { exact: true }).selectOption(PROJEKT);
  await page.getByLabel('Källa', { exact: true }).fill('Nationell marin kartering (Trål)');
  await page.getByLabel('Citering').fill('Florin m fl 2025');
  await page.getByRole('button', { name: 'Fortsätt' }).click();
  await expect(page.locator('tbody tr')).toHaveCount(2);
  // Förslagen ur filnamnen (art, livsstadium, år) och miniatyrerna från den riktiga servern.
  await expect(page.getByLabel(`Art för ${LEK}`)).toHaveValue('Torsk');
  await expect(page.getByLabel(`Livsstadium för ${VUXEN}`)).toHaveValue('Vuxen');
  await expect(page.getByLabel(`År för ${LEK}`)).toHaveValue('2025');
  await expect(page.locator('tbody tr').first().locator('img')).toBeVisible({ timeout: 60_000 });

  await fyllFranExcel(page, tabell);
  await expect(page.getByRole('status').filter({ hasText: 'Tabellen' })).toContainText('Tabellen fyllde i uppgifter för 1 karta.');
  await expect(page.getByLabel(LEK, { exact: true })).toHaveValue(LEK_TITEL);

  const publicera = fot(page).getByRole('button', { name: 'Publicera 2 kartor' });
  await expect(publicera).toBeEnabled({ timeout: 60_000 });
  expect(await granska(page)).toEqual([]);
  await publicera.click();
  const utfall = fot(page).getByRole('status').filter({ hasText: 'publicerade' });
  await expect(utfall).toContainText('2 kartor är publicerade.', { timeout: 120_000 });

  // Raderna står i katalogen (csv:n skrivs med Excelfilen) och kartorna i dataträdet.
  const csv = readFileSync(join(mapp, 'repo', 'katalog', 'katalog.csv'), 'utf8');
  const lek = csv.split('\n').find((l) => l.includes(LEK_TITEL));
  expect(lek).toContain('Pelagisk');
  expect(lek).toContain('Florin m fl 2025');
  expect(lek).toContain(PROJEKT);
  expect(csv.split('\n').filter((l) => l.includes(`${OMGANG}/`))).toHaveLength(2);
  const data = JSON.parse(readFileSync(join(mapp, 'data', 'katalog', 'katalog.json'), 'utf8'));
  expect(data.kartor.map((k: { titel: string }) => k.titel)).toContain(LEK_TITEL);
  expect(data.kartor).toHaveLength(4);

  await page.getByRole('navigation', { name: 'Redigering' }).getByRole('link', { name: 'Kartor' }).click();
  await expect(raden(page, LEK_TITEL)).toContainText('Inte skickad');
});

test('börja om: de nya kartorna sparas i en Excelfil när någon annan har skickat, och läses in igen', async ({ page }) => {
  // Någon annan skickar till main från en egen klon (med testmiljöns tomma git-inställningar).
  const env = { ...process.env, GIT_CONFIG_GLOBAL: join(mapp, 'gitconfig'), GIT_CONFIG_NOSYSTEM: '1' };
  const annan = join(mapp, 'annan');
  execFileSync('git', ['clone', '--quiet', join(mapp, 'origin.git'), annan], { env });
  writeFileSync(join(annan, 'README.md'), 'fiskkartor\nändrad av någon annan\n');
  execFileSync('git', ['-C', annan, '-c', 'user.name=Annan', '-c', 'user.email=annan@example.org', 'commit', '--quiet', '-am', 'annan'], { env });
  execFileSync('git', ['-C', annan, 'push', '--quiet', 'origin', 'HEAD:main'], { env });

  await oppna(page);
  await page.getByRole('button', { name: 'Skicka till webbplatsen' }).click();
  const dialog = page.getByRole('dialog', { name: 'Skicka till webbplatsen' });
  await expect(dialog).toContainText('Någon annan har skickat till main. Börja om från deras version.');
  await expect(dialog.getByRole('button', { name: 'Skicka', exact: true })).toBeDisabled();
  expect(await granska(page)).toEqual([]);

  await dialog.getByRole('button', { name: 'Börja om från deras version' }).click();
  const sparat = dialog.getByRole('status').filter({ hasText: 'Dina egna ändringar är sparade' });
  await expect(sparat).toBeVisible({ timeout: 90_000 });
  const kopior = join(mapp, 'mina-andringar');
  const xlsx = readdirSync(kopior).filter((f) => f.endsWith('.xlsx'));
  expect(xlsx).toHaveLength(1);
  await expect(sparat).toContainText(xlsx[0]);
  expect(await granska(page)).toEqual([]);

  // Deras version: README från main, katalogen och dataträdet utan omgångens kartor, det gamla trädet kvar.
  expect(readFileSync(join(mapp, 'repo', 'README.md'), 'utf8')).toContain('ändrad av någon annan');
  expect(readFileSync(join(mapp, 'repo', 'katalog', 'katalog.csv'), 'utf8')).not.toContain(LEK_TITEL);
  expect(readdirSync(mapp).some((f) => f.startsWith('data-gammal-'))).toBe(true);
  const titlar = () => JSON.parse(readFileSync(join(mapp, 'data', 'katalog', 'katalog.json'), 'utf8')).kartor.map((k: { titel: string }) => k.titel);
  expect(titlar()).not.toContain(LEK_TITEL);
  await dialog.getByRole('button', { name: 'Stäng' }).click();

  // De nya kartorna läses in igen ur Excelfilen i Ny omgång och publiceras.
  await page.getByRole('link', { name: 'Ny omgång', exact: true }).click();
  await valjMapp(page, OMGANG, LEK, 2);
  // Projekt, källa och citering kommer ur Excelfilen; de gemensamma uppgifterna lämnas tomma.
  await expect(page.getByRole('heading', { level: 1, name: 'Ny omgång: 2 filer' })).toBeVisible();
  await page.getByRole('button', { name: 'Fortsätt' }).click();
  await expect(page.locator('tbody tr')).toHaveCount(2);
  await fyllFranExcel(page, join(kopior, xlsx[0]));
  await expect(page.getByRole('status').filter({ hasText: 'Tabellen' })).toContainText('Tabellen fyllde i uppgifter för 2 kartor.');
  await expect(page.getByLabel(LEK, { exact: true })).toHaveValue(LEK_TITEL);
  const publicera = fot(page).getByRole('button', { name: 'Publicera 2 kartor' });
  await expect(publicera).toBeEnabled({ timeout: 60_000 });
  await publicera.click();
  await expect(fot(page).getByRole('status').filter({ hasText: 'publicerade' })).toContainText('2 kartor är publicerade.', { timeout: 120_000 });
  const lek = readFileSync(join(mapp, 'repo', 'katalog', 'katalog.csv'), 'utf8').split('\n').find((l) => l.includes(LEK_TITEL));
  expect(lek).toContain('Pelagisk');
  expect(lek).toContain(PROJEKT);
  expect(titlar()).toContain(LEK_TITEL);
});
