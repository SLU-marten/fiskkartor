// Jobbkorning: väntan som har avslutats får aldrig börja om.
import { afterEach, describe, expect, it, vi } from 'vitest';
import { Jobbkorning } from '../../src/redigera/jobb.svelte';

afterEach(() => vi.unstubAllGlobals());

describe('Jobbkorning', () => {
  it('börjar inte fråga efter avsluta(), även om starta() anropas efteråt', async () => {
    const fetchMock = vi.fn(async () => new Response('{}'));
    vi.stubGlobal('fetch', fetchMock);
    const k = new Jobbkorning();
    k.avsluta();
    expect(await k.starta('j1')).toBeNull();
    expect(fetchMock).not.toHaveBeenCalled();
    expect(k.avslutad).toBe(true);
  });

  it('stoppa() ensam hindrar inte en ny väntan', async () => {
    const fetchMock = vi.fn(async () => new Response(JSON.stringify({ id: 'j1', typ: 'x', tillstand: 'klar', andel: 1, meddelande: '', resultat: null })));
    vi.stubGlobal('fetch', fetchMock);
    const k = new Jobbkorning();
    k.stoppa();
    expect((await k.starta('j1'))?.tillstand).toBe('klar');
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });
});
