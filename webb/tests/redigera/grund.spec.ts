// Gränssnittets grund: inställningar, sidhuvudet, Skicka-dialogen och API-anropen.
import { expect, test } from '@playwright/test';
import { KATALOG_KOLUMNER, type KartRad, type Rad, type Status } from '../../src/redigera/api';
import { foljd, granska, jobb, jobbForlopp, lage, startaRedigering, svar, type Fraga, type Redigering } from './hjalp';

let r: Redigering | undefined;
test.afterEach(async () => {
  await r?.stang();
  r = undefined;
});

// Hindren och Börja om-resultaten som servern ger dem (gitmain.R, skicka_allt.R, jobbtyper.R).
const ANDRAS_MAIN = 'Någon annan har skickat till main. Börja om från deras version.';
const ANDRAS_DATA = 'Någon annan har skickat till grenen data sedan dataträdet hämtades. Börja om från deras version.';
const EGEN_MAPP = 'C:/Users/m/mina-andringar';
const EGEN_XLSX = `${EGEN_MAPP}/mina-andringar-2026-11-30-1412.xlsx`;
const INGET_SPARAT = { fil: null, mapp: null, kopior: [] as string[] };
const OM_EXCELFILEN =
  'Nya kartor läser du in igen med Fyll i från Excel i Ny omgång. Ändringar i befintliga kartor gör du om i kartan, eller med Ändra fält, med Excelfilen som underlag.';

const SKICKAS = {
  kartor: [
    { id: 'torsk-test', titel: 'Torsk, vuxen, NMK 2020' },
    { id: 'abborre-test', titel: 'Abborre, lek, Bottenviken' },
  ],
  borttagna: [{ id: 'gadda-gammal', titel: 'Gädda, gammal testkarta' }],
  katalog: true,
  silhuetter: ['Torsk'],
  hinder: [] as string[],
};

test('inställningarna visas första gången och sparas med PUT /api/installningar', async ({ page }) => {
  const sparat = lage({ ejSkickade: 0 });
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ installningar: null }),
    'PUT /api/installningar': sparat,
  });
  await page.goto(r.adress);
  await expect(page.getByRole('heading', { level: 1, name: 'Inställningar' })).toBeVisible();
  // Inget att skicka förrän verktyget är inställt.
  await expect(page.getByRole('button', { name: 'Skicka till webbplatsen' })).toHaveCount(0);

  // Utforskarens "Kopiera som sökväg" ger citattecken runt sökvägen; de tas bort.
  await page.getByLabel('Repo', { exact: false }).fill('"C:/fiskkartor"');
  await page.getByLabel('Källfiler', { exact: false }).fill(' "N:/kartor" ');
  await expect(page.getByText('mappen där du klonat fiskkartor', { exact: false })).toBeVisible();
  // Dataträdet är obligatoriskt och ska ligga utanför repot.
  const data = page.getByLabel('Dataträd', { exact: true });
  await expect(data).toHaveAccessibleDescription('En mapp utanför repot. Finns den inte hämtar verktyget dataträdet dit.');
  await page.getByRole('button', { name: 'Spara inställningarna' }).click();
  await expect(data).toBeFocused();
  expect(r.fragor('PUT', '/api/installningar')).toHaveLength(0);
  await data.fill('“C:/fiskkartor-data”');
  await page.getByRole('button', { name: 'Spara inställningarna' }).click();

  await expect(page.getByRole('heading', { level: 1, name: 'Kartor' })).toBeVisible();
  const put = r.fragor('PUT', '/api/installningar');
  expect(put).toHaveLength(1);
  expect(put[0].json).toEqual({ repo: 'C:/fiskkartor', filrot: 'N:/kartor', data: 'C:/fiskkartor-data' });
});

test('ett fel från servern visas vid inställningarna', async ({ page }) => {
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ installningar: null }),
    'PUT /api/installningar': svar(400, { fel: 'Filmappen N:/kartor finns inte. Kontrollera att den gemensamma disken är ansluten.' }),
  });
  await page.goto(r.adress);
  await page.getByLabel('Repo', { exact: false }).fill('C:/fiskkartor');
  await page.getByLabel('Källfiler', { exact: false }).fill('N:/kartor');
  await page.getByLabel('Dataträd', { exact: true }).fill('C:/fiskkartor-data');
  await page.getByRole('button', { name: 'Spara inställningarna' }).click();
  await expect(page.getByRole('alert')).toContainText('Filmappen N:/kartor finns inte');
  await expect(page.getByRole('heading', { level: 1, name: 'Inställningar' })).toBeVisible();
});

