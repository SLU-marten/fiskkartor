// Portalens karta: vy i SWEREF 99 TM, CARTO Positron under och ett COG-lager i taget.
import Map from 'ol/Map.js';
import View from 'ol/View.js';
import Attribution from 'ol/control/Attribution.js';
import Control from 'ol/control/Control.js';
import ScaleLine from 'ol/control/ScaleLine.js';
import Zoom from 'ol/control/Zoom.js';
import { intersects, type Extent } from 'ol/extent.js';
import type WebGLTileLayer from 'ol/layer/WebGLTile.js';
import { transform, transformExtent } from 'ol/proj.js';
import { kartUrl, type KartFil, type Klass, type Roll } from '../lib/katalog';
import { skapaCarto, skapaOsm } from './bakgrund';
import { skapaCogLager } from './lager';
import { registreraProjektioner } from './projektioner';
import { klassadStil, kontinuerligStil, type Fargskala } from './stil';

export type { KartFil };
export type Bakgrund = 'carto' | 'ingen';
/**
 * Hur ett lager ritas: färgskala, skalans gränser (i lagrets värden) och lagrets skala (lagrat värde /
 * skala = värdet; 1000 för sannolikheter, 1 för andra värden). Standard Hav, 0–1 och 1000.
 */
export type Utseende = { palett?: Fargskala; min?: number; max?: number; skala?: number };
/** Vilken bakgrundskarta som visas när bakgrunden är på: CARTO (portalen) eller OpenStreetMap (redigeringsverktyget). */
export type Bakgrundskalla = 'carto' | 'osm';
export const VY = 'EPSG:3006';

// Font Awesome Free 6.7.2 (faExpand), CC BY 4.0, https://fontawesome.com/license/free
const FULL_VY_IKON =
  '<svg aria-hidden="true" focusable="false" viewBox="0 0 448 512" width="15.75" height="18" fill="currentColor"><path d="M32 32C14.3 32 0 46.3 0 64l0 96c0 17.7 14.3 32 32 32s32-14.3 32-32l0-64 64 0c17.7 0 32-14.3 32-32s-14.3-32-32-32L32 32zM64 352c0-17.7-14.3-32-32-32s-32 14.3-32 32l0 96c0 17.7 14.3 32 32 32l96 0c17.7 0 32-14.3 32-32s-14.3-32-32-32l-64 0 0-64zM320 32c-17.7 0-32 14.3-32 32s14.3 32 32 32l64 0 0 64c0 17.7 14.3 32 32 32s32-14.3 32-32l0-96c0-17.7-14.3-32-32-32l-96 0zM448 352c0-17.7-14.3-32-32-32s-32 14.3-32 32l0 64-64 0c-17.7 0-32 14.3-32 32s14.3 32 32 32l96 0c17.7 0 32-14.3 32-32l0-96z"/></svg>';

/** Knappen Full vy under zoomknapparna: visar hela kartan. Namnet sätts på sidans språk av Karta.svelte. */
function fullVyKontroll(passa: () => void): Control {
  const knapp = document.createElement('button');
  knapp.type = 'button';
  knapp.innerHTML = FULL_VY_IKON;
  knapp.addEventListener('click', passa);
  const ruta = document.createElement('div');
  ruta.className = 'ol-full-vy ol-unselectable ol-control';
  ruta.appendChild(knapp);
  return new Control({ element: ruta });
}
export const NODATA: Record<Roll, number> = { klassad: 255, kontinuerlig: 65535 };

/** Nodata för en fil med rollen roll och skalan skala (float32-filer med skala 1 har NaN). */
export const nodataFor = (roll: Roll, skala = 1000) => (roll === 'kontinuerlig' && skala === 1 ? Number.NaN : NODATA[roll]);

export type Kartan = {
  karta: Map;
  /** Byter datalager. Vyn ligger kvar. */
  /** `utseende`: färgskala, och för kontinuerliga lager skalans gränser och lagrets skala. */
  visa(kf: KartFil, roll: Roll, klasser: Klass[], utseende?: Utseende): WebGLTileLayer;
  /** Anpassar vyn efter datalagrets utbredning. `animera` låter vyn glida dit (som zoomknapparna). */
  passa(opt?: { animera?: boolean }): Promise<void>;
  /**
   * Anpassar vyn efter datalagret bara om vyn inte visar något av det, till exempel när en karta över ett
   * annat område öppnas med vyn från den förra kartan.
   */
  passaOmUtanfor(): Promise<void>;
  setOpacitet(o: number): void;
  setBakgrund(b: Bakgrund): void;
  lager(): WebGLTileLayer | null;
  /** Antal rendercomplete medan datalagrets källa är klar. */
  renderingar(): number;
  /** Om datalagrets rutor laddas just nu. Bakgrundskartans rutor räknas inte. */
  dataLaddar(): boolean;
  /** f anropas när dataLaddar() ändras. Ger en funktion som slutar lyssna. */
  vidDataladdning(f: (laddar: boolean) => void): () => void;
};

