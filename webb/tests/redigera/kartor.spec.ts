// Kartlistan: rader med status, sökning, filter, markering och massåtgärder.
import { expect, test } from '@playwright/test';
import { KATALOG_KOLUMNER, type KartRad, type Rad, type Status } from '../../src/redigera/api';
import { foljd, granska, jobbForlopp, startaRedigering, svar, type Fraga, type Redigering } from './hjalp';

let r: Redigering | undefined;
test.afterEach(async () => {
  await r?.stang();
  r = undefined;
});

type Delar = Partial<Rad> & { id: string; titel: string };
function kartrad(delar: Delar, status: Status = 'publicerad', version: number | null = 1): KartRad {
  const rad = Object.fromEntries(KATALOG_KOLUMNER.map((k) => [k, null])) as Rad;
  Object.assign(rad, { visas: 'ja', projekt: 'NMK', ar: '2021', ...delar });
  return { rad, status, fel: [], version };
}

const KARTOR = [
  kartrad({ id: 'torsk-uppvaxt', titel: 'Torsk uppväxt ostkusten', art: 'Torsk', livsstadium: 'uppväxt', ar: '2025', visas: 'utkast' }, 'utkast', null),
  kartrad({ id: 'abborre-lek', titel: 'Abborre lek ostkusten', art: 'Abborre', projekt: 'PanBalticScope' }),
  kartrad({ id: 'gadda-uppvaxt', titel: 'Gädda uppväxt ostkusten', art: 'Gädda' }, 'andrad', 2),
  kartrad({ id: 'lyrtorsk', titel: 'Lyrtorsk uppväxt västkusten', art: 'Lyrtorsk' }, 'fel'),
  kartrad({ id: 'hummer', titel: 'Hummer uppväxt västkusten', art: 'Hummer', visas: 'nej' }, 'dold'),
  kartrad({ id: 'kolja', titel: 'Kolja vuxen västkusten', art: 'Kolja', projekt: 'PanBalticScope' }, 'kontrolleras', null),
];

const kartor = (rader: KartRad[] = KARTOR) => ({ kartor: rader, jobb: null });
const rader = (page: import('@playwright/test').Page) => page.locator('tbody tr');

async function oppna(page: import('@playwright/test').Page, extra: Parameters<typeof startaRedigering>[1] = {}) {
  r = await startaRedigering(page, { 'GET /api/kartor': kartor(), ...extra });
  await page.goto(r.adress);
  await expect(page.getByRole('heading', { level: 1, name: 'Kartor' })).toBeVisible();
}

test('kartlistan visar rader med status, art och version', async ({ page }) => {
  await oppna(page);
  // Dolda kartor visas inte som standard; resten är sorterade på titel.
  await expect(rader(page)).toHaveCount(5);
  await expect(rader(page).nth(0)).toContainText('Abborre lek ostkusten');
  await expect(rader(page).nth(0)).toContainText('abborre-lek');
  await expect(rader(page).nth(0)).toContainText('PanBalticScope');
  await expect(rader(page).nth(0)).toContainText('v1');
  await expect(rader(page).nth(0)).toContainText('Publicerad');
  await expect(rader(page).nth(1)).toContainText('Ändrad');
  await expect(rader(page).nth(1)).toContainText('v2');
  await expect(rader(page).filter({ hasText: 'Torsk uppväxt ostkusten' })).toContainText('Utkast');
  await expect(rader(page).filter({ hasText: 'Torsk uppväxt ostkusten' })).toContainText('–');
  await expect(rader(page).filter({ hasText: 'Lyrtorsk' })).toContainText('Fel i raden');
  await expect(rader(page).filter({ hasText: 'Kolja' })).toContainText('Kontrolleras');
  // Artikonen finns för arter med silhuett men är dold för hjälpmedel.
  await expect(page.getByText('6 kartor, 6 arter')).toBeVisible();
  await expect(page.getByRole('link', { name: 'Abborre lek ostkusten' })).toHaveAttribute('href', '#/karta/abborre-lek');

  // Sökning på titel, id och projekt.
  const sok = page.getByLabel('Sök');
  await sok.fill('gädda');
  await expect(rader(page)).toHaveCount(1);
  // Sökningen bortser från diakritiska tecken, som portalens.
  await sok.fill('gadda');
  await expect(rader(page)).toHaveCount(1);
  await expect(rader(page)).toContainText('Gädda uppväxt ostkusten');
  await sok.fill('VASTKUSTEN');
  await expect(rader(page)).toHaveCount(2);
  await sok.fill('abborre-lek');
  await expect(rader(page)).toHaveCount(1);
  await expect(rader(page)).toContainText('Abborre lek ostkusten');
  await sok.fill('panbaltic');
  await expect(rader(page)).toHaveCount(2);
  await expect(page.getByRole('status').filter({ hasText: '2 kartor matchar' })).toBeAttached();
  await sok.fill('finns inte');
  await expect(rader(page)).toHaveCount(0);
  await expect(page.getByText('Inga kartor matchar sökningen och filtren.')).toBeVisible();
  await page.getByRole('button', { name: 'Rensa sökning och filter' }).click();
  await expect(rader(page)).toHaveCount(5);
  await expect(sok).toHaveValue('');
});

