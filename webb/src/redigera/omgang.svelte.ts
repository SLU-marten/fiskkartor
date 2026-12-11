// Omgången som pågår, på modulnivå: den finns kvar när man lämnar vyn och kommer tillbaka (till
// exempel via "Lägg till" för en art utan silhuett), så att inget man fyllt i försvinner. Här finns bara
// data; vyn (vyer/Omgang.svelte) kör anropen och jobben. Fakta om filerna, serverns kontroll och
// miniatyrerna sparas per fil (filnyckel), så att inget görs om när vyn visas igen.
import { SvelteMap } from 'svelte/reactivity';
import type { Filfakta } from './api';
import { tolkaKlasser } from './kartrad';
import type { Klass } from '../lib/katalog';
import type { KatalogKolumn } from './api';
import type { Lager, Omgangsrad, Utfall } from './omgang';
import type { LagerInst } from './lager';

export type Steg = 1 | 2 | 3 | 4;
export type Faktapost = { fakta: Filfakta | null; fel: string | null };
/** Serverns kontroll av en rad: raden som skickades (JSON), dess id och felen. */
export type Serverkontroll = { text: string; id: string | null; fel: string[] };

class Omgangslage {
  steg = $state<Steg>(1);
  rader = $state<Omgangsrad[]>([]);
  gemensamt = $state<Lager>({});
  /** Gemensamma fält som fortfarande är förslag från andra kartor. */
  gemForslag = $state<KatalogKolumn[]>([]);
  /** De gemensamma klasserna som tabell, så att en klass utan namn står kvar medan man skriver. */
  gemKlasser = $state<Klass[] | null>(tolkaKlasser(null, null));
  /** Lagrens namn, färgskala, värden och klasser per lagernyckel, för alla modeller med flera filer. */
  lagerinst = $state<Record<string, LagerInst>>({});
  /** Användaren vill ha varje fil som en egen karta, också filer från samma modell. */
  utanLager = $state(false);
  /** Miniatyrernas adresser per filnyckel; null när miniatyren inte gick att göra. */
  miniatyrer = $state<Record<string, string | null>>({});
  miniatyrjobb = $state<string | null>(null);
  miniatyrfel = $state<string | null>(null);
  fakta = new SvelteMap<string, Faktapost>();
  kontroll = new SvelteMap<string, Serverkontroll>();
  /** Den valda raden (filnyckel), som visas större. */
  vald = $state<string | null>(null);
  excel = $state<{ ifyllda: number; okanda: string[] } | null>(null);
  arbete = $state<'sparar' | 'publicerar' | null>(null);
  utfall = $state<Utfall[] | null>(null);

  nollstall(): void {
    this.steg = 1;
    this.rader = [];
    this.gemensamt = {};
    this.gemForslag = [];
    this.gemKlasser = tolkaKlasser(null, null);
    this.lagerinst = {};
    this.utanLager = false;
    this.miniatyrer = {};
    this.miniatyrjobb = null;
    this.miniatyrfel = null;
    this.fakta.clear();
    this.kontroll.clear();
    this.vald = null;
    this.excel = null;
    this.arbete = null;
    this.utfall = null;
  }
}

export const omgang = new Omgangslage();
