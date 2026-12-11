// Portalens karta: vy i SWEREF 99 TM, CARTO Positron under och ett COG-lager i taget.
import Map from 'ol/Map.js';
import View from 'ol/View.js';
import Attribution from 'ol/control/Attribution.js';
import ScaleLine from 'ol/control/ScaleLine.js';
import Zoom from 'ol/control/Zoom.js';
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
export const NODATA: Record<Roll, number> = { klassad: 255, kontinuerlig: 65535 };

/** Nodata för en fil med rollen roll och skalan skala (float32-filer med skala 1 har NaN). */
export const nodataFor = (roll: Roll, skala = 1000) => (roll === 'kontinuerlig' && skala === 1 ? Number.NaN : NODATA[roll]);

export type Kartan = {
  karta: Map;
  /** Byter datalager. Vyn ligger kvar. */
  /** `utseende`: färgskala, och för kontinuerliga lager skalans gränser och lagrets skala. */
  visa(kf: KartFil, roll: Roll, klasser: Klass[], utseende?: Utseende): WebGLTileLayer;
  /** Anpassar vyn efter datalagrets utbredning. */
  passa(): Promise<void>;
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
    controls: [new Zoom(), new ScaleLine(), new Attribution({ collapsible: false })],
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
        karta.removeLayer(lager);
        lager.dispose();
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
    async passa() {
      const kalla = lager?.getSource();
      if (!kalla) return;
      const v = await kalla.getView();
      vy.fit(transformExtent(v.extent!, v.projection!, VY), { padding: [24, 24, 24, 24] });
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
