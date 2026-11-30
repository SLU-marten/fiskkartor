// Ändra flera kartor: nuvarande värden per fält, tomma fält ändras inte, förhandsvisning före och efter, spara.
import { expect, test, type Page } from '@playwright/test';
import { KATALOG_KOLUMNER, type KartRad, type Rad } from '../../src/redigera/api';
import { granska, startaRedigering, svar, type Fraga, type Redigering } from './hjalp';

let r: Redigering | undefined;
test.afterEach(async () => {
  await r?.stang();
  r = undefined;
});

const IDS = Array.from({ length: 12 }, (_, i) => `karta-${i + 1}`);
const kartrad = (id: string, titel: string): KartRad => {
  const rad = Object.fromEntries(KATALOG_KOLUMNER.map((k) => [k, null])) as Rad;
  Object.assign(rad, { id, titel, projekt: 'NMK', visas: 'ja', ar: '2024' });
  return { rad, status: 'publicerad', fel: [], version: 1 };
};
const KARTOR = IDS.map((id, i) => kartrad(id, `Torsk nummer ${i + 1}`));

const SAMMANFATTNING = {
  falt: {
    projekt: [{ varde: 'NMK', antal: 12 }],
    kalla: [{ varde: 'Nationell marin kartering (Trål)', antal: 12 }],
    citering: [{ varde: 'Florin m fl 2024', antal: 12 }],
    ar: [{ varde: '2024', antal: 12 }],
    kontakt: [{ varde: 'SLU-Aqua-fiskkartor@slu.se', antal: 12 }],
    licens: [{ varde: 'CC BY 4.0', antal: 12 }],
    visas: [{ varde: 'ja', antal: 12 }],
    livsmiljo: [
      { varde: 'Demersal (bottennära)', antal: 8 },
      { varde: 'Demersal (Bottennära)', antal: 3 },
      { varde: null, antal: 1 },
    ],
  },
};

const ANDRINGAR = [
  { id: 'karta-1', falt: 'citering', fore: 'Florin m fl 2024', efter: 'Florin m fl 2025' },
  { id: 'karta-1', falt: 'ar', fore: '2024', efter: '2025' },
  { id: 'karta-2', falt: 'citering', fore: 'Florin m fl 2024', efter: 'Florin m fl 2025' },
  { id: 'karta-3', falt: 'ar', fore: null, efter: '2025' },
];

// Som servern: läser bara kroppens `andringar`; utan dem ger förhandsvisningen inga ändringar och sparandet 400.
const forhandsvisa = (f: Fraga) => (f.json?.andringar ? { andringar: ANDRINGAR } : { andringar: [] });
const sparaMock = (f: Fraga) => (f.json?.andringar ? { andringar: ANDRINGAR.slice(0, 3), meddelanden: ['katalog.csv kunde inte skrivas.'] } : svar(400, { fel: 'Inga ändringar att spara.' }));

async function oppna(page: Page, extra: Parameters<typeof startaRedigering>[1] = {}, ids = IDS) {
  r = await startaRedigering(page, {
    'GET /api/kartor': { kartor: KARTOR, jobb: null },
    'POST /api/flera/sammanfatta': SAMMANFATTNING,
    ...extra,
  });
  await page.goto(`${r.adress}#/flera?ids=${ids.map(encodeURIComponent).join(',')}`);
  await expect(page.getByRole('heading', { level: 1, name: 'Ändra fält i 12 kartor' })).toBeVisible();
}