declare global {
  interface Window {
    /** För E2E-testerna. pixelFor ger sidkoordinater. */
    __karta?: { karta: Map; rendercomplete: number; pixelFor(x: number, y: number, epsg: number): [number, number] };
  }
}

/** tangentbord: elementet som tar emot tangenterna för att flytta och zooma (det ska ha tabindex). */
export function skapaKarta(
  mal: HTMLElement,
  opt: { bakgrund: Bakgrund; cartoNyckel: string; dataUrl: string; tangentbord?: HTMLElement; bakgrundskalla?: Bakgrundskalla },
): Kartan {
  registreraProjektioner();
  const vy = new View({ projection: VY });
  const carto = opt.bakgrundskalla === 'osm' ? skapaOsm() : skapaCarto(opt.cartoNyckel);
  carto.setVisible(opt.bakgrund === 'carto');
  const karta = new Map({
    target: mal,
    layers: [carto],
    view: vy,
    // Full vy direkt efter zoomknapparna, också i tabbordningen.
    controls: [new Zoom(), fullVyKontroll(() => void passa({ animera: true }).catch(() => {})), new ScaleLine(), new Attribution({ collapsible: false })],
    keyboardEventTarget: opt.tangentbord,
  });
  let lager: WebGLTileLayer | null = null;
  let opacitet = 1;
  let antal = 0;
  // Datalagrets rutor som laddas. Kartans loadend (alla lager klara) nollställer, så att en ruta som
  // slängdes medan den laddades aldrig kan lämna räkningen hängande längre än förut.
  let laddas = 0;
  const lyssnare = new Set<(laddar: boolean) => void>();
  const satt = (n: number) => {
    const fore = laddas > 0;
    laddas = Math.max(0, n);
    if (fore !== laddas > 0) for (const f of lyssnare) f(laddas > 0);
  };
  karta.on('loadend', () => satt(0));

  /** Datalagrets utbredning i vyns projektion, eller null innan ett lager visas. */
  const utbredning = async (): Promise<Extent | null> => {
    const kalla = lager?.getSource();
    if (!kalla) return null;
    const v = await kalla.getView();
    return transformExtent(v.extent!, v.projection!, VY);
  };
  const passa = async ({ animera = false } = {}) => {
    const u = await utbredning();
    const lugn = typeof matchMedia === 'function' && matchMedia('(prefers-reduced-motion: reduce)').matches;
    if (u) vy.fit(u, { padding: [24, 24, 24, 24], duration: animera && !lugn ? 250 : undefined });
  };

  // Kartan säger rendercomplete även innan COG-filens huvud är läst. Räkna bara när källan är klar.
  karta.on('rendercomplete', () => {
    if (lager?.getSource()?.getState() !== 'ready') return;
    antal += 1;
    if (window.__karta) window.__karta.rendercomplete = antal;
  });
  window.__karta = {
    karta,
    rendercomplete: 0,
    // Sidkoordinater (inte kartans egna), så att testerna kan flytta musen dit.
    pixelFor: (x, y, epsg) => {
      const [px, py] = karta.getPixelFromCoordinate(transform([x, y], `EPSG:${epsg}`, VY));
      const ruta = karta.getTargetElement()?.getBoundingClientRect() ?? { left: 0, top: 0 };
      return [ruta.left + px, ruta.top + py];
    },
  };

  return {
    karta,
    visa(kf, roll, klasser, utseende = {}) {
      const { palett, min = 0, max = 1, skala = 1000 } = utseende;
      const nodata = nodataFor(roll, skala);
      const stil = roll === 'klassad' ? klassadStil(klasser, palett) : kontinuerligStil(skala, min, max, nodata, palett);
      const ny = skapaCogLager(kartUrl(kf, opt.dataUrl), kf.epsg, nodata, stil);
      ny.setOpacity(opacitet);
      if (lager) {
        const gammalt = lager;
        karta.removeLayer(gammalt);
        // OpenLayers förladdar grövre nivåer i en setTimeout efter varje ritning (preload). Släpps
        // lagret direkt kan en sådan förladdning köras på det släppta lagret och kasta ett fel, så
        // lagret släpps en stund efter att det tagits bort.
        setTimeout(() => gammalt.dispose(), 100);
      }
      karta.addLayer(ny);
      lager = ny;
      satt(0);
      const kalla = ny.getSource();
      kalla?.on('tileloadstart', () => lager === ny && satt(laddas + 1));
      kalla?.on('tileloadend', () => lager === ny && satt(laddas - 1));
      kalla?.on('tileloaderror', () => lager === ny && satt(laddas - 1));
      return ny;
    },
    passa,
    async passaOmUtanfor() {
      const u = await utbredning();
      const storlek = karta.getSize();
      if (u && storlek && !intersects(vy.calculateExtent(storlek), u)) await passa();
    },
    setOpacitet(o) {
      opacitet = o;
      lager?.setOpacity(o);
    },
    setBakgrund(b) {
      carto.setVisible(b === 'carto');
    },
    lager: () => lager,
    renderingar: () => antal,
    dataLaddar: () => laddas > 0,
    vidDataladdning(f) {
      lyssnare.add(f);
      return () => lyssnare.delete(f);
    },
  };
}