test('sidhuvudet visar antalet ändringar som inte är skickade', async ({ page }) => {
  r = await startaRedigering(page, { 'GET /api/lage': lage({ ejSkickade: 3 }) });
  await page.goto(r.adress);
  await expect(page.getByText('3 ändringar är inte skickade')).toBeVisible();
  await expect(page.getByRole('link', { name: 'Kartor' })).toHaveAttribute('aria-current', 'page');
  await page.getByRole('link', { name: 'Arter' }).click();
  await expect(page.getByRole('link', { name: 'Arter' })).toHaveAttribute('aria-current', 'page');
  await expect(page).toHaveURL(/#\/arter$/);
});

test('sidhuvudet böjer antalet', async ({ page }) => {
  r = await startaRedigering(page, { 'GET /api/lage': lage({ ejSkickade: 1 }) });
  await page.goto(r.adress);
  await expect(page.getByText('1 ändring är inte skickad')).toBeVisible();
  r.satt('GET /api/lage', lage({ ejSkickade: 0 }));
  await page.reload();
  await expect(page.getByText('Inga ändringar väntar på att skickas')).toBeVisible();
});

test('meddelanden från verktyget visas under sidhuvudet', async ({ page }) => {
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ meddelanden: ['Den gemensamma disken (N:/kartor) går inte att nå.'] }),
  });
  await page.goto(r.adress);
  await expect(page.getByRole('status').filter({ hasText: 'går inte att nå' })).toBeVisible();
});

test('Skicka visar vad som skickas och förloppet', async ({ page }) => {
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ ejSkickade: 2 }),
    'GET /api/skicka': SKICKAS,
    'POST /api/skicka': { jobb: 'j1' },
    ...jobbForlopp('j1', [
      { tillstand: 'pagar', andel: 0.4, meddelande: 'Skickar kartorna' },
      { tillstand: 'pagar', andel: 0.8, meddelande: 'Skickar katalogen' },
      { tillstand: 'klar', andel: 1, meddelande: 'Klart: ändringarna ligger på webbplatsen.' },
    ]),
  });
  await page.goto(r.adress);
  await page.getByRole('button', { name: 'Skicka till webbplatsen' }).click();

  const dialog = page.getByRole('dialog', { name: 'Skicka till webbplatsen' });
  await expect(dialog).toBeVisible();
  await expect(dialog.getByRole('heading', { level: 2, name: 'Skicka till webbplatsen' })).toBeFocused();
  await expect(dialog.getByText('Torsk, vuxen, NMK 2020')).toBeVisible();
  await expect(dialog.getByText('Abborre, lek, Bottenviken')).toBeVisible();
  await expect(dialog.getByText('Katalogen')).toBeVisible();
  await expect(dialog.getByText('Torsk', { exact: true })).toBeVisible();
  await expect(dialog.getByText('Tas bort från webbplatsen (1)')).toBeVisible();
  await expect(dialog.getByText('Gädda, gammal testkarta')).toBeVisible();

  await dialog.getByRole('button', { name: 'Skicka', exact: true }).click();
  const forlopp = dialog.getByRole('progressbar');
  await expect(forlopp).toBeVisible();
  await expect(dialog.getByRole('status')).toContainText('Skickar kartorna');
  await expect(dialog.getByRole('status')).toContainText('Klart: ändringarna ligger på webbplatsen.');
  expect(r.fragor('POST', '/api/skicka')).toHaveLength(1);
  // Lägesraden läses om när jobbet är klart.
  await expect.poll(() => r!.fragor('GET', '/api/lage').length).toBeGreaterThanOrEqual(2);

  await dialog.getByRole('button', { name: 'Stäng' }).click();
  await expect(dialog).toBeHidden();
  await expect(page.getByRole('button', { name: 'Skicka till webbplatsen' })).toBeFocused();
});

test('kartlistan läses om när Skicka är klart i dialogen', async ({ page }) => {
  // Hittat av testet mot den riktiga servern (hela.spec.ts): efter Skicka stod den skickade kartan kvar som
  // "Inte skickad" i listan bakom dialogen, fast servern redan sa "Publicerad".
  const rad = Object.fromEntries(KATALOG_KOLUMNER.map((k) => [k, null])) as Rad;
  Object.assign(rad, { id: 'torsk-test', titel: 'Torsk, vuxen, NMK 2020', visas: 'ja' });
  const kartrad = (status: Status): KartRad => ({ rad, status, fel: [], version: 1 });
  let skickat = false;
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ ejSkickade: 1 }),
    'GET /api/kartor': () => ({ kartor: [kartrad(skickat ? 'publicerad' : 'inte_skickad')], jobb: null }),
    'GET /api/skicka': SKICKAS,
    'POST /api/skicka': { jobb: 'j1' },
    'GET /api/jobb/j1': () => {
      skickat = true;
      return jobb('klar', { id: 'j1', andel: 1, meddelande: 'Klart' });
    },
  });
  await page.goto(r.adress);
  const raden = page.locator('tbody tr').filter({ hasText: 'Torsk, vuxen, NMK 2020' });
  await expect(raden).toContainText('Inte skickad');
  const lasningar = r.fragor('GET', '/api/kartor').length;
  await page.getByRole('button', { name: 'Skicka till webbplatsen' }).click();
  const dialog = page.getByRole('dialog', { name: 'Skicka till webbplatsen' });
  await dialog.getByRole('button', { name: 'Skicka', exact: true }).click();
  await expect(dialog.getByRole('status')).toHaveText('Klart');
  await expect.poll(() => r!.fragor('GET', '/api/kartor').length).toBe(lasningar + 1);
  await dialog.getByRole('button', { name: 'Stäng' }).click();
  await expect(raden).toContainText('Publicerad');
});