test('fälten visar nuvarande värden', async ({ page }) => {
  await oppna(page);
  expect(r!.fragor('POST', '/api/flera/sammanfatta')[0].json).toEqual({ ids: IDS });
  // Ett värde: "NMK (alla 12)", kopplat till fältets ruta.
  const projekt = page.getByLabel('Projekt', { exact: true });
  await expect(projekt).toHaveAttribute('placeholder', 'Behåll som det är');
  const nu = await projekt.getAttribute('aria-describedby');
  await expect(page.locator(`[id="${nu}"]`)).toHaveText('NMK (alla 12)');
  await expect(page.getByLabel('Licens', { exact: true })).toHaveAccessibleDescription('CC BY 4.0 (alla 12)');
  await expect(page.getByLabel('Visas på webbplatsen')).toHaveAccessibleDescription('Ja (alla 12)');

  // Flera värden: "3 olika värden", som går att fälla ut till en lista med antal.
  const liv = page.getByLabel('Livsmiljö', { exact: true });
  const sammanfattning = page.getByText('3 olika värden');
  await expect(sammanfattning).toBeVisible();
  await expect(page.getByRole('listitem').filter({ hasText: 'Demersal' })).toHaveCount(0);
  await sammanfattning.click();
  await expect(page.getByRole('listitem').filter({ hasText: /^Demersal \(bottennära\) \(8\)$/ })).toBeVisible();
  await expect(page.getByRole('listitem').filter({ hasText: /^Demersal \(Bottennära\)/ })).toContainText('(3)');
  await expect(page.getByRole('listitem').filter({ hasText: 'tomt' })).toContainText('1');
  await expect(liv).toBeEmpty();

  // De markerade kartorna listas med titel.
  await expect(page.getByRole('heading', { level: 2, name: 'Markerade kartor' })).toBeVisible();
  await expect(page.getByText('Torsk nummer 1', { exact: true })).toBeVisible();
  await expect(page.getByText('och 4 till')).toBeVisible();
});

test('tomt fält ändras inte, och förhandsvisningen listar före och efter', async ({ page }) => {
  await oppna(page, { 'POST /api/flera/forhandsvisa': forhandsvisa });
  // Utan ifyllda fält finns inget att förhandsvisa.
  await expect(page.getByRole('button', { name: 'Förhandsvisa ändringar' })).toBeDisabled();
  await page.getByLabel('Citering').fill('Florin m fl 2025');
  await page.getByLabel('År', { exact: true }).fill('2025');
  await page.getByLabel('Visas på webbplatsen').selectOption('');
  await page.getByRole('button', { name: 'Förhandsvisa ändringar' }).click();

  const preview = page.getByRole('heading', { level: 2, name: 'Förhandsvisning: 4 ändringar i 3 kartor' });
  await expect(preview).toBeVisible();
  await expect(preview).toBeFocused();
  // Bara de ifyllda fälten skickas.
  expect(r!.fragor('POST', '/api/flera/forhandsvisa')[0].json).toEqual({ ids: IDS, andringar: { citering: 'Florin m fl 2025', ar: '2025' } });

  const tabell = page.getByRole('table', { name: /Ändringar/ });
  await expect(tabell.getByRole('columnheader')).toHaveText(['Karta', 'Fält', 'Före', 'Efter']);
  const rader = tabell.locator('tbody tr');
  await expect(rader).toHaveCount(4);
  await expect(rader.nth(0)).toContainText('Torsk nummer 1');
  await expect(rader.nth(0)).toContainText('Citering');
  await expect(rader.nth(0).locator('del')).toHaveText('Florin m fl 2024');
  await expect(rader.nth(0)).toContainText('Florin m fl 2025');
  await expect(rader.nth(3)).toContainText('Torsk nummer 3');
  await expect(rader.nth(3).locator('del')).toHaveText('tomt');
  await expect(page.getByRole('button', { name: 'Spara ändringar i 3 kartor' })).toBeEnabled();
  expect(await granska(page)).toEqual([]);

  // Ändras ett fält efter förhandsvisningen gäller den inte längre: Spara kräver en ny.
  await page.getByLabel('År', { exact: true }).fill('2026');
  await expect(preview).toHaveCount(0);
  await expect(page.getByRole('button', { name: /Spara ändringar/ })).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Förhandsvisa ändringar' })).toBeEnabled();
});

