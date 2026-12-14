<script lang="ts">
  import { onDestroy, onMount } from 'svelte';
  import 'ol/ol.css';
  import Pekarvarde from './Pekarvarde.svelte';
  import { skapaKarta, type Bakgrund, type Bakgrundskalla, type KartFil, type Kartan, type Utseende } from '../karta/karta';
  import type { Klass, Roll } from '../lib/katalog';
  import { kartlage } from '../lib/permalank';
  import type { Sprak } from '../lib/rutt';
  import { t } from '../lib/text';

  type Props = {
    kf: KartFil;
    roll: Roll;
    klasser: Klass[];
    /** Färgskala och skalans gränser (standard Hav och 0–1). */
    utseende?: Utseende;
    /** Originalets cellstorlek i meter. */
    upplosning: number;
    opacitet: number;
    bakgrund: Bakgrund;
    cartoNyckel: string;
    dataUrl: string;
    lang: Sprak;
    /**
   * Vyn från adressen (en permanent länk). Saknas den, eller visar den inget av kartan, anpassas vyn
   * efter kartan. Läses bara första gången: därefter ligger vyn kvar när kf byts.
   */
    start?: { x: number; y: number; upp: number };
    onflytt?: (lage: { x: number; y: number; upp: number }) => void;
    onklar?: (kartan: Kartan) => void;
    /** Bakgrundskartan när bakgrund är 'carto': CARTO (standard) eller OpenStreetMap. Läses bara första gången. */
    bakgrundskalla?: Bakgrundskalla;
  };
  let { kf, roll, klasser, utseende = {}, upplosning, opacitet, bakgrund, cartoNyckel, dataUrl, lang, start, onflytt, onklar, bakgrundskalla }: Props = $props();

  let mal: HTMLDivElement;
  let ram: HTMLDivElement;
  let kartan = $state<Kartan | null>(null);
  let laddar = $state(true);
  let fel = $state(false);
  let visad = '';

  onMount(() => {
    kartan = skapaKarta(mal, { bakgrund, cartoNyckel, dataUrl, tangentbord: ram, bakgrundskalla });
    onklar?.(kartan);
    kartan.karta.on('moveend', () => {
      if (kartan) onflytt?.(kartlage(kartan.karta));
    });
    kartan.karta.on('rendercomplete', () => {
      if (kartan?.lager()?.getSource()?.getState() === 'ready') laddar = false;
    });
  });
  // Släpp kartans WebGL-yta, annars tar webbläsaren slut på dem efter ett tjugotal kartbyten.
  onDestroy(() => {
    kartan?.lager()?.dispose();
    kartan?.karta.setTarget(undefined);
    kartan?.karta.dispose();
  });

  $effect(() => {
    if (!kartan) return;
    const nyckel = `${kf.fil}|${roll}|${JSON.stringify(klasser)}|${JSON.stringify(utseende)}`;
    if (nyckel === visad) return;
    const forsta = visad === '';
    visad = nyckel;
    fel = false;
    laddar = true;
    const lager = kartan.visa(kf, roll, klasser, utseende);
    lager.getSource()?.on('change', () => {
      if (lager.getSource()?.getState() === 'error') fel = true;
    });
    if (forsta && !start) {
      kartan.passa().catch(() => (fel = true));
      return;
    }
    if (forsta && start) {
      kartan.karta.getView().setCenter([start.x, start.y]);
      kartan.karta.getView().setResolution(start.upp);
    }
    // Vyn ligger kvar när en annan karta eller ett annat lager visas, och kan komma från en länk. Visar
    // den inget av det som visas nu (till exempel en karta över ett annat område) anpassas vyn efter det.
    kartan.passaOmUtanfor().catch(() => (fel = true));
  });
  // OpenLayers zoomknappar heter "+" och "–", och Full vy är en ikon. De får namn och verktygstips på valt språk.
  $effect(() => {
    if (!kartan) return;
    for (const [klass, nyckel] of [['.ol-zoom-in', 'zooma_in'], ['.ol-zoom-out', 'zooma_ut'], ['.ol-full-vy button', 'full_vy']] as const) {
      const knapp = mal.querySelector(klass);
      knapp?.setAttribute('aria-label', t(nyckel, lang));
      knapp?.setAttribute('title', t(nyckel, lang));
    }
  });
  $effect(() => kartan?.setOpacitet(opacitet));
  $effect(() => kartan?.setBakgrund(bakgrund));
</script>

<!-- Ramen tar emot tangentbordet: OpenLayers lyssnar på piltangenter (flytta) och plus och minus
     (zooma) när den har fokus. role="application" låter skärmläsare skicka tangenterna vidare.
     Svelte räknar application som icke-interaktiv; här hanterar OpenLayers tangenterna.
     tabindex ligger på ramen och inte på kartans eget element: med tabindex där slutar OpenLayers
     att panorera med musen. -->
<!-- svelte-ignore a11y_no_noninteractive_tabindex -->
<div class="ram" bind:this={ram} tabindex="0" role="application" aria-label={t('kartbild', lang)}>
<div class="karta" bind:this={mal}>
  {#if fel}
    <p class="status" role="alert">{t('kartfil_fel', lang)}</p>
  {:else if laddar}
    <p class="status" aria-live="polite">{t('laddar_karta', lang)}</p>
  {/if}
  {#if kartan}
    <Pekarvarde {kartan} {kf} {roll} {klasser} {upplosning} {dataUrl} {lang} skala={utseende.skala} />
  {/if}
</div>
</div>

<style>
  .ram {
    width: 100%;
    height: 100%;
  }
  .karta {
    position: relative;
    width: 100%;
    height: 100%;
    background: #eef2f3;
  }
  .status {
    position: absolute;
    z-index: 2;
    top: 0.75rem;
    left: 50%;
    transform: translateX(-50%);
    margin: 0;
    padding: 0.35rem 0.8rem;
    background: var(--yta);
    border: 1px solid var(--linje);
    border-radius: 4px;
  }
  .status[role='alert'] {
    background: var(--notis);
    border-color: var(--notis-kant);
  }
</style>