test('Avbryt i förloppet anropar POST /api/jobb/:id/avbryt', async ({ page }) => {
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ jobb: 'p1' }),
    ...jobbForlopp('p1', [{ tillstand: 'pagar', andel: 0.4, typ: 'publicera', meddelande: 'Publicerar torsk (1 av 2)' }]),
  });
  await page.goto(r.adress);
  await expect(page.getByRole('progressbar', { name: 'Publicerar' })).toBeVisible();
  await page.getByRole('button', { name: 'Avbryt' }).click();
  await expect(page.getByText('Avbrutet')).toBeVisible();
  expect(r.fragor('POST', '/api/jobb/p1/avbryt')).toHaveLength(1);
});

// Att döda R-processen stoppar inte git: skicka, börja om och hämta dataträdet har ingen Avbryt.
test('Skicka går inte att avbryta, varken i dialogen eller i sidans jobbrad', async ({ page }) => {
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ ejSkickade: 2 }),
    'GET /api/skicka': SKICKAS,
    'POST /api/skicka': { jobb: 'j1' },
    ...jobbForlopp('j1', [{ tillstand: 'pagar', andel: 0.15, typ: 'skicka', meddelande: 'Skickar dataträdet till grenen data' }]),
  });
  await page.goto(r.adress);
  await page.getByRole('button', { name: 'Skicka till webbplatsen' }).click();
  const dialog = page.getByRole('dialog', { name: 'Skicka till webbplatsen' });
  await dialog.getByRole('button', { name: 'Skicka', exact: true }).click();
  await expect(dialog.getByRole('status')).toContainText('Skickar dataträdet');
  await expect(dialog.getByRole('button', { name: 'Avbryt' })).toHaveCount(0);
  await dialog.getByRole('button', { name: 'Stäng' }).click();
  await expect(page.getByRole('region', { name: 'Pågående arbete' }).getByRole('progressbar')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Avbryt' })).toHaveCount(0);
  expect(r.fragor('POST', '/api/jobb/j1/avbryt')).toHaveLength(0);
});

for (const [typ, text] of [
  ['hamta_data', 'Hämtar dataträdet från GitHub'],
  ['borja_om', 'Sparar dina ändringar och hämtar kollegans version'],
] as const) {
  test(`${typ} i sidans jobbrad går inte att avbryta`, async ({ page }) => {
    r = await startaRedigering(page, {
      'GET /api/lage': lage({ jobb: 'h1' }),
      ...jobbForlopp('h1', [{ tillstand: 'pagar', andel: 0.1, typ, meddelande: text }]),
    });
    await page.goto(r.adress);
    await expect(page.getByRole('region', { name: 'Pågående arbete' }).getByRole('status')).toHaveText(text);
    await expect(page.getByRole('button', { name: 'Avbryt' })).toHaveCount(0);
  });
}

test('ett dataträd från en äldre version erbjuder Börja om', async ({ page }) => {
  const hinder = 'Dataträdet hämtades med en äldre version av verktyget och skiljer sig från grenen data. Börja om från deras version.';
  r = await startaRedigering(page, { 'GET /api/skicka': { ...SKICKAS, hinder: [hinder] } });
  await page.goto(r.adress);
  await page.getByRole('button', { name: 'Skicka till webbplatsen' }).click();
  const dialog = page.getByRole('dialog');
  await expect(dialog.getByText(hinder)).toBeVisible();
  await expect(dialog.getByRole('button', { name: 'Skicka', exact: true })).toBeDisabled();
  await expect(dialog.getByRole('button', { name: 'Börja om från deras version' })).toBeVisible();
});

test('Skicka med ett hinder: knappen Skicka är avstängd och "Börja om från deras version" sparar de egna ändringarna', async ({ page }) => {
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ ejSkickade: 2 }),
    'GET /api/skicka': {
      ...SKICKAS,
      hinder: ['Någon annan har skickat till main. Börja om från deras version.'],
    },
    'POST /api/borja-om': { jobb: 'b1' },
    ...jobbForlopp('b1', [
      { tillstand: 'pagar', andel: null, typ: 'borja_om', meddelande: 'Sparar dina ändringar och hämtar kollegans version' },
      { tillstand: 'klar', andel: 1, typ: 'borja_om', meddelande: 'Klart', resultat: { fil: EGEN_XLSX, mapp: EGEN_MAPP, kopior: [EGEN_XLSX] } },
    ]),
  });
  await page.goto(r.adress);
  await page.getByRole('button', { name: 'Skicka till webbplatsen' }).click();
  const dialog = page.getByRole('dialog');
  await expect(dialog.getByText('Någon annan har skickat till main.')).toBeVisible();
  await expect(dialog.getByRole('button', { name: 'Skicka', exact: true })).toBeDisabled();
  await dialog.getByRole('button', { name: 'Börja om från deras version' }).click();
  const sparat = dialog.getByRole('status').filter({ hasText: 'Dina egna ändringar är sparade' });
  await expect(sparat).toContainText(`Dina egna ändringar är sparade i mappen ${EGEN_MAPP}:`);
  await expect(sparat.getByRole('listitem')).toHaveText(['mina-andringar-2026-11-30-1412.xlsx']);
  await expect(dialog.getByText('Inga egna ändringar behövde sparas.')).toHaveCount(0);
  // Vad man gör med Excelfilen: nya kartor läses in igen, ändringar i befintliga kartor görs om.
  await expect(sparat).toContainText(OM_EXCELFILEN);
  expect(await granska(page)).toEqual([]);
  expect(r.fragor('POST', '/api/borja-om')).toHaveLength(1);
});

