// Kör ett bakgrundsjobb i en komponent: frågar med vantaJobb, visar det senaste läget och slutar fråga
// när komponenten tas bort (anropa stoppa() i onDestroy) eller när jobbet avbryts.
import { ApiFel, andra, vantaJobb, type Jobb } from './api';

export class Jobbkorning {
  jobb = $state<Jobb | null>(null);
  fel = $state<string | null>(null);
  #styr: AbortController | null = null;
  #avslutad = false;

  /** Sant efter avsluta(): då börjar starta() aldrig om. */
  get avslutad(): boolean {
    return this.#avslutad;
  }

  get pagar(): boolean {
    return this.jobb?.tillstand === 'pagar';
  }

  /** Väntar på jobbet. Ger det sista läget, eller null om väntan stoppades eller frågan misslyckades (då står texten i `fel`). */
  async starta(id: string): Promise<Jobb | null> {
    this.stoppa();
    if (this.#avslutad) return null;
    const styr = new AbortController();
    this.#styr = styr;
    this.fel = null;
    this.jobb = null;
    try {
      return await vantaJobb(id, (j) => (this.jobb = j), styr.signal);
    } catch (e) {
      if (e instanceof DOMException && e.name === 'AbortError') return this.jobb;
      this.fel = e instanceof ApiFel ? e.message : 'Jobbet gick inte att följa.';
      return null;
    } finally {
      if (this.#styr === styr) this.#styr = null;
    }
  }

  /** POST /api/jobb/:id/avbryt. Servern svarar när jobbet har stannat; pågår det ändå väntar vi vidare. */
  async avbryt(): Promise<void> {
    const id = this.jobb?.id;
    if (!id) return;
    try {
      const j = await andra<Jobb>('POST', `/api/jobb/${encodeURIComponent(id)}/avbryt`);
      this.jobb = j;
      if (j.tillstand !== 'pagar') this.#styr?.abort();
    } catch (e) {
      this.fel = e instanceof ApiFel ? e.message : 'Jobbet gick inte att avbryta.';
    }
  }

  /** Slutet för komponenten som äger väntan: stoppar och hindrar att starta() börjar fråga efteråt. */
  avsluta(): void {
    this.#avslutad = true;
    this.stoppa();
  }

  stoppa(): void {
    this.#styr?.abort();
    this.#styr = null;
  }
}
