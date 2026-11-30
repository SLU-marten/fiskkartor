// Fakta om en källfil i vyn för en karta: vilken fil, resultatet av jobbet filfakta, om det är klart och
// fel när jobbet inte gick att köra. las() med samma fil gör ingenting, och en ny fil slutar vänta på
// den förra (ett gammalt svar skriver aldrig över ett nytt). Samma fil jämförs i NFC: en sökväg som
// valdes i filbläddraren (NFD från macOS) och samma sökväg sparad i katalogen (NFC) är samma fil.
import { ApiFel, andra, type Filfakta, type JobbSvar } from './api';
import { Jobbkorning } from './jobb.svelte';

/** Samma sökväg, oavsett NFC eller NFD. */
export const samma = (a: string | null, b: string | null) => (a ?? '').normalize('NFC') === (b ?? '').normalize('NFC');

export class Fillage {
  fil = $state<string | null>(null);
  fakta = $state<Filfakta | null>(null);
  klar = $state(false);
  fel = $state<string | null>(null);
  readonly korning = new Jobbkorning();

  /** `efter` körs när resultatet finns men innan `klar` blir sant (till exempel förslag på klasser). */
  async las(fil: string | null, efter?: () => Promise<void> | void): Promise<void> {
    if (samma(this.fil, fil)) return;
    this.fil = fil;
    this.fakta = null;
    this.klar = false;
    this.fel = null;
    this.korning.stoppa();
    this.korning.jobb = null;
    if (!fil) return;
    let fakta: Filfakta | null = null;
    let fel: string | null = null;
    try {
      const { jobb } = await andra<JobbSvar>('POST', '/api/filfakta', { fil });
      if (this.fil !== fil) return;
      const slut = await this.korning.starta(jobb);
      if (this.fil !== fil) return;
      if (slut?.tillstand === 'klar') fakta = slut.resultat as Filfakta;
      else fel = slut?.meddelande || this.korning.fel || 'okänt fel';
    } catch (e) {
      fel = e instanceof ApiFel ? e.message : 'okänt fel';
    }
    if (this.fil !== fil) return;
    this.fakta = fakta;
    this.fel = fel;
    await efter?.();
    if (this.fil === fil) this.klar = true;
  }

  /** Läser samma fil igen, efter ett fel. */
  forsok(efter?: () => Promise<void> | void): Promise<void> {
    const fil = this.fil;
    this.fil = null;
    return this.las(fil, efter);
  }

  avsluta(): void {
    this.korning.avsluta();
  }
}