test('Börja om som bara sparade silhuetter visar mappen och filerna', async ({ page }) => {
  const kopior = [`${EGEN_MAPP}/silhuetter-2026-11-30-1412.json`, `${EGEN_MAPP}/monster-meny-2026-11-30-1412.svg`];
  r = await startaRedigering(page, {
    'GET /api/skicka': { ...SKICKAS, hinder: [ANDRAS_DATA] },
    'POST /api/borja-om': { jobb: 'b1' },
    ...jobbForlopp('b1', [{ tillstand: 'klar', andel: 1, typ: 'borja_om', meddelande: 'Klart', resultat: { fil: null, mapp: EGEN_MAPP, kopior } }]),
  });
  await page.goto(r.adress);
  await page.getByRole('button', { name: 'Skicka till webbplatsen' }).click();
  await page.getByRole('button', { name: 'Börja om från deras version' }).click();
  const sparat = page.getByRole('status').filter({ hasText: 'Dina egna ändringar är sparade' });
  await expect(sparat).toContainText(`Dina egna ändringar är sparade i mappen ${EGEN_MAPP}:`);
  await expect(sparat.getByRole('listitem')).toHaveText(['silhuetter-2026-11-30-1412.json', 'monster-meny-2026-11-30-1412.svg']);
  await expect(page.getByText('Inga egna ändringar behövde sparas.')).toHaveCount(0);
  await expect(sparat).not.toContainText('Fyll i från Excel');
});

test('Börja om utan egna ändringar säger det', async ({ page }) => {
  r = await startaRedigering(page, {
    'GET /api/skicka': { ...SKICKAS, hinder: [ANDRAS_DATA] },
    'POST /api/borja-om': { jobb: 'b1' },
    ...jobbForlopp('b1', [{ tillstand: 'klar', andel: 1, typ: 'borja_om', meddelande: 'Klart', resultat: INGET_SPARAT }]),
  });
  await page.goto(r.adress);
  await page.getByRole('button', { name: 'Skicka till webbplatsen' }).click();
  await page.getByRole('button', { name: 'Börja om från deras version' }).click();
  await expect(page.getByText('Inga egna ändringar behövde sparas.')).toBeVisible();
});

test('andra hinder ger ingen Börja om-knapp', async ({ page }) => {
  r = await startaRedigering(page, {
    'GET /api/skicka': { ...SKICKAS, hinder: ['Kunde inte nå GitHub, så inget skickades. Kontrollera nätverket och försök igen.'] },
  });
  await page.goto(r.adress);
  await page.getByRole('button', { name: 'Skicka till webbplatsen' }).click();
  await expect(page.getByText('Kunde inte nå GitHub')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Börja om från deras version' })).toHaveCount(0);
});

test('ändrande anrop har X-Fiskkartor', async ({ page }) => {
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ installningar: null }),
    'PUT /api/installningar': lage(),
    'GET /api/skicka': SKICKAS,
    'POST /api/skicka': { jobb: 'j1' },
    ...jobbForlopp('j1', [{ tillstand: 'klar', andel: 1, meddelande: 'Klart' }]),
  });
  await page.goto(r.adress);
  await page.getByLabel('Repo', { exact: false }).fill('C:/fiskkartor');
  await page.getByLabel('Källfiler', { exact: false }).fill('N:/kartor');
  await page.getByLabel('Dataträd', { exact: true }).fill('C:/fiskkartor-data');
  await page.getByRole('button', { name: 'Spara inställningarna' }).click();
  await page.getByRole('button', { name: 'Skicka till webbplatsen' }).click();
  await page.getByRole('button', { name: 'Skicka', exact: true }).click();
  await expect(page.getByRole('status').filter({ hasText: 'Klart' })).toBeVisible();

  const andrande = r.fragor().filter((f) => f.metod !== 'GET');
  expect(andrande.map((f) => `${f.metod} ${f.sokvag}`)).toEqual(['PUT /api/installningar', 'POST /api/skicka']);
  for (const f of andrande) expect(f.huvuden['x-fiskkartor']).toBe('1');
  expect(r.utanHuvud).toEqual([]);
  expect(r.omatchade).toEqual([]);
});