test('förhandsvisning utan skillnader och fel från servern', async ({ page }) => {
  await oppna(page, { 'POST /api/flera/forhandsvisa': svar(400, { fel: 'År måste vara ett årtal.' }) });
  await page.getByLabel('År', { exact: true }).fill('abc');
  await page.getByRole('button', { name: 'Förhandsvisa ändringar' }).click();
  await expect(page.getByRole('alert')).toContainText('År måste vara ett årtal.');
  expect(await granska(page)).toEqual([]);

  r!.satt('POST /api/flera/forhandsvisa', { andringar: [] });
  await page.getByLabel('År', { exact: true }).fill('2024');
  await page.getByRole('button', { name: 'Förhandsvisa ändringar' }).click();
  await expect(page.getByRole('alert')).toHaveCount(0);
  await expect(page.getByText('Ingen karta skulle ändras. De har redan de här värdena.')).toBeVisible();
  await expect(page.getByRole('button', { name: /Spara ändringar/ })).toHaveCount(0);
});

test('utkast behåller Visas, och förhandsvisningen säger det', async ({ page }) => {
  const text = 'Torsk nummer 2 är ett utkast, så Visas ändras inte för den. Ett utkast får Visas ja eller nej när det publiceras från kartans egen sida.';
  await oppna(page, {
    'POST /api/flera/forhandsvisa': { andringar: [{ id: 'karta-1', falt: 'visas', fore: 'ja', efter: 'nej' }], meddelanden: [text] },
  });
  await page.getByLabel('Visas på webbplatsen').selectOption('nej');
  await page.getByRole('button', { name: 'Förhandsvisa ändringar' }).click();
  await expect(page.getByRole('heading', { level: 2, name: /Förhandsvisning: 1 ändring/ })).toBeVisible();
  await expect(page.getByText(text)).toBeVisible();
  expect(await granska(page)).toEqual([]);

  // Bara utkast valda: ingen ändring, och texten säger inte att kartorna redan har värdet.
  r!.satt('POST /api/flera/forhandsvisa', { andringar: [], meddelanden: [text] });
  await page.getByLabel('Visas på webbplatsen').selectOption('ja');
  await page.getByRole('button', { name: 'Förhandsvisa ändringar' }).click();
  await expect(page.getByText('Ingen karta skulle ändras.')).toBeVisible();
  await expect(page.getByText('De har redan de här värdena.')).toHaveCount(0);
  await expect(page.getByText(text)).toBeVisible();
});

test('titel, id och filer finns inte bland fälten', async ({ page }) => {
  await oppna(page);
  const namn = ['Titel', 'Id', 'Klassad fil', 'Kontinuerlig fil'];
  for (const n of namn) await expect(page.getByLabel(n, { exact: true })).toHaveCount(0);
  // Inte heller bland fälten som kan läggas till.
  const alternativ = await page.getByLabel('Ändra ett fält till').locator('option').allTextContents();
  expect(alternativ).toContain('Havsområde');
  for (const n of namn) expect(alternativ).not.toContain(n);
  await expect(page.getByText('Titel, id och filer ändras en karta i taget.')).toBeVisible();

  // Ett tillagt fält får en ruta med nuvarande värden.
  await page.getByLabel('Ändra ett fält till').selectOption({ label: 'Havsområde' });
  await expect(page.getByLabel('Havsområde', { exact: true })).toBeFocused();
  await expect(page.getByLabel('Havsområde', { exact: true })).toHaveAccessibleDescription('tomt (alla 12)');
  expect(await page.getByLabel('Ändra ett fält till').locator('option').allTextContents()).not.toContain('Havsområde');
});

