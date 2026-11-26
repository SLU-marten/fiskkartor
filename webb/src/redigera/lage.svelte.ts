// Verktygets läge (GET /api/lage), delat av sidhuvudet, Skicka-dialogen och vyerna. Vyer som ändrar
// något som räknas som "ej skickat" anropar laddaLage() efteråt, så att antalet i sidhuvudet stämmer.
import { ApiFel, hamta, type Lage } from './api';

// foljd: id på jobbet som en komponent redan väntar på, så att sidans jobbrad inte väntar på samma jobb.
export const lagestate = $state<{ lage: Lage | null; fel: string | null; foljd: string | null }>({ lage: null, fel: null, foljd: null });

export async function laddaLage(): Promise<Lage | null> {
  try {
    lagestate.lage = await hamta<Lage>('/api/lage');
    lagestate.fel = null;
  } catch (e) {
    lagestate.fel = e instanceof ApiFel ? e.message : 'Läget gick inte att hämta.';
  }
  return lagestate.lage;
}

export function sattLage(l: Lage): void {
  lagestate.lage = l;
  lagestate.fel = null;
}