test('axe utan anmärkningar', async ({ page }) => {
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ installningar: null }),
    'PUT /api/installningar': svar(400, { fel: 'Filmappen finns inte.' }),
  });
  await page.goto(r.adress);
  await expect(page.getByRole('heading', { level: 1, name: 'Inställningar' })).toBeVisible();
  expect(await granska(page)).toEqual([]);
  // Med felet visat.
  await page.getByLabel('Repo', { exact: false }).fill('x');
  await page.getByLabel('Källfiler', { exact: false }).fill('y');
  await page.getByLabel('Dataträd', { exact: true }).fill('z');
  await page.getByRole('button', { name: 'Spara inställningarna' }).click();
  await expect(page.getByRole('alert')).toBeVisible();
  expect(await granska(page)).toEqual([]);

  // Kartvyn med sidhuvudet och ett meddelande, och med Skicka-dialogen öppen, med och utan hinder.
  r.satt('GET /api/lage', lage({ ejSkickade: 3, meddelanden: ['Den gemensamma disken går inte att nå.'] }));
  r.satt('GET /api/skicka', { ...SKICKAS, hinder: [ANDRAS_MAIN] });
  await page.reload();
  await expect(page.getByText('3 ändringar är inte skickade')).toBeVisible();
  expect(await granska(page)).toEqual([]);
  await page.getByRole('button', { name: 'Skicka till webbplatsen' }).click();
  await expect(page.getByRole('button', { name: 'Börja om från deras version' })).toBeVisible();
  expect(await granska(page)).toEqual([]);
  // Med förloppet.
  r.satt('GET /api/skicka', SKICKAS);
  r.satt('POST /api/skicka', { jobb: 'j1' });
  for (const [n, m] of Object.entries(jobbForlopp('j1', [{ tillstand: 'pagar', andel: 0.4, meddelande: 'Skickar kartorna' }]))) r.satt(n, m);
  await page.getByRole('button', { name: 'Stäng' }).click();
  await page.getByRole('button', { name: 'Skicka till webbplatsen' }).click();
  await page.getByRole('button', { name: 'Skicka', exact: true }).click();
  await expect(page.getByRole('progressbar')).toBeVisible();
  expect(await granska(page)).toEqual([]);
});

const FEL_SKICK = 'Dataträdet är skickat men inte katalogen. Webbplatsen har inte ändrats. Försök igen.\nDetaljer på en andra rad.';

test('efter ett misslyckat skickajobb visas felet och Försök igen skickar på nytt', async ({ page }) => {
  let omgang = 0;
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ ejSkickade: 2 }),
    'GET /api/skicka': SKICKAS,
    'POST /api/skicka': () => ({ jobb: `j${++omgang}` }),
    'GET /api/jobb/j1': jobb('fel', { id: 'j1', meddelande: FEL_SKICK }),
    'GET /api/jobb/j2': jobb('klar', { id: 'j2', andel: 1, meddelande: 'Klart' }),
  });
  await page.goto(r.adress);
  await page.getByRole('button', { name: 'Skicka till webbplatsen' }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByRole('button', { name: 'Skicka', exact: true }).click();
  await expect(dialog.getByRole('alert')).toContainText('Dataträdet är skickat men inte katalogen');
  await expect(dialog.getByRole('alert')).toHaveCSS('white-space', 'pre-line');
  await dialog.getByRole('button', { name: 'Försök igen' }).click();
  await expect(dialog.getByRole('button', { name: 'Skicka', exact: true })).toBeVisible();
  await dialog.getByRole('button', { name: 'Skicka', exact: true }).click();
  await expect(dialog.getByRole('status')).toContainText('Klart');
  expect(r.fragor('POST', '/api/skicka')).toHaveLength(2);
  expect(r.fragor('GET', '/api/skicka').length).toBeGreaterThanOrEqual(2);
});

test('ett misslyckat POST /api/skicka ger Försök igen', async ({ page }) => {
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ ejSkickade: 2 }),
    'GET /api/skicka': SKICKAS,
    'POST /api/skicka': svar(409, { fel: 'Ett jobb pågår redan. Vänta tills det är klart.' }),
  });
  await page.goto(r.adress);
  await page.getByRole('button', { name: 'Skicka till webbplatsen' }).click();
  await page.getByRole('button', { name: 'Skicka', exact: true }).click();
  await expect(page.getByRole('alert')).toContainText('Ett jobb pågår redan');
  await expect(page.getByRole('button', { name: 'Skicka', exact: true })).toBeVisible();
});

test('ett jobb som pågår när sidan öppnas visas i sidans jobbrad och läget läses om när det är klart', async ({ page }) => {
  r = await startaRedigering(page, {
    'GET /api/lage': foljd(lage({ jobb: 'j1' }), lage({ jobb: null, ejSkickade: 4 })),
    ...jobbForlopp('j1', [
      { tillstand: 'pagar', andel: 0.3, typ: 'hamta_data', meddelande: 'Hämtar dataträdet' },
      { tillstand: 'klar', andel: 1, typ: 'hamta_data', meddelande: 'Dataträdet är hämtat' },
    ]),
  });
  await page.goto(r.adress);
  await expect(page.getByRole('progressbar', { name: 'Hämtar dataträdet' })).toBeVisible();
  await expect(page.getByText('Dataträdet är hämtat')).toBeVisible();
  await expect(page.getByText('4 ändringar är inte skickade')).toBeVisible();
});

