// API-klienten till den lokala R-servern, och typerna i avtalet (globala-villkor.md och api-tillagg.md).
// Alla ändrande anrop skickar X-Fiskkartor: 1, annars svarar servern 403.

import type { Karta } from '../lib/katalog';

// Katalogens kolumner i den ordning de har i katalog.xlsx (KATALOG_KOLUMNER i publicering/R/katalog.R).
export const KATALOG_KOLUMNER = [
  'id', 'titel', 'projekt', 'kalla', 'citering', 'ar', 'kvalitet', 'licens', 'kontakt',
  'sprak', 'doi', 'visas', 'fil_klassad', 'fil_kontinuerlig', 'skala_kalla', 'klasser',
  'ofargade_klasser', 'enhet', 'farg', 'art', 'vetenskapligt_namn', 'livsstadium',
  'havsomrade', 'omrade', 'rodlista', 'fiskbarometern', 'simblasa', 'livsmiljo', 'lager',
] as const;
export type KatalogKolumn = (typeof KATALOG_KOLUMNER)[number];

export type Rad = Record<KatalogKolumn, string | null>; // visas: 'ja' | 'nej' | 'utkast'
export type Status = 'utkast' | 'andrad' | 'inte_skickad' | 'publicerad' | 'dold' | 'fel' | 'kontrolleras';
// version: kartans aktuella version (heltal), null när den inte är publicerad (api-tillagg.md).
export type KartRad = { rad: Rad; status: Status; fel: string[]; version: number | null };
export type Lage = {
  installningar: { repo: string; filrot: string; data: string } | null;
  meddelanden: string[];
  kanSkicka: boolean;
  ejSkickade: number;
  jobb: string | null;
  // Vad GitHub sa om inloggningen: 'saknas' (inte inloggad), 'nekad' (kontot får inte skicka) eller null.
  inloggning: 'saknas' | 'nekad' | null;
  // Sant när servern kan öppna datorns mappdialog (Windows och macOS): då visas Bläddra i Inställningar.
  mappdialog: boolean;
  // Repot som startfilen ligger i, föreslaget i Inställningar första gången.
  startrepo: string | null;
};
// POST /api/valj-mapp: sokvag är null när man avbröt dialogen.
export type ValjMappSvar = { sokvag: string | null };
/** POST /api/valj-filer: de valda .tif-filernas sökvägar (tom när man avbröt) och namnen på andra filer som hoppades över. */
export type ValjFilerSvar = { filer: string[]; ovriga: string[] };
export type Kontroll = { typ: 'ok' | 'varning' | 'fel'; text: string };
// upplosning, bredd, hojd, min och max är null när filen inte gick att läsa eller saknar värden (varden är då []).
export type Filfakta = {
  epsg: number | null;
  crs: string;
  upplosning: number | null;
  bredd: number | null;
  hojd: number | null;
  varden: number[] | null;
  min: number | null;
  max: number | null;
  nodata: number | null;
  bytes: number;
  webbBytes: number;
  /** Falskt när filen inte hittas (till exempel originalet till en publicerad karta på en annan dator). */
  finns?: boolean;
  kontroll: Kontroll[];
};
export type Forslag = {
  fil: string;
  titel: string | null;
  id: string | null;
  art: string | null;
  artKand: boolean;
  livsstadium: string | null;
  omrade: string | null;
  ar: number | null;
  kontinuerlig: string[];
};
export type Andring = { id: string; falt: string; fore: string | null; efter: string | null };
export type Skickas = {
  kartor: { id: string; titel: string }[];
  /** Publicerade kartor som är borttagna i verktyget: de försvinner från webbplatsen. */
  borttagna?: { id: string; titel: string }[];
  katalog: boolean;
  silhuetter: string[];
  hinder: string[];
  // Vad GitHub sa om inloggningen, som i Lage: då visar dialogen knappen för att logga in.
  inloggning?: 'saknas' | 'nekad' | null;
};
export type Jobb = {
  id: string;
  typ: string;
  tillstand: 'pagar' | 'klar' | 'fel' | 'avbrutet';
  andel: number | null;
  meddelande: string;
  resultat: unknown;
};

