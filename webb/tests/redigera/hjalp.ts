// Låtsas-API och start av det byggda redigeringsgränssnittet, för Playwright-testerna i tests/redigera.
//
//   const r = await startaRedigering(page, {
//     'GET /api/lage': lage({ ejSkickade: 3 }),                 // JSON med status 200
//     'PUT /api/kartor/:id': svar(409, { fel: 'Raden har ändrats i Excel.' }),
//     'POST /api/skicka': { jobb: 'j1' },
//     ...jobbForlopp('j1', [jobb('pagar', { andel: 0.4 }), jobb('klar')]),   // GET /api/jobb/j1, ett läge per fråga
//     'GET /api/filer': (f) => ({ mappar: [], filer: [] }),     // en funktion får Fraga och ger ett svar
//   });
//   await page.goto(r.adress);                                  // eller r.adress + '#/arter'
//   ...
//   expect(r.fragor('PUT', '/api/kartor/torsk')[0].json).toEqual({ rad: {...}, grund: null });
//   await r.stang();                                            // i afterEach
//
// Nycklarna är "METOD /sökväg". ":namn" i sökvägen matchar ett led, och en nyckel med ?fråga matchar
// bara den frågan. Exakta nycklar går före mönster. GET /api/lage får ett standardsvar (lage()) om
// testet inte anger något. Ett anrop utan svar ger 404, precis som servern, och syns i r.omatchade.
// Som servern svarar låtsas-API:et 403 på ändrande anrop utan X-Fiskkartor (r.utanHuvud).
import type { Page, Route } from '@playwright/test';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { startaRangeServer } from '../range-server';
import type { Jobb, Lage } from '../../src/redigera/api';

export { granska } from '../hjalp';

const BYGGE = resolve(dirname(fileURLToPath(import.meta.url)), '../../../publicering/inst/redigera');

export type Fraga = {
  metod: string;
  sokvag: string;
  /** Frågesträngen som objekt, t.ex. { mapp: 'NMK' } för /api/filer?mapp=NMK. */
  fraga: Record<string, string>;
  /** Huvudena med små bokstäver. */
  huvuden: Record<string, string>;
  /** Den tolkade JSON-kroppen, eller null. */
  json: any;
  /** Kroppen som den kom, för uppladdningar. */
  kropp: Buffer | null;
};

const SVAR = Symbol('svar');
type Tagg = { [SVAR]: true; status: number; json?: unknown; kropp?: Buffer; typ?: string };
const FOLJD = Symbol('foljd');
type Foljd = { [FOLJD]: true; svar: Mock[] };
export type Mock = unknown | Tagg | Foljd | ((f: Fraga) => unknown);
export type Svar = Record<string, Mock>;

/** Ett svar med annan status än 200. Fel ser ut som servern: svar(409, { fel: '…' }). */
export const svar = (status: number, json?: unknown): Tagg => ({ [SVAR]: true, status, json });
/** Ett svar med en fil (förhandsvisning, miniatyr). */
export const fil = (kropp: Buffer, typ: string, status = 200): Tagg => ({ [SVAR]: true, status, kropp, typ });
/** Ger svaren i tur och ordning, ett per anrop; det sista upprepas. */
export const foljd = (...s: Mock[]): Foljd => ({ [FOLJD]: true, svar: s });

export const jobb = (tillstand: Jobb['tillstand'], extra: Partial<Jobb> = {}): Jobb => ({
  id: 'j1',
  typ: 'skicka',
  tillstand,
  andel: null,
  meddelande: '',
  resultat: null,
  ...extra,
});

/** GET /api/jobb/<id> som ger lägena i tur och ordning, och POST /api/jobb/<id>/avbryt som ger 'avbrutet'. */
export function jobbForlopp(id: string, lagen: Array<Partial<Jobb> & Pick<Jobb, 'tillstand'>>): Svar {
  const hela = lagen.map((l) => jobb(l.tillstand, { id, ...l }));
  return {
    [`GET /api/jobb/${id}`]: foljd(...hela),
    [`POST /api/jobb/${id}/avbryt`]: jobb('avbrutet', { id }),
  };
}

export const lage = (delar: Partial<Lage> = {}): Lage => ({
  installningar: { repo: 'C:/fiskkartor', filrot: 'N:/kartor', data: 'C:/fiskkartor-data' },
  meddelanden: [],
  kanSkicka: true,
  ejSkickade: 0,
  jobb: null,
  ...delar,
});