test('jobbraden visas efter första sparade inställningarna när servern startat hamta_data', async ({ page }) => {
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ installningar: null }),
    'PUT /api/installningar': lage({ jobb: 'h1' }),
    ...jobbForlopp('h1', [{ tillstand: 'pagar', andel: 0.5, typ: 'hamta_data', meddelande: 'Hämtar dataträdet' }]),
  });
  await page.goto(r.adress);
  await page.getByLabel('Repo', { exact: false }).fill('C:/fiskkartor');
  await page.getByLabel('Källfiler', { exact: false }).fill('N:/kartor');
  await page.getByLabel('Dataträd', { exact: true }).fill('C:/fiskkartor-data');
  await page.getByRole('button', { name: 'Spara inställningarna' }).click();
  await expect(page.getByRole('progressbar')).toBeVisible();
  await expect(page.getByText('Hämtar dataträdet', { exact: true }).first()).toBeVisible();
  expect(await granska(page)).toEqual([]);
});

const BORJA_OM = {
  'GET /api/lage': lage({ ejSkickade: 2 }),
  'GET /api/skicka': { ...SKICKAS, hinder: [ANDRAS_MAIN] },
};

test('stängs dialogen under Börja om visar sidans jobbrad resultatet', async ({ page }) => {
  r = await startaRedigering(page, {
    ...BORJA_OM,
    'POST /api/borja-om': { jobb: 'b1' },
    ...jobbForlopp('b1', [
      { tillstand: 'pagar', andel: null, typ: 'borja_om', meddelande: 'Hämtar main' },
      { tillstand: 'pagar', andel: null, typ: 'borja_om', meddelande: 'Hämtar main' },
      { tillstand: 'klar', andel: 1, typ: 'borja_om', meddelande: 'Klart', resultat: { fil: EGEN_XLSX, mapp: EGEN_MAPP, kopior: [EGEN_XLSX] } },
    ]),
  });
  await page.goto(r.adress);
  await page.getByRole('button', { name: 'Skicka till webbplatsen' }).click();
  await page.getByRole('button', { name: 'Börja om från deras version' }).click();
  await expect(page.getByRole('progressbar')).toBeVisible();
  await page.getByRole('button', { name: 'Stäng' }).click();
  await expect(page.getByRole('dialog')).toHaveCount(0);
  const sparat = page.getByRole('region', { name: 'Pågående arbete' }).getByRole('status').filter({ hasText: 'Dina egna ändringar är sparade' });
  await expect(sparat).toContainText(`Dina egna ändringar är sparade i mappen ${EGEN_MAPP}:`);
  await expect(sparat.getByRole('listitem')).toHaveText(['mina-andringar-2026-11-30-1412.xlsx']);
  await expect(sparat).toContainText(OM_EXCELFILEN);
});

test('stängs dialogen medan POST /api/borja-om väntar tar sidan över jobbet, en gång', async ({ page }) => {
  r = await startaRedigering(page, {
    ...BORJA_OM,
    'POST /api/borja-om': async () => {
      await new Promise((k) => setTimeout(k, 400));
      return { jobb: 'b1' };
    },
    ...jobbForlopp('b1', [{ tillstand: 'klar', andel: 1, typ: 'borja_om', meddelande: 'Klart', resultat: INGET_SPARAT }]),
  });
  await page.goto(r.adress);
  await page.getByRole('button', { name: 'Skicka till webbplatsen' }).click();
  await page.getByRole('button', { name: 'Börja om från deras version' }).click();
  await page.getByRole('button', { name: 'Stäng' }).click();
  await expect(page.getByText('Inga egna ändringar behövde sparas.')).toBeVisible();
  await page.waitForTimeout(1200);
  expect(r.fragor('GET', '/api/jobb/b1')).toHaveLength(1);
});

test('första gången föreslås repot som startfilen ligger i', async ({ page }) => {
  r = await startaRedigering(page, { 'GET /api/lage': lage({ installningar: null, startrepo: 'C:/Github Projects/fiskkartor' }) });
  await page.goto(r.adress);
  await expect(page.getByLabel('Repo', { exact: true })).toHaveValue('C:/Github Projects/fiskkartor');
  await expect(page.getByLabel('Källfiler', { exact: true })).toHaveValue('');
  // Utan mappdialog (Linux) finns ingen Bläddra-knapp.
  await expect(page.getByRole('button', { name: /Bläddra/ })).toHaveCount(0);
});

test('Bläddra öppnar datorns mappdialog och fyller i den valda mappen', async ({ page }) => {
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ installningar: null, mappdialog: true, startrepo: 'C:/fiskkartor' }),
    'POST /api/valj-mapp': foljd({ sokvag: 'C:/fiskkartor-data' }, { sokvag: null }, svar(500, { fel: 'Mappdialogen gick inte att öppna: trasig' })),
  });
  await page.goto(r.adress);
  const data = page.getByLabel('Dataträd', { exact: true });
  await page.getByRole('button', { name: 'Bläddra efter mappen för dataträdet' }).click();
  await expect(data).toHaveValue('C:/fiskkartor-data');
  const anrop = r.fragor('POST', '/api/valj-mapp');
  expect(anrop[0].json).toEqual({ falt: 'data', start: '', repo: 'C:/fiskkartor' });

  // Avbryter man dialogen ändras inget.
  await page.getByRole('button', { name: 'Bläddra efter mappen för dataträdet' }).click();
  await expect.poll(() => r!.fragor('POST', '/api/valj-mapp').length).toBe(2);
  expect(r.fragor('POST', '/api/valj-mapp')[1].json).toEqual({ falt: 'data', start: 'C:/fiskkartor-data', repo: 'C:/fiskkartor' });
  await expect(data).toHaveValue('C:/fiskkartor-data');

  await page.getByRole('button', { name: 'Bläddra efter repot' }).click();
  await expect(page.getByRole('alert')).toContainText('Mappdialogen gick inte att öppna');
  await expect(page.getByLabel('Repo', { exact: true })).toHaveValue('C:/fiskkartor');
});

