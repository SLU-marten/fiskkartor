// Verktygets texter som används av flera komponenter. Resten står där de används.
import type { Status } from './api';

/** "3 ändringar är inte skickade", "1 ändring är inte skickad" och "Inga ändringar väntar på att skickas". */
export function ejSkickade(n: number): string {
  if (n <= 0) return 'Inga ändringar väntar på att skickas';
  return n === 1 ? '1 ändring är inte skickad' : `${n} ändringar är inte skickade`;
}

export const STATUSTEXT: Record<Status, string> = {
  utkast: 'Utkast',
  andrad: 'Ändrad',
  inte_skickad: 'Inte skickad',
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
  logga_in: 'Loggar in på GitHub',
  filfakta: 'Läser filen',
  forhandsvisning: 'Gör förhandsvisningen',
  miniatyrer: 'Gör miniatyrerna',
};

/** Utfallet för en karta i publiceringsjobbet (status från publicera()). */
export const PUBLICERINGSTEXT: Record<string, string> = {
  publicerad: 'publicerad',
  uppdaterad: 'uppdaterad',
  oförändrad: 'oförändrad',
  dold: 'dold',
  utkast: 'inte publicerad (ett utkast)',
  fel: 'gick inte att publicera',
};

export const TILLSTANDSTEXT = {
  pagar: 'Pågår',
  klar: 'Klart',
  fel: 'Misslyckades',
  avbrutet: 'Avbrutet',
} as const;

/**
 * Hindren som "Börja om från deras version" löser: "Någon annan har skickat till <gren>…" och ett dataträd
 * som hämtades med en äldre version och skiljer sig från grenen data.
 */
export const arAndrasSkick = (hinder: string) =>
  hinder.startsWith('Någon annan har skickat') || hinder.startsWith('Dataträdet hämtades med en äldre version');

/**
 * Jobb som skickar eller hämtar med Git går inte att avbryta: att stoppa R stoppar inte git, som kan gå klart
 * ändå (servern svarar 409). Avbryt visas bara för andra jobb.
 */
export const kanAvbrytas = (typ: string) => !['skicka', 'borja_om', 'hamta_data', 'logga_in'].includes(typ);
