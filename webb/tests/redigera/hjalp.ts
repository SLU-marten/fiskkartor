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
// Ett svar får vara en async funktion (för att dröja med svaret). Förhandsvisningsfiler serveras med
// Range ur en fixturmapp: startaRedigering(page, svar, { forhandsvisning: '<mapp>' }) ger
// /forhandsvisning/<16 hex>/<fil> ur <mapp>/<16 hex>/<fil> (206 med rätt byte), och de publicerade
// filerna /data/kartor/... ur <mapp>/data/kartor/..., om inget svar i `svar` matchar sökvägen. Frågor i nycklar jämförs avkodade och NFC-normaliserade, så
// 'GET /api/filer?mapp=NMK Trål' matchar både kodade och NFD-skrivna anrop.
//
// Nycklarna är "METOD /sökväg". ":namn" i sökvägen matchar ett led, och en nyckel med ?fråga matchar
// bara den frågan. Exakta nycklar går före mönster. GET /api/lage (lage()), GET /api/kartor (tom lista), GET /api/silhuetter (repots
// silhuetter) och GET /api/kallfiler (inga äldre källfiler) får ett standardsvar om testet inte anger något. Ett anrop utan svar ger 404, precis som servern, och syns i r.omatchade.
// Som servern svarar låtsas-API:et 403 på ändrande anrop utan X-Fiskkartor (r.utanHuvud).
import type { Page, Route } from '@playwright/test';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { deflateSync } from 'node:zlib';
import { readFileSync } from 'node:fs';
import { startaRangeServer } from '../range-server';
import type { Jobb, Lage } from '../../src/redigera/api';

export { granska } from '../hjalp';

// Repots silhuetter, som servern ger med GET /api/silhuetter. Bygget av verktyget har inga inbyggda.
const SILHUETTER = JSON.parse(readFileSync(resolve(dirname(fileURLToPath(import.meta.url)), '../../src/assets/arter/silhuetter.json'), 'utf8')) as Record<
  string,
  unknown
>;

// En grå PNG (w × h) med en mörk ellips på vit bakgrund, som en bild från Artfakta. Ingen riktig bild
// ligger i repot.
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
export function png(w = 60, h = 26): Buffer {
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
export type Mock = unknown | Tagg | Foljd | ((f: Fraga) => unknown | Promise<unknown>);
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
  inloggning: null,
  mappdialog: false,
  startrepo: null,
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

/** Avkodar och NFC-normaliserar en fråga ("?mapp=NMK%20Tr%C3%A5l" och NFD-skrivna tecken blir lika). */
function normalfraga(q: string): string {
  const utan = q.replace(/^\?/, '');
  const delar = utan.split('&').map((d) => {
    const [k, ...v] = d.split('=');
    const av = (t: string) => {
      try {
        return decodeURIComponent(t.replace(/\+/g, ' '));
      } catch {
        return t;
      }
    };
    return `${av(k)}=${av(v.join('='))}`;
  });
  return (utan ? '?' + delar.join('&') : '').normalize('NFC');
}

export type Alternativ = {
  /** Mapp med <16 hex>/<fil> (och data/kartor/...) som serveras under /forhandsvisning/ (och /data/) med Range. */
  forhandsvisning?: string;
};

export async function startaRedigering(page: Page, svaren: Svar = {}, alternativ: Alternativ = {}): Promise<Redigering> {
  const server = await startaRangeServer(BYGGE);
  const filserver = alternativ.forhandsvisning ? await startaRangeServer(alternativ.forhandsvisning) : null;
  const tabell = new Map<string, Mock>(
    Object.entries({
      'GET /api/lage': lage(),
      'GET /api/kartor': { kartor: [], jobb: null },
      'GET /api/silhuetter': SILHUETTER,
      'GET /api/kallfiler': { antal: 0, hittas: 0, mapp: '' },
      ...svaren,
    }),
  );
  const rakna = new Map<string, number>();
  const loggen: Fraga[] = [];
  const omatchade: Fraga[] = [];
  const utanHuvud: Fraga[] = [];
  // Sant när stang() har börjat: då får en förhandsvisningsfil som fortfarande hämtas avbrytas tyst.
  let stanger = false;

  function hitta(f: Fraga, med: string): [string, Mock] | null {
    const metod = `${f.metod} `;
    const fraga = normalfraga(med);
    for (const [n, m] of tabell) {
      if (!n.startsWith(metod)) continue;
      const i = n.indexOf('?');
      if (i < 0) continue;
      if (n.slice(metod.length, i) === f.sokvag && normalfraga(n.slice(i)) === fraga) return [n, m];
    }
    const enkel = `${metod}${f.sokvag}`;
    if (tabell.has(enkel)) return [enkel, tabell.get(enkel)];
    for (const [n, m] of tabell) {
      if (!n.startsWith(metod) || n.includes('?')) continue;
      if (matcha(n.slice(metod.length), f.sokvag)) return [n, m];
    }
    return null;
  }

  async function utvardera(nyckel: string, mock: Mock, f: Fraga): Promise<unknown> {
    if (typeof mock === 'function') return utvardera(nyckel, await mock(f), f);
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
    if (!traff && filserver && f.metod === 'GET') {
      const m = /^\/forhandsvisning\/([0-9a-f]{16}\/[^/]+)$/.exec(url.pathname) ?? /^\/(data\/kartor\/.+\.tif)$/.exec(url.pathname);
      if (m) {
        // Kartan hämtar rutor i förväg. Stängs filservern när testet är slut medan en hämtning pågår
        // avbryts anropet tyst; under testet är ett fel här ett fel i testet.
        try {
          return await route.fulfill({ response: await route.fetch({ url: `${filserver.url}/${m[1]}` }) });
        } catch (e) {
          if (!stanger) throw e;
          return route.abort('failed').catch(() => undefined);
        }
      }
    }
    if (!traff) {
      omatchade.push(f);
      return json_(404, { fel: `Inget låtsassvar för ${f.metod} ${f.sokvag}` });
    }
    const ut = await utvardera(traff[0], traff[1], f);
    if (ut && typeof ut === 'object' && SVAR in ut) {
      const s = ut as Tagg;
      if (s.kropp) return route.fulfill({ status: s.status, contentType: s.typ, body: s.kropp });
      return json_(s.status, s.json ?? null);
    }
    return json_(200, ut);
  }

  await page.route((u) => /^\/(api|forhandsvisning|miniatyr|data)\//.test(u.pathname) && u.origin === server.url, besvara);

  return {
    adress: `${server.url}/redigera.html`,
    fragor: (metod, sokvag) => loggen.filter((f) => (!metod || f.metod === metod) && (!sokvag || f.sokvag === sokvag)),
    omatchade,
    utanHuvud,
    satt: (nyckel, mock) => void tabell.set(nyckel, mock),
    stang: async () => {
      stanger = true;
      await server.stang();
      await filserver?.stang();
    },
  };
}