test('med datorns filfönster behövs ingen mapp för källfiler', async ({ page }) => {
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ installningar: null, mappdialog: true, startrepo: 'C:/fiskkartor' }),
    'PUT /api/installningar': (f: Fraga) => lage({ mappdialog: true, installningar: { repo: f.json.repo, filrot: f.json.filrot, data: f.json.data } }),
  });
  await page.goto(r.adress);
  await expect(page.getByLabel(/^Källfiler/)).toHaveCount(0);
  await page.getByLabel('Dataträd', { exact: true }).fill('C:/fiskkartor-data');
  await page.getByRole('button', { name: 'Spara inställningarna' }).click();
  await expect.poll(() => r!.fragor('PUT', '/api/installningar').length).toBe(1);
  expect(r.fragor('PUT', '/api/installningar')[0].json).toEqual({ repo: 'C:/fiskkartor', filrot: '', data: 'C:/fiskkartor-data' });
});

test('en sparad mapp för källfiler visas, behövs oftast inte och går att tömma', async ({ page }) => {
  r = await startaRedigering(page, { 'GET /api/lage': lage({ mappdialog: true }), 'GET /api/kartor': { kartor: [], jobb: null } });
  await page.goto(r.adress + '#/installningar');
  const filrot = page.getByLabel('Källfiler (behövs oftast inte)');
  await expect(filrot).toHaveValue('N:/kartor');
  await expect(filrot).not.toHaveAttribute('required', '');
  await expect(filrot).toHaveAccessibleDescription(/Nya rasterfiler väljer du var som helst/);
});

test('äldre kartors källfiler: rutan visas och säger vilken mapp som ska väljas', async ({ page }) => {
  const inst = { repo: 'C:/fiskkartor', filrot: '', data: 'C:/fiskkartor-data' };
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ mappdialog: true, installningar: inst }),
    'GET /api/kallfiler': { antal: 142, hittas: 0, mapp: 'Data not in app' },
    'POST /api/valj-mapp': { sokvag: 'D:/Vindkraft lst' },
    'PUT /api/installningar': (f: Fraga) => lage({ mappdialog: true, installningar: { repo: f.json.repo, filrot: f.json.filrot, data: f.json.data } }),
  });
  await page.goto(r.adress + '#/installningar');
  const filrot = page.getByLabel('Källfiler för äldre kartor');
  await expect(filrot).toHaveValue('');
  await expect(filrot).toHaveAccessibleDescription(
    /142 originalfiler till äldre kartor ligger i en mapp som heter Data not in app\. Välj mappen som innehåller Data not in app, så kan verktyget visa originalen\. Utan den visas de publicerade kartorna/,
  );
  await expect(page.locator('#inst-filrot-hittas')).toHaveCount(0);
  await page.getByRole('button', { name: 'Bläddra efter mappen med källfiler' }).click();
  await expect(filrot).toHaveValue('D:/Vindkraft lst');
  await page.getByRole('button', { name: 'Spara inställningarna' }).click();
  await expect.poll(() => r!.fragor('PUT', '/api/installningar').length).toBe(1);
  expect(r.fragor('PUT', '/api/installningar')[0].json).toEqual({ ...inst, filrot: 'D:/Vindkraft lst' });
  expect(r.omatchade).toEqual([]);
});

test('äldre kartors källfiler: hur många som hittas i den sparade mappen', async ({ page }) => {
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ mappdialog: true }),
    'GET /api/kallfiler': { antal: 142, hittas: 0, mapp: 'Data not in app' },
  });
  await page.goto(r.adress + '#/installningar');
  const filrot = page.getByLabel('Källfiler för äldre kartor');
  await expect(filrot).toHaveValue('N:/kartor');
  await expect(page.locator('#inst-filrot-hittas')).toHaveText('Ingen av de 142 originalfilerna hittas i mappen. Välj mappen som innehåller Data not in app.');
  await expect(filrot).toHaveAccessibleDescription(/Ingen av de 142 originalfilerna hittas i mappen/);
});

test('äldre kartors källfiler: alla hittas i den sparade mappen', async ({ page }) => {
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ mappdialog: true }),
    'GET /api/kallfiler': { antal: 142, hittas: 142, mapp: 'Data not in app' },
  });
  await page.goto(r.adress + '#/installningar');
  await expect(page.locator('#inst-filrot-hittas')).toHaveText('Alla 142 originalfiler hittas i mappen.');
});

