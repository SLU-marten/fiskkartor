// Verktygets texter som används av flera komponenter. Resten står där de används.
import type { Status } from './api';

/** "3 ändringar är inte skickade", "1 ändring är inte skickad" och "Inga ändringar väntar på att skickas". */
export function ejSkickade(n: number): string {
  if (n <= 0) return 'Inga ändringar väntar på att skickas';
  return n === 1 ? '1 ändring är inte skickad' : `${n} ändringar är inte skickade`;
}

export const STATUSTEXT: Record<Status, string> = {
  utkast: 'Utkast',
  andrad: 'Ändrad, inte skickad',
  inte_skickad: 'Publicerad, inte skickad',
  publicerad: 'Publicerad',
  dold: 'Dold',
  fel: 'Fel i raden',
  kontrolleras: 'Kontrolleras',
};

/** Jobbtyperna i klartext, för förloppet när servern inte ger något eget meddelande. */
export const JOBBTEXT: Record<string, string> = {
  skicka: 'Skickar till webbplatsen',
  borja_om: 'Börjar om från den senaste versionen',
  publicera: 'Publicerar',
  hasha: 'Kontrollerar källfilerna',
  hamta_data: 'Hämtar dataträdet',
  filfakta: 'Läser filen',
  forhandsvisning: 'Gör förhandsvisningen',
  miniatyrer: 'Gör miniatyrerna',
};

export const TILLSTANDSTEXT = {
  pagar: 'Pågår',
  klar: 'Klart',
  fel: 'Misslyckades',
  avbrutet: 'Avbrutet',
} as const;

/** Hindret "Någon annan har skickat till <gren>…" är det enda som "Börja om" löser. */
export const arAndrasSkick = (hinder: string) => hinder.startsWith('Någon annan har skickat');
