// API-klienten: fel med svarets text, huvudet X-Fiskkartor på ändrande anrop och jobbfrågan.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { ApiFel, andra, hamta, vantaJobb, type Jobb } from '../../src/redigera/api';

type Anrop = { url: string; init?: RequestInit };
let anrop: Anrop[];

function lat(...svar: Array<{ status?: number; json?: unknown; text?: string }>) {
  let i = 0;
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string, init?: RequestInit) => {
      anrop.push({ url, init });
      const s = svar[Math.min(i++, svar.length - 1)];
      return new Response(s.text ?? JSON.stringify(s.json ?? null), {
        status: s.status ?? 200,
        headers: { 'Content-Type': s.text !== undefined ? 'text/plain' : 'application/json' },
      });
    }),
  );
}

const jobb = (tillstand: Jobb['tillstand'], extra: Partial<Jobb> = {}): Jobb => ({
  id: 'j1',
  typ: 'skicka',
  tillstand,
  andel: null,
  meddelande: '',
  resultat: null,
  ...extra,
});

beforeEach(() => {
  anrop = [];
});
afterEach(() => {
  vi.unstubAllGlobals();
  vi.useRealTimers();
});

describe('hamta', () => {
  it('kastar ApiFel med svarets text och status', async () => {
    lat({ status: 409, json: { fel: 'Raden har ändrats i Excel.' } });
    const fel: any = await hamta('/api/kartor/x', { method: 'PUT' }).catch((e: unknown) => e);
    expect(fel).toBeInstanceOf(ApiFel);
    expect(fel.message).toBe('Raden har ändrats i Excel.');
    expect(fel.status).toBe(409);
  });

  it('ger en svensk text när svaret inte är JSON', async () => {
    lat({ status: 500, text: '<html>boom</html>' });
    const fel: any = await hamta('/api/lage').catch((e: unknown) => e);
    expect(fel).toBeInstanceOf(ApiFel);
    expect(fel.message).toMatch(/500/);
  });

  it('ger ApiFel när verktyget inte går att nå', async () => {
    vi.stubGlobal('fetch', vi.fn(async () => Promise.reject(new TypeError('Failed to fetch'))));
    const fel: any = await hamta('/api/lage').catch((e: unknown) => e);
    expect(fel).toBeInstanceOf(ApiFel);
    expect(fel.status).toBe(0);
    expect(fel.message).toMatch(/nå verktyget/);
  });

  it('lägger X-Fiskkartor på allt utom GET', async () => {
    lat({ json: {} });
    await hamta('/api/lage');
    await hamta('/api/lage', { method: 'HEAD' });
    await hamta('/api/skicka', { method: 'POST' });
    await andra('PUT', '/api/installningar', { repo: 'a' });
    const huvud = (a: Anrop) => new Headers(a.init?.headers).get('X-Fiskkartor');
    expect(anrop.map(huvud)).toEqual([null, null, '1', '1']);
    expect(anrop[3].init?.body).toBe('{"repo":"a"}');
    expect(new Headers(anrop[3].init?.headers).get('Content-Type')).toBe('application/json');
  });
});

describe('vantaJobb', () => {
  it('frågar var 500 ms tills jobbet inte längre pågår och ger varje läge till återanropet', async () => {
    vi.useFakeTimers();
    lat({ json: jobb('pagar', { andel: 0.2 }) }, { json: jobb('pagar', { andel: 0.7 }) }, { json: jobb('klar', { andel: 1 }) });
    const lagen: Jobb[] = [];
    const klart = vantaJobb('j1', (j) => lagen.push(j));
    await vi.advanceTimersByTimeAsync(0);
    expect(anrop).toHaveLength(1);
    await vi.advanceTimersByTimeAsync(499);
    expect(anrop).toHaveLength(1);
    await vi.advanceTimersByTimeAsync(1);
    expect(anrop).toHaveLength(2);
    await vi.advanceTimersByTimeAsync(500);
    expect((await klart).tillstand).toBe('klar');
    expect(lagen.map((j) => j.andel)).toEqual([0.2, 0.7, 1]);
    expect(anrop.map((a) => a.url)).toEqual(['/api/jobb/j1', '/api/jobb/j1', '/api/jobb/j1']);
  });

  it('slutar fråga när signalen avbryts', async () => {
    vi.useFakeTimers();
    lat({ json: jobb('pagar') });
    const ac = new AbortController();
    const klart = vantaJobb('j1', () => {}, ac.signal).catch((e: unknown) => e as any);
    await vi.advanceTimersByTimeAsync(0);
    ac.abort();
    const fel = await klart;
    expect(fel).toBeInstanceOf(DOMException);
    expect(fel.name).toBe('AbortError');
    const antal = anrop.length;
    await vi.advanceTimersByTimeAsync(5000);
    expect(anrop).toHaveLength(antal);
  });

  it('kastar ApiFel om jobbfrågan misslyckas', async () => {
    vi.useFakeTimers();
    lat({ status: 404, json: { fel: 'Jobbet finns inte.' } });
    const klart = vantaJobb('x', () => {}).catch((e: unknown) => e as any);
    await vi.advanceTimersByTimeAsync(0);
    expect((await klart).message).toBe('Jobbet finns inte.');
  });
});
