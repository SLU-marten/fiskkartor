<script lang="ts">
  import { fargskala, kontinuerligaSteg, legendfarger } from '../karta/stil';
  import { skalgranser, type Lager } from '../lib/katalog';
  import type { Sprak } from '../lib/rutt';
  import { lagerEnhet, skaltal, t } from '../lib/text';

  let { lager, lang }: { lager: Lager; lang: Sprak } = $props();
  const enhet = $derived(lagerEnhet(lager, lang));
  const granser = $derived(skalgranser(lager));
  const p = $derived(fargskala(lager.palett));
</script>

<!-- Teckenförklaringen ligger i kartan, före panelens h1 i dokumentordningen. Därför ingen rubrik,
     utan en etikett som namnger regionen. -->
<section class="legend" data-testid="legend" aria-labelledby="legend-rubrik">
  <p class="rubrik" id="legend-rubrik">{t('legend', lang)}</p>
  {#if lager.typ === 'klassad'}
    <ul>
      {#each legendfarger(lager.klasser, p) as { klass, rgb } (klass.varde)}
        <li><span class="ruta" style:background={rgb}></span>{klass.namn}</li>
      {/each}
    </ul>
  {:else}
    <p class="enhet">{enhet}</p>
    <div class="skala" style:background={`linear-gradient(to right, ${kontinuerligaSteg(p).join(', ')})`}></div>
    <div class="steg">
      <span>{skaltal(granser.min, lang)}</span><span>{skaltal((granser.min + granser.max) / 2, lang)}</span><span>{skaltal(granser.max, lang)}</span>
    </div>
  {/if}
</section>

<style>
  .legend {
    position: absolute;
    right: 0.75rem;
    bottom: 2.25rem;
    z-index: 3;
    min-width: 9rem;
    padding: 0.55rem 0.8rem 0.4rem;
    background: var(--yta);
    border: 1px solid var(--linje);
    border-radius: 6px;
    font-size: 0.95rem;
  }
  .rubrik {
    margin: 0 0 0.3rem;
    font-size: 0.9rem;
    color: var(--dampad);
  }
  /* En smal karta (smal dator, mobil på höjden): teckenförklaringen flyttas upp under Lagerval, så
     att den inte täcker värdet under pekaren nere till vänster. */
  @container kartyta (max-width: 30rem) {
    .legend {
      top: calc(0.75rem + 50px);
      bottom: auto;
    }
  }
  /* En låg karta (mobil i liggande läge): teckenförklaringen blir en rad överst, mellan
     zoomknapparna och Full vy till vänster och Lagerval till höger, och etiketten finns bara för
     skärmläsare. */
  @container kartyta (max-height: 16rem) {
    .legend {
      top: 0.75rem;
      left: calc(4.5rem + 48px);
      right: auto;
      bottom: auto;
      padding: 0.25rem 0.6rem;
    }
    .rubrik {
      position: absolute;
      width: 1px;
      height: 1px;
      overflow: hidden;
      clip-path: inset(50%);
      white-space: nowrap;
    }
    ul {
      display: flex;
      gap: 0.75rem;
    }
    li {
      margin: 0;
    }
  }
  ul {
    list-style: none;
    margin: 0;
    padding: 0;
  }
  li {
    display: flex;
    align-items: center;
    gap: 0.5rem;
    margin-bottom: 0.25rem;
  }
  .ruta {
    width: 1.1rem;
    height: 1.1rem;
    border-radius: 2px;
    border: 1px solid rgb(0 0 0 / 15%);
  }
  .enhet {
    margin: 0 0 0.3rem;
  }
  .skala {
    height: 0.8rem;
    border-radius: 2px;
  }
  .steg {
    display: flex;
    justify-content: space-between;
    font-size: 0.9rem;
    font-variant-numeric: tabular-nums;
  }
</style>