export type Redigering = {
  adress: string;
  /** Alla anrop till låtsas-API:et i den ordning de kom. */
  fragor: (metod?: string, sokvag?: string) => Fraga[];
  omatchade: Fraga[];
  /** Ändrande anrop som saknade X-Fiskkartor: 1. */
  utanHuvud: Fraga[];
  /** Lägger till eller ersätter ett svar under testet. */
  satt: (nyckel: string, mock: Mock) => void;
  stang: () => Promise<void>;
};

function matcha(mall: string, sokvag: string): boolean {
  const a = mall.split('/');
  const b = sokvag.split('/');
  return a.length === b.length && a.every((d, i) => d.startsWith(':') || d === b[i]);
}

export async function startaRedigering(page: Page, svaren: Svar = {}): Promise<Redigering> {
  const server = await startaRangeServer(BYGGE);
  const tabell = new Map<string, Mock>(Object.entries({ 'GET /api/lage': lage(), ...svaren }));
  const rakna = new Map<string, number>();
  const loggen: Fraga[] = [];
  const omatchade: Fraga[] = [];
  const utanHuvud: Fraga[] = [];

  function hitta(f: Fraga, med: string): [string, Mock] | null {
    const metod = `${f.metod} `;
    const exakt = [`${metod}${f.sokvag}${med}`, `${metod}${f.sokvag}`];
    for (const n of exakt) if (tabell.has(n)) return [n, tabell.get(n)];
    for (const [n, m] of tabell) {
      if (!n.startsWith(metod) || n.includes('?')) continue;
      if (matcha(n.slice(metod.length), f.sokvag)) return [n, m];
    }
    return null;
  }

  function utvardera(nyckel: string, mock: Mock, f: Fraga): unknown {
    if (typeof mock === 'function') return utvardera(nyckel, mock(f), f);
    if (mock && typeof mock === 'object' && FOLJD in mock) {
      const lista = (mock as Foljd).svar;
      const i = rakna.get(nyckel) ?? 0;
      rakna.set(nyckel, i + 1);
      return utvardera(nyckel, lista[Math.min(i, lista.length - 1)], f);
    }
    return mock;
  }

  async function besvara(route: Route) {
    const req = route.request();
    const url = new URL(req.url());
    const kropp = req.postDataBuffer();
    let json: unknown = null;
    if (kropp && (req.headers()['content-type'] ?? '').includes('json')) {
      try {
        json = JSON.parse(kropp.toString('utf8'));
      } catch {
        json = null;
      }
    }
    const f: Fraga = {
      metod: req.method(),
      sokvag: decodeURIComponent(url.pathname),
      fraga: Object.fromEntries(url.searchParams),
      huvuden: req.headers(),
      json,
      kropp,
    };
    loggen.push(f);
    const json_ = (status: number, data: unknown) =>
      route.fulfill({ status, contentType: 'application/json; charset=utf-8', body: JSON.stringify(data) });
    if (!['GET', 'HEAD'].includes(f.metod) && f.huvuden['x-fiskkartor'] !== '1') {
      utanHuvud.push(f);
      return json_(403, { fel: 'Saknar huvudet X-Fiskkartor.' });
    }
    const traff = hitta(f, url.search);
    if (!traff) {
      omatchade.push(f);
      return json_(404, { fel: `Inget låtsassvar för ${f.metod} ${f.sokvag}` });
    }
    const ut = utvardera(traff[0], traff[1], f);
    if (ut && typeof ut === 'object' && SVAR in ut) {
      const s = ut as Tagg;
      if (s.kropp) return route.fulfill({ status: s.status, contentType: s.typ, body: s.kropp });
      return json_(s.status, s.json ?? null);
    }
    return json_(200, ut);
  }

  await page.route((u) => /^\/(api|forhandsvisning|miniatyr)\//.test(u.pathname) && u.origin === server.url, besvara);

  return {
    adress: `${server.url}/redigera.html`,
    fragor: (metod, sokvag) => loggen.filter((f) => (!metod || f.metod === metod) && (!sokvag || f.sokvag === sokvag)),
    omatchade,
    utanHuvud,
    satt: (nyckel, mock) => void tabell.set(nyckel, mock),
    stang: () => server.stang(),
  };
}
