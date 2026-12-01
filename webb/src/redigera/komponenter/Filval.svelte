<script lang="ts">
  // Att välja rasterfiler. På Windows och macOS (läget har mappdialog) öppnar servern datorns eget
  // filfönster (POST /api/valj-filer), där man väljer filer var som helst: på datorn eller på servern.
  // Annars visas Filbläddraren med filerna under filrot. Samma props som Filbläddraren; med `laggTill`
  // läggs filerna från filfönstret till `forval` i stället för att ersätta dem (filfönstret kan bara
  // välja filer i en mapp i taget). Medan filfönstret är öppet visas en ruta som säger var det är; servern
  // svarar först när det stängs. Ett fel, eller filer som inte är .tif, visas i rutan.
  import { onMount } from 'svelte';
  import { ApiFel, andra, type ValjFilerSvar } from '../api';
  import { lagestate } from '../lage.svelte';
  import Filbladdrare from './Filbladdrare.svelte';

  type Props = {
    rubrik: string;
    /** Mappen att börja i: relativ till filrot eller (från filfönstret) en hel sökväg. */
    start?: string;
    flera?: boolean;
    forval?: string[];
    laggTill?: boolean;
    onvalj: (filer: string[]) => void;
    onstang: () => void;
  };
  let { rubrik, start = '', flera = false, forval = [], laggTill = false, onvalj, onstang }: Props = $props();

  const fonster = !!lagestate.lage?.mappdialog;
  let dialog = $state<HTMLDialogElement | null>(null);
  let rubrikEl = $state<HTMLHeadingElement | null>(null);
  const id = $props.id();
  let oppet = $state(true);
  let text = $state<string | null>(null);
  let arFel = $state(false);

  async function oppna() {
    oppet = true;
    text = null;
    arFel = false;
    try {
      const svar = await andra<ValjFilerSvar>('POST', '/api/valj-filer', { rubrik, flera, start: start || null });
      oppet = false;
      if (svar.filer.length) onvalj(laggTill ? [...forval, ...svar.filer] : svar.filer);
      if (svar.ovriga.length) {
        const namn = svar.ovriga.join(', ');
        text = svar.filer.length
          ? `${namn} hoppades över. Bara .tif- och .tiff-filer kan väljas.`
          : `${namn} är inte en .tif- eller .tiff-fil. Välj en rasterfil.`;
        arFel = !svar.filer.length;
        rubrikEl?.focus();
        return;
      }
      dialog?.close();
    } catch (e) {
      oppet = false;
      arFel = true;
      text = e instanceof ApiFel ? e.message : 'Filfönstret gick inte att öppna.';
      rubrikEl?.focus();
    }
  }

  onMount(() => {
    if (!fonster) return;
    dialog?.showModal();
    rubrikEl?.focus();
    void oppna();
  });
</script>

{#if fonster}
  <!-- Escape stänger inte rutan medan filfönstret är öppet: servern väntar på det. -->
  <dialog
    bind:this={dialog}
    class="filval"
    aria-labelledby="{id}-rubrik"
    aria-busy={oppet}
    onclose={onstang}
    oncancel={(e) => {
      if (oppet) e.preventDefault();
    }}
  >
    <h2 id="{id}-rubrik" tabindex="-1" bind:this={rubrikEl}>{rubrik}</h2>
    {#if oppet}
      <p role="status">Välj {flera ? 'filerna' : 'filen'} i fönstret som öppnades. Syns det inte kan det ligga bakom webbläsaren.</p>
    {:else if text}
      <p class={arFel ? 'felruta' : 'notis'} role="alert">{text}</p>
      <div class="knappar">
        {#if arFel}<button type="button" class="knapp primar" onclick={() => void oppna()}>Välj igen</button>{/if}
        <button type="button" class="knapp" class:primar={!arFel} onclick={() => dialog?.close()}>{arFel ? 'Avbryt' : 'OK'}</button>
      </div>
    {/if}
  </dialog>
{:else}
  <Filbladdrare {rubrik} {start} {flera} {forval} {onvalj} {onstang} />
{/if}

<style>
  dialog {
    width: min(32rem, calc(100vw - 2rem));
    box-sizing: border-box;
    padding: 1.5rem;
    border: 1px solid var(--kortkant);
    border-radius: 4px;
    background: var(--yta);
    color: var(--text);
  }
  dialog::backdrop {
    background: rgb(34 34 34 / 55%);
  }
  dialog[open] {
    display: flex;
    flex-direction: column;
    gap: 0.75rem;
  }
  h2 {
    margin: 0;
    font-size: 1.375rem;
    font-weight: 500;
  }
  h2:focus {
    outline: none;
  }
  p {
    margin: 0;
  }
  .knappar {
    display: flex;
    flex-wrap: wrap;
    justify-content: flex-end;
    gap: 0.75rem;
  }
</style>
