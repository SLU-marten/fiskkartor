// Verktygets läge (GET /api/lage), delat av sidhuvudet, Skicka-dialogen och vyerna. Vyer som ändrar
// något som räknas som "ej skickat" anropar laddaLage() efteråt, så att antalet i sidhuvudet stämmer.
import { ApiFel, hamta, type Lage } from './api';

// foljd: id på jobbet som en komponent redan väntar på, så att sidans jobbrad inte väntar på samma jobb.
// klara: räknas upp varje gång ett jobb som sidan följer är slut, så att kartlistan kan läsas om.
export const lagestate = $state<{ lage: Lage | null; fel: string | null; foljd: string | null; klara: number }>({
  lage: null,
  fel: null,
  foljd: null,
  klara: 0,
});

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
