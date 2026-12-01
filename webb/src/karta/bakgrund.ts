import type ImageTile from 'ol/ImageTile.js';
import TileLayer from 'ol/layer/Tile.js';
import XYZ from 'ol/source/XYZ.js';

const CARTO = 'https://basemaps.cartocdn.com/rastertiles/light_all/{z}/{x}/{y}.png';
export const CARTO_ATTRIBUTION =
  '© <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>, © <a href="https://carto.com/attributions">CARTO</a>';

/** CARTO Positron. Nyckeln läggs bara till när den finns (en webbläsarnyckel, begränsad till portalens adresser). */
export function cartoUrl(nyckel: string): string {
  return nyckel ? `${CARTO}?key=${encodeURIComponent(nyckel)}` : CARTO;
}

/** Bakgrundskartan som lager. className skiljer den från datalagret, t.ex. när kartan sparas som bild. */
export function skapaCarto(nyckel: string): TileLayer<XYZ> {
  return new TileLayer({
    className: 'bakgrund',
    source: new XYZ({ url: cartoUrl(nyckel), crossOrigin: 'anonymous', maxZoom: 20, attributions: CARTO_ATTRIBUTION }),
  });
}

const OSM = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
export const OSM_ATTRIBUTION = '© <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors';

/**
 * OpenStreetMaps karta, för redigeringsverktyget: CARTO ger rutor med "API key required" utan nyckel,
 * och portalens nyckel gäller bara portalens adresser. OpenStreetMap vill veta varifrån rutorna begärs,
 * men verktygets sidor skickar ingen Referer (Referrer-Policy: no-referrer), så rutorna begärs med
 * sidans ursprung (http://127.0.0.1:<port>/) och inget mer.
 */
export function skapaOsm(): TileLayer<XYZ> {
  return new TileLayer({
    className: 'bakgrund',
    source: new XYZ({
      url: OSM,
      crossOrigin: 'anonymous',
      maxZoom: 19,
      attributions: OSM_ATTRIBUTION,
      tileLoadFunction: (tile, src) => {
        const bild = (tile as ImageTile).getImage() as HTMLImageElement;
        bild.referrerPolicy = 'strict-origin-when-cross-origin';
        bild.src = src;
      },
    }),
  });
}