test('Logga in med ett annat konto öppnar GitHubs inloggning och läser läget efteråt', async ({ page }) => {
  const nekad = 'Git är inloggat på GitHub som redisland11, som inte får skicka till fiskkartor.';
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ inloggning: 'nekad', kanSkicka: false, meddelanden: [nekad] }),
    'GET /api/kartor': { kartor: [], jobb: null },
    'POST /api/logga-in': { jobb: 'in1' },
    ...jobbForlopp('in1', [{ tillstand: 'pagar', typ: 'logga_in' }, { tillstand: 'klar', typ: 'logga_in', resultat: { kan: true } }]),
    'POST /api/kontrollera-github': lage(),
  });
  await page.goto(r.adress);
  await expect(page.getByText(nekad)).toBeVisible();
  await page.getByRole('button', { name: 'Logga in med ett annat konto' }).click();
  await expect(page.getByText(nekad)).toHaveCount(0);
  await expect(page.getByRole('button', { name: /Logga in/ })).toHaveCount(0);
  expect(r.fragor('POST', '/api/logga-in')).toHaveLength(1);
  expect(r.fragor('POST', '/api/kontrollera-github')).toHaveLength(1);
});

test('utan inloggning heter knappen Logga in på GitHub', async ({ page }) => {
  r = await startaRedigering(page, {
    'GET /api/lage': lage({ inloggning: 'saknas', meddelanden: ['Git är inte inloggat mot GitHub på den här datorn.'] }),
    'GET /api/kartor': { kartor: [], jobb: null },
  });
  await page.goto(r.adress);
  await expect(page.getByRole('button', { name: 'Logga in på GitHub' })).toBeVisible();
});

test('Logga in med ett annat konto i Skicka-dialogen stänger dialogen och öppnar GitHubs inloggning', async ({ page }) => {
  const nekad = 'Git är inloggat på GitHub som redisland11, som inte får skicka till fiskkartor. Inget skickades.';
  r = await startaRedigering(page, {
    'GET /api/kartor': { kartor: [], jobb: null },
    'GET /api/skicka': { ...SKICKAS, hinder: [nekad], inloggning: 'nekad' },
    'POST /api/logga-in': { jobb: 'in1' },
    ...jobbForlopp('in1', [{ tillstand: 'klar', typ: 'logga_in', resultat: { kan: true } }]),
    'POST /api/kontrollera-github': lage(),
  });
  await page.goto(r.adress);
  await page.getByRole('button', { name: 'Skicka till webbplatsen' }).click();
  const dialog = page.getByRole('dialog');
  await expect(dialog.getByText(nekad)).toBeVisible();
  await dialog.getByRole('button', { name: 'Logga in med ett annat konto' }).click();
  await expect(dialog).toHaveCount(0);
  await expect.poll(() => r!.fragor('POST', '/api/kontrollera-github').length).toBe(1);
  expect(r.fragor('POST', '/api/logga-in')).toHaveLength(1);
});

test('hinder utan inloggningsproblem ger ingen inloggningsknapp i Skicka-dialogen', async ({ page }) => {
  r = await startaRedigering(page, { 'GET /api/skicka': { ...SKICKAS, hinder: [ANDRAS_MAIN], inloggning: null } });
  await page.goto(r.adress);
  await page.getByRole('button', { name: 'Skicka till webbplatsen' }).click();
  await expect(page.getByRole('dialog').getByText(ANDRAS_MAIN)).toBeVisible();
  await expect(page.getByRole('dialog').getByRole('button', { name: /Logga in/ })).toHaveCount(0);
});

test('Öppna i en annan webbläsare kopierar adressen med nyckeln', async ({ page, context }) => {
  await context.grantPermissions(['clipboard-read', 'clipboard-write']);
  const adress = 'http://127.0.0.1:29171/?nyckel=abc123';
  r = await startaRedigering(page, { 'GET /api/adress': { adress } });
  await page.goto(r.adress);
  await page.getByRole('button', { name: 'Öppna i en annan webbläsare' }).click();
  await expect(page.getByText('Adressen är kopierad.')).toBeVisible();
  await expect(page.getByLabel('Verktygets adress')).toHaveValue(adress);
  expect(await page.evaluate(() => navigator.clipboard.readText())).toBe(adress);
  await page.getByRole('button', { name: 'Stäng' }).click();
  await expect(page.getByLabel('Verktygets adress')).toHaveCount(0);
});

test('går adressen inte att kopiera står den markerad i ett fält', async ({ page }) => {
  await page.addInitScript(() => {
    Object.defineProperty(navigator, 'clipboard', { value: { writeText: () => Promise.reject(new Error('nej')) } });
  });
  const adress = 'http://127.0.0.1:29171/?nyckel=abc123';
  r = await startaRedigering(page, { 'GET /api/adress': { adress } });
  await page.goto(r.adress);
  await page.getByRole('button', { name: 'Öppna i en annan webbläsare' }).click();
  await expect(page.getByText('Kopiera adressen i fältet (Ctrl+C).')).toBeVisible();
  const falt = page.getByLabel('Verktygets adress');
  await expect(falt).toBeFocused();
  expect(await falt.evaluate((e: HTMLInputElement) => e.value.slice(e.selectionStart ?? 0, e.selectionEnd ?? 0))).toBe(adress);
});