// Svaren per anrop (api-tillagg.md ändrar några av svaren i globala-villkor.md).
export type KartorSvar = { kartor: KartRad[]; jobb: string | null };
// publicerad är katalog.json-posten (portalens Karta: versioner, visas som boolean, ar som tal) eller null.
export type KartaSvar = KartRad & { publicerad: Karta | null };
export type SparaSvar = KartRad & { meddelanden?: string[] };
export type FlerasvarMedMeddelanden = { andringar: Andring[]; meddelanden?: string[] };
export type DoljSvar = { kartor: KartRad[]; meddelanden?: string[] };
/** POST /api/ta-bort { ids, avenPublicerade }: id:na för de borttagna kartorna. Publicerade tas bara bort med avenPublicerade. */
export type TaBortSvar = { borttagna: string[]; meddelanden?: string[] };
export type JobbSvar = { jobb: string };
// fil: Excelfilen med de egna raderna (null när inga rader behövde sparas); mapp: mappen mina-andringar
// (null när inget kopierades); kopior: alla kopierade filer (api-tillagg.md).
export type BorjaOmResultat = { fil: string | null; mapp: string | null; kopior: string[] };
export type FilerSvar = { mappar: string[]; filer: { namn: string; bytes: number }[] };
/** Förhandsvisningen. min och max finns för ett lager med andra värden än sannolikheter (rollen varde). */
export type ForhandsvisningResultat = { url: string; fil: string; epsg: number; hash: string; min?: number; max?: number };
// GET /api/kallfiler: källfiler som katalogen anger relativt till mappen för källfiler (äldre kartor), hur
// många av dem som hittas där och den första mappen de ligger i (till exempel "Data not in app"), eller "".
export type KallfilerSvar = { antal: number; hittas: number; mapp: string };
export type MiniatyrResultat = Record<string, string | null>;
export type PubliceraResultat = { id: string; status: string; meddelande: string }[];
export type ArtSvar = { arter: { namn: string; latin: string; antal: number; silhuett: boolean }[] };

/** Ett fel från API:et: `message` är servern svenska text, `status` HTTP-statusen (0 när servern inte nåddes). */
export class ApiFel extends Error {
  status: number;
  constructor(status: number, text: string) {
    super(text);
    this.name = 'ApiFel';
    this.status = status;
  }
}

/**
 * Anropar API:et och ger den tolkade JSON-kroppen. Ändrande anrop (allt utom GET och HEAD) får
 * X-Fiskkartor: 1. Ett svar som inte är lyckat kastar ApiFel med svarets `fel`.
 */
export async function hamta<T>(sokvag: string, init: RequestInit = {}): Promise<T> {
  const metod = (init.method ?? 'GET').toUpperCase();
  const huvuden = new Headers(init.headers);
  if (metod !== 'GET' && metod !== 'HEAD') huvuden.set('X-Fiskkartor', '1');
  let svar: Response;
  try {
    svar = await fetch(sokvag, { ...init, method: metod, headers: huvuden });
  } catch (e) {
    if (e instanceof DOMException && e.name === 'AbortError') throw e;
    throw new ApiFel(0, 'Det går inte att nå verktyget. Har redigera() stängts?');
  }
  let kropp: unknown = null;
  const text = await svar.text();
  try {
    kropp = text ? JSON.parse(text) : null;
  } catch {
    kropp = null;
  }
  if (!svar.ok) {
    const fel = (kropp as { fel?: unknown } | null)?.fel;
    throw new ApiFel(svar.status, typeof fel === 'string' && fel ? fel : `Verktyget svarade med felet ${svar.status}.`);
  }
  return kropp as T;
}

/** Ett ändrande anrop med JSON-kropp: andra('PUT', '/api/kartor/x', { rad, grund }). */
export function andra<T>(metod: 'POST' | 'PUT', sokvag: string, kropp?: unknown): Promise<T> {
  return hamta<T>(sokvag, {
    method: metod,
    ...(kropp === undefined ? {} : { body: JSON.stringify(kropp), headers: { 'Content-Type': 'application/json' } }),
  });
}

const JOBBINTERVALL = 500;

function avbrutet(): DOMException {
  return new DOMException('Väntan på jobbet avbröts.', 'AbortError');
}

/**
 * Frågar efter jobbet direkt och sedan var 500 ms tills `tillstand` inte längre är `pagar`, och ger
 * varje läge till `vid`. Med `signal` slutar den fråga när signalen avbryts (till exempel när
 * komponenten som väntar tas bort) och löftet förkastas med ett AbortError. Ett misslyckat anrop
 * kastar ApiFel.
 */
export async function vantaJobb(id: string, vid: (j: Jobb) => void, signal?: AbortSignal): Promise<Jobb> {
  for (;;) {
    if (signal?.aborted) throw avbrutet();
    const j = await hamta<Jobb>(`/api/jobb/${encodeURIComponent(id)}`, { signal });
    if (signal?.aborted) throw avbrutet();
    vid(j);
    if (j.tillstand !== 'pagar') return j;
    await new Promise<void>((klar, fel) => {
      const timer = setTimeout(() => {
        signal?.removeEventListener('abort', avbryt);
        klar();
      }, JOBBINTERVALL);
      const avbryt = () => {
        clearTimeout(timer);
        fel(avbrutet());
      };
      signal?.addEventListener('abort', avbryt, { once: true });
    });
  }
}