test('Spara ändringar i N kartor sparar och leder tillbaka till kartlistan', async ({ page }) => {
  let fordrojning: () => void = () => {};
  const vantar = new Promise<void>((klar) => (fordrojning = klar));
  await oppna(page, {
    'POST /api/flera/forhandsvisa': forhandsvisa,
    'POST /api/flera/spara': async (f: Fraga) => {
      await vantar;
      return sparaMock(f);
    },
  });
  await page.getByLabel('Citering').fill('Florin m fl 2025');
  await page.getByLabel('År', { exact: true }).fill('2025');
  await page.getByRole('button', { name: 'Förhandsvisa ändringar' }).click();
  await page.getByRole('button', { name: 'Spara ändringar i 3 kartor' }).click();

  // Formuläret är låst medan anropet pågår.
  await expect(page.getByLabel('Citering')).toBeDisabled();
  await expect(page.getByRole('button', { name: 'Spara ändringar i 3 kartor' })).toBeDisabled();
  fordrojning();

  const klart = page.getByRole('heading', { level: 2, name: 'Ändringarna är sparade' });
  await expect(klart).toBeFocused();
  await expect(page.getByText('2 kartor ändrades.')).toBeVisible();
  await expect(page.getByText('katalog.csv kunde inte skrivas.')).toBeVisible();
  expect(r!.fragor('POST', '/api/flera/spara')[0].json).toEqual({ ids: IDS, andringar: { citering: 'Florin m fl 2025', ar: '2025' } });
  expect(r!.utanHuvud).toEqual([]);
  expect(await granska(page)).toEqual([]);

  const antalFore = r!.fragor('GET', '/api/kartor').length;
  await page.getByRole('link', { name: 'Till kartlistan' }).click();
  await expect(page).toHaveURL(/#\/kartor$/);
  await expect(page.getByRole('heading', { level: 1, name: 'Kartor' })).toBeVisible();
  // Listan läses på nytt, så att den visar ändringarna.
  await expect.poll(() => r!.fragor('GET', '/api/kartor').length).toBeGreaterThan(antalFore);
});

test('ett 409 vid sparande visas och låter dig försöka igen', async ({ page }) => {
  await oppna(page, {
    'POST /api/flera/forhandsvisa': forhandsvisa,
    'POST /api/flera/spara': svar(409, { fel: 'Raden för karta-2 har ändrats i Excel. Läs om kartorna och försök igen.' }),
  });
  await page.getByLabel('År', { exact: true }).fill('2025');
  await page.getByRole('button', { name: 'Förhandsvisa ändringar' }).click();
  await page.getByRole('button', { name: 'Spara ändringar i 3 kartor' }).click();
  await expect(page.getByRole('alert')).toContainText('har ändrats i Excel');
  await expect(page.getByLabel('År', { exact: true })).toBeEnabled();
  await expect(page.getByRole('button', { name: 'Spara ändringar i 3 kartor' })).toBeEnabled();
  await expect(page.getByRole('heading', { level: 2, name: 'Ändringarna är sparade' })).toHaveCount(0);
});

test('utan kartor visas ett meddelande med länk till kartlistan', async ({ page }) => {
  r = await startaRedigering(page, {});
  await page.goto(`${r.adress}#/flera`);
  await expect(page.getByText('Inga kartor är valda.')).toBeVisible();
  await expect(page.getByRole('link', { name: 'Till kartlistan' })).toHaveAttribute('href', '#/kartor');
  expect(r.fragor('POST', '/api/flera/sammanfatta')).toHaveLength(0);
  expect(await granska(page)).toEqual([]);
});

test('ett fel vid hämtningen av värdena visas', async ({ page }) => {
  r = await startaRedigering(page, { 'POST /api/flera/sammanfatta': svar(404, { fel: 'Kartan x finns inte.' }) });
  await page.goto(`${r.adress}#/flera?ids=x,y`);
  await expect(page.getByRole('alert')).toContainText('Kartan x finns inte.');
  await expect(page.getByRole('button', { name: 'Försök igen' })).toBeVisible();
});

test('axe utan anmärkningar', async ({ page }) => {
  await oppna(page);
  await page.getByText('3 olika värden').click();
  await page.getByLabel('Ändra ett fält till').selectOption({ label: 'Havsområde' });
  expect(await granska(page)).toEqual([]);
});