test('filter på projekt och status, och visa dolda', async ({ page }) => {
  await oppna(page);
  await page.getByLabel('Projekt').selectOption('PanBalticScope');
  await expect(rader(page)).toHaveCount(2);
  await page.getByLabel('Projekt').selectOption('');
  await page.getByLabel('Status').selectOption({ label: 'Fel i raden' });
  await expect(rader(page)).toHaveCount(1);
  await expect(rader(page)).toContainText('Lyrtorsk');
  await page.getByLabel('Status').selectOption({ label: 'Alla' });
  await expect(rader(page)).toHaveCount(5);
  await page.getByLabel('Visa dolda kartor').check();
  await expect(rader(page)).toHaveCount(6);
  await expect(rader(page).filter({ hasText: 'Hummer' })).toContainText('Dold');
  await page.getByLabel('Visa dolda kartor').uncheck();
  await expect(rader(page).filter({ hasText: 'Hummer' })).toHaveCount(0);
});

test('markera tre kartor visar Ändra fält och Dölj markerade', async ({ page }) => {
  await oppna(page, {
    'POST /api/dolj': (f: Fraga) => ({
      kartor: (f.json.ids as string[]).map((id) => ({ ...KARTOR.find((k) => k.rad.id === id)!, status: 'inte_skickad', version: 4, rad: { ...KARTOR.find((k) => k.rad.id === id)!.rad, visas: 'nej' } })),
      meddelanden: ['katalog.csv kunde inte skrivas.'],
    }),
  });
  await expect(page.getByRole('region', { name: 'Markerade kartor' })).toHaveCount(0);
  await page.getByRole('checkbox', { name: 'Markera Abborre lek ostkusten' }).check();
  await page.getByRole('checkbox', { name: 'Markera Gädda uppväxt ostkusten' }).check();
  await page.getByRole('checkbox', { name: 'Markera Kolja vuxen västkusten' }).check();
  const falt = page.getByRole('region', { name: 'Markerade kartor' });
  await expect(falt).toContainText('3 kartor markerade');

  // Markeringen finns kvar när filtret ändras.
  await page.getByLabel('Sök').fill('gädda');
  await expect(falt).toContainText('3 kartor markerade');
  await expect(falt).toContainText('2 syns inte');
  await page.getByLabel('Sök').fill('');

  await falt.getByRole('link', { name: 'Ändra fält' }).click();
  await expect(page).toHaveURL(/#\/flera\?ids=abborre-lek,gadda-uppvaxt,kolja$/);
  await page.goBack();

  // Alla markerade syns: ingen fråga.
  await page.getByRole('button', { name: 'Dölj markerade' }).click();
  await expect(page.getByText('Dolda. De försvinner från webbplatsen när du skickar.')).toBeVisible();
  await expect(page.getByRole('alertdialog')).toHaveCount(0);
  expect(r!.fragor('POST', '/api/dolj')[0].json).toEqual({ ids: ['abborre-lek', 'gadda-uppvaxt', 'kolja'] });
  await expect(page.getByText('katalog.csv kunde inte skrivas.')).toBeVisible();
  await expect(page.getByRole('region', { name: 'Markerade kartor' })).toHaveCount(0);
  await page.getByLabel('Visa dolda kartor').check();
  await expect(rader(page).filter({ hasText: 'Abborre lek' })).toContainText('Inte skickad');
  await expect(rader(page).filter({ hasText: 'Abborre lek' })).toContainText('v4');
  await expect(rader(page).filter({ hasText: 'Kolja' })).toContainText('Inte skickad');
});

test('Dölj markerade frågar först när några av de markerade inte syns', async ({ page }) => {
  await oppna(page, {
    'POST /api/dolj': (f: Fraga) => ({
      kartor: (f.json.ids as string[]).map((id) => ({ ...KARTOR.find((k) => k.rad.id === id)!, status: 'inte_skickad', rad: { ...KARTOR.find((k) => k.rad.id === id)!.rad, visas: 'nej' } })),
      meddelanden: [],
    }),
  });
  await page.getByRole('checkbox', { name: 'Markera Abborre lek ostkusten' }).check();
  await page.getByRole('checkbox', { name: 'Markera Gädda uppväxt ostkusten' }).check();
  await page.getByRole('checkbox', { name: 'Markera Kolja vuxen västkusten' }).check();
  await page.getByLabel('Sök').fill('gädda');
  await page.getByRole('button', { name: 'Dölj markerade' }).click();

  const fraga = page.getByRole('alertdialog', { name: 'Dölj markerade kartor?' });
  await expect(fraga).toBeVisible();
  await expect(fraga).toHaveAccessibleDescription('2 av de markerade syns inte nu. Dölj ändå alla 3?');
  await expect(fraga.getByRole('button', { name: 'Dölj inte' })).toBeFocused();
  expect(await granska(page)).toEqual([]);
  await fraga.getByRole('button', { name: 'Dölj inte' }).click();
  await expect(fraga).toHaveCount(0);
  expect(r!.fragor('POST', '/api/dolj')).toHaveLength(0);
  await expect(page.getByRole('region', { name: 'Markerade kartor' })).toContainText('3 kartor markerade');

  await page.getByRole('button', { name: 'Dölj markerade' }).click();
  await page.getByRole('alertdialog').getByRole('button', { name: 'Dölj alla 3' }).click();
  await expect(page.getByText('Dolda. De försvinner från webbplatsen när du skickar.')).toBeVisible();
  expect(r!.fragor('POST', '/api/dolj')).toHaveLength(1);
  expect(r!.fragor('POST', '/api/dolj')[0].json).toEqual({ ids: ['abborre-lek', 'gadda-uppvaxt', 'kolja'] });
});

test('ett 409 från Dölj markerade visas som fel', async ({ page }) => {
  await oppna(page, { 'POST /api/dolj': svar(409, { fel: 'Ett jobb pågår redan. Vänta tills det är klart.' }) });
  await page.getByRole('checkbox', { name: 'Markera Abborre lek ostkusten' }).check();
  await page.getByRole('button', { name: 'Dölj markerade' }).click();
  await expect(page.getByRole('alert')).toContainText('Ett jobb pågår redan');
  await expect(page.getByRole('region', { name: 'Markerade kartor' })).toContainText('1 karta markerad');
  expect(await granska(page)).toEqual([]);
});

test('Ta bort tar bort markerade kartor som aldrig publicerats, efter en fråga', async ({ page }) => {
  await oppna(page, { 'POST /api/ta-bort': (f: Fraga) => ({ borttagna: f.json.ids, meddelanden: [] }) });
  await page.getByRole('checkbox', { name: 'Markera Torsk uppväxt ostkusten' }).check();
  await page.getByRole('checkbox', { name: 'Markera Kolja vuxen västkusten' }).check();
  await page.getByRole('region', { name: 'Markerade kartor' }).getByRole('button', { name: 'Ta bort' }).click();

  const fraga = page.getByRole('alertdialog', { name: 'Ta bort 2 kartor?' });
  await expect(fraga).toBeVisible();
  await expect(fraga).toHaveAccessibleDescription('Raderna tas bort ur katalogen. Dina rasterfiler rörs inte. Det går inte att ångra.');
  await expect(fraga.getByRole('listitem')).toHaveText(['Kolja vuxen västkusten', 'Torsk uppväxt ostkusten']);
  await expect(fraga.getByRole('button', { name: 'Avbryt' })).toBeFocused();
  expect(await granska(page)).toEqual([]);
  await fraga.getByRole('button', { name: 'Avbryt' }).click();
  expect(r!.fragor('POST', '/api/ta-bort')).toHaveLength(0);

  await page.getByRole('region', { name: 'Markerade kartor' }).getByRole('button', { name: 'Ta bort' }).click();
  await page.getByRole('alertdialog').getByRole('button', { name: 'Ta bort 2' }).click();
  await expect(page.getByText('2 kartor är borttagna ur katalogen. Ändringen följer med när du skickar.')).toBeVisible();
  expect(r!.fragor('POST', '/api/ta-bort')[0].json).toEqual({ ids: ['kolja', 'torsk-uppvaxt'], avenPublicerade: false });
  await expect(rader(page)).toHaveCount(3);
  await expect(rader(page).filter({ hasText: 'Kolja' })).toHaveCount(0);
  await expect(page.getByRole('region', { name: 'Markerade kartor' })).toHaveCount(0);
});

test('Ta bort varnar tydligt när publicerade kartor är med', async ({ page }) => {
  await oppna(page, { 'POST /api/ta-bort': (f: Fraga) => ({ borttagna: f.json.ids, meddelanden: [] }) });
  await page.getByRole('checkbox', { name: 'Markera Abborre lek ostkusten' }).check();
  await page.getByRole('checkbox', { name: 'Markera Kolja vuxen västkusten' }).check();
  await page.getByRole('region', { name: 'Markerade kartor' }).getByRole('button', { name: 'Ta bort' }).click();

  const fraga = page.getByRole('alertdialog', { name: 'Ta bort 2 kartor?' });
  await expect(fraga).toHaveAccessibleDescription(
    '1 av dem är publicerad. Den tas bort från webbplatsen när du skickar, och länkar och citeringar till den slutar fungera. ' +
      'Vill du bara att den inte ska synas, välj Dölj markerade i stället. Dina rasterfiler rörs inte. Det går inte att ångra.',
  );
  await expect(fraga.getByRole('listitem')).toHaveText(['Abborre lek ostkusten (publicerad)', 'Kolja vuxen västkusten']);
  await expect(fraga.getByRole('button', { name: 'Avbryt' })).toBeFocused();
  await fraga.getByRole('button', { name: 'Ta bort, även från webbplatsen' }).click();
  await expect(page.getByText('2 kartor är borttagna ur katalogen. Den publicerade kartan försvinner från webbplatsen när du skickar.')).toBeVisible();
  expect(r!.fragor('POST', '/api/ta-bort')[0].json).toEqual({ ids: ['abborre-lek', 'kolja'], avenPublicerade: true });
  await expect(rader(page).filter({ hasText: 'Abborre lek' })).toHaveCount(0);
});

test('ett fel från Ta bort visas och kartorna står kvar', async ({ page }) => {
  await oppna(page, { 'POST /api/ta-bort': svar(409, { fel: 'Ett jobb pågår redan. Vänta tills det är klart.' }) });
  await page.getByRole('checkbox', { name: 'Markera Kolja vuxen västkusten' }).check();
  await page.getByRole('region', { name: 'Markerade kartor' }).getByRole('button', { name: 'Ta bort' }).click();
  await page.getByRole('alertdialog').getByRole('button', { name: 'Ta bort', exact: true }).click();
  await expect(page.getByRole('alert')).toContainText('Ett jobb pågår redan');
  await expect(rader(page).filter({ hasText: 'Kolja' })).toHaveCount(1);
});

test('markera alla markerar de som matchar filtret', async ({ page }) => {
  await oppna(page);
  const alla = page.getByRole('checkbox', { name: 'Markera alla' });
  await page.getByLabel('Projekt').selectOption('PanBalticScope');
  await alla.check();
  await expect(page.getByRole('region', { name: 'Markerade kartor' })).toContainText('2 kartor markerade');
  await page.getByLabel('Projekt').selectOption('');
  await expect(alla).toHaveJSProperty('indeterminate', true);
  await alla.check();
  await expect(page.getByRole('region', { name: 'Markerade kartor' })).toContainText('5 kartor markerade');
  await page.getByRole('button', { name: 'Avmarkera' }).click();
  await expect(page.getByRole('region', { name: 'Markerade kartor' })).toHaveCount(0);
  await expect(alla).not.toBeChecked();
});

test('Ny karta och Ny omgång leder rätt', async ({ page }) => {
  await oppna(page);
  await page.getByRole('link', { name: 'Ny omgång' }).click();
  await expect(page).toHaveURL(/#\/omgang$/);
  await page.goBack();
  await page.getByRole('link', { name: 'Ny karta' }).click();
  await expect(page).toHaveURL(/#\/ny$/);
});

test('id med mellanslag och å kodas i länkarna', async ({ page }) => {
  await oppna(page, { 'GET /api/kartor': kartor([kartrad({ id: 'gädda lek', titel: 'Gädda lek' }), kartrad({ id: 'b', titel: 'Torsk' })]) });
  await expect(page.getByRole('link', { name: 'Gädda lek' })).toHaveAttribute('href', '#/karta/g%C3%A4dda%20lek');
  await page.getByRole('checkbox', { name: 'Markera alla' }).check();
  await page.getByRole('link', { name: 'Ändra fält' }).click();
  await expect(page).toHaveURL(/#\/flera\?ids=g%C3%A4dda%20lek,b$/);
});

test('högst 50 rader åt gången med Visa fler', async ({ page }) => {
  const manga = Array.from({ length: 91 }, (_, i) => kartrad({ id: `k${String(i).padStart(2, '0')}`, titel: `Karta ${String(i).padStart(2, '0')}` }));
  await oppna(page, { 'GET /api/kartor': kartor(manga) });
  await expect(rader(page)).toHaveCount(50);
  await expect(page.locator('caption')).toContainText('Visar 50 av 91 kartor, sorterade på titel');
  await page.getByRole('button', { name: 'Visa fler' }).click();
  await expect(rader(page)).toHaveCount(91);
  await expect(page.getByRole('button', { name: 'Visa fler' })).toHaveCount(0);
  await expect(page.locator('caption')).toContainText('Visar 91 av 91 kartor');
  // En ny sökning börjar om med 50 rader.
  await page.getByLabel('Sök').fill('Karta');
  await expect(rader(page)).toHaveCount(50);
});

test('inga kartor alls ger ett tomt läge med Ny karta', async ({ page }) => {
  await oppna(page, { 'GET /api/kartor': kartor([]) });
  await expect(page.getByText('Det finns inga kartor än.')).toBeVisible();
  await expect(page.getByRole('link', { name: 'Ny karta' }).first()).toBeVisible();
  await expect(page.locator('table')).toHaveCount(0);
  expect(await granska(page)).toEqual([]);
});

test('kontrolleras visas tills hashjobbet är klart, sedan läses listan på nytt', async ({ page }) => {
  const forsta = kartor([kartrad({ id: 'a', titel: 'Abborre' }, 'kontrolleras')]);
  r = await startaRedigering(page, {
    'GET /api/kartor': foljd({ ...forsta, jobb: 'h1' }, kartor([kartrad({ id: 'a', titel: 'Abborre' }, 'publicerad')])),
    ...jobbForlopp('h1', [{ tillstand: 'pagar', typ: 'hasha', andel: 0.5 }, { tillstand: 'klar', typ: 'hasha', andel: 1 }]),
  });
  await page.goto(r.adress);
  await expect(rader(page).first()).toContainText('Kontrolleras');
  await expect(page.getByRole('region', { name: 'Pågående kontroll' })).toContainText('Kontrollerar källfilerna');
  await expect(rader(page).first()).toContainText('Publicerad', { timeout: 10_000 });
  expect(r.fragor('GET', '/api/kartor')).toHaveLength(2);
  await expect(page.locator('progress')).toHaveCount(0);
});

test('ett fel vid inläsningen visas med Försök igen', async ({ page }) => {
  r = await startaRedigering(page, { 'GET /api/kartor': foljd(svar(500, { fel: 'Katalogen gick inte att läsa.' }), kartor()) });
  await page.goto(r.adress);
  await expect(page.getByRole('alert')).toContainText('Katalogen gick inte att läsa.');
  await page.getByRole('button', { name: 'Försök igen' }).click();
  await expect(rader(page)).toHaveCount(5);
});

test('tabellen har caption och kolumnrubriker', async ({ page }) => {
  await oppna(page);
  await expect(page.locator('table caption')).toContainText('Visar 5 av 5 kartor, sorterade på titel');
  const rubriker = page.locator('thead th[scope="col"]');
  await expect(rubriker).toHaveCount(8);
  await expect(page.getByRole('columnheader', { name: 'Titel och id' })).toBeVisible();
  for (const namn of ['Art', 'Projekt', 'År', 'Version', 'Status']) {
    await expect(page.getByRole('columnheader', { name: namn, exact: true }).first()).toBeVisible();
  }
  await expect(page.getByRole('checkbox', { name: 'Markera alla' })).toBeVisible();
  await expect(page.getByRole('checkbox', { name: 'Markera Abborre lek ostkusten' })).toBeVisible();
});

test('axe utan anmärkningar', async ({ page }) => {
  await oppna(page);
  expect(await granska(page)).toEqual([]);
  await page.getByRole('checkbox', { name: 'Markera alla' }).check();
  await page.getByLabel('Visa dolda kartor').check();
  expect(await granska(page)).toEqual([]);
});
