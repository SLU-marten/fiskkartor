<script lang="ts">
  // Kontrollera och publicera (Red-Omgang): hur många kartor som är klara, har en varning eller något
  // att rätta (text med ikon, inte bara färg), "Spara utkast" och "Publicera N kartor", förloppet och
  // utfallet per karta. Utfallet är en liveregion som får fokus när allt är klart (fokusera()).
  import { tick } from 'svelte';
  import type { Jobb } from '../api';
  import { kartor, sammanfatta, type Utfall } from '../omgang';
  import Jobbrad from './Jobbrad.svelte';

  type Props = {
    antal: { klar: number; varning: number; fel: number; vantar: number };
    /** Rader vars kontroll inte är klar för de senaste ändringarna. */
    vantande: number;
    upptagen: boolean;
    /** Förloppet medan kartorna sparas, och publiceringsjobbet medan det pågår. */
    sparjobb: Jobb | null;
    publjobb: Jobb | null;
    /** Varför Publicera väntar på de gemensamma klasserna, eller null. */
    klassfel?: string | null;
    utfall: Utfall[] | null;
    varningar: string[];
    onspara: () => void;
    onpublicera: () => void;
    onavbryt: () => void;
    onny: () => void;
  };
  let { antal, vantande, upptagen, sparjobb, publjobb, klassfel = null, utfall, varningar, onspara, onpublicera, onavbryt, onny }: Props = $props();

  const id = $props.id();
  const redo = $derived(antal.klar + antal.varning);
  let utfallEl = $state<HTMLDivElement | null>(null);

  export async function fokusera() {
    await tick();
    utfallEl?.focus();
  }
</script>

<section class="fot" aria-labelledby="{id}-rubrik">
  <h2 id="{id}-rubrik" class="sr">Kontrollera och publicera</h2>
  <div class="rad">
    <ul class="antal">
      <li>
        <svg aria-hidden="true" viewBox="0 0 24 24" class="ok"><path d="m5 12 5 5 9-10" stroke="currentColor" stroke-width="2.2" fill="none" stroke-linecap="round" stroke-linejoin="round" /></svg>
        {antal.klar}
        {antal.klar === 1 ? 'klar' : 'klara'}
      </li>
      {#if antal.varning}
        <li>
          <svg aria-hidden="true" viewBox="0 0 24 24"><path d="M12 4 2 20h20L12 4Z M12 10v4 M12 17v.5" stroke="currentColor" stroke-width="2" fill="none" stroke-linecap="round" stroke-linejoin="round" /></svg>
          {antal.varning} med varning
        </li>
      {/if}
      {#if antal.fel}
        <li class="fel">
          <svg aria-hidden="true" viewBox="0 0 24 24"
            ><circle cx="12" cy="12" r="9" stroke="currentColor" stroke-width="2" fill="none" /><path d="M12 7v6 M12 16.5v.5" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" /></svg
          >
          {antal.fel} att rätta
        </li>
      {/if}
      {#if antal.vantar}
        <li class="vantar">{antal.vantar} kontrolleras</li>
      {/if}
    </ul>
    <div class="knappar">
      <button type="button" class="knapp" disabled={upptagen} onclick={onspara}>Spara utkast</button>
      <button type="button" class="knapp primar" disabled={upptagen || vantande > 0 || redo === 0 || !!klassfel} aria-describedby="{id}-hjalp" onclick={onpublicera}
        >Publicera {kartor(redo)}</button
      >
    </div>
  </div>
  <p class="under" id="{id}-hjalp" role="status">
    {#if klassfel && !upptagen}
      {klassfel}
    {:else if vantande > 0 && !upptagen}
      Väntar på kontrollen av {kartor(vantande)} …
    {:else if antal.fel === 1}
      Kartan med fel väntar som utkast tills den är rättad.
    {:else if antal.fel > 1}
      Kartorna med fel väntar som utkast tills de är rättade.
    {/if}
  </p>
  {#if sparjobb}
    <Jobbrad jobb={sparjobb} etikett="Sparar kartorna" />
  {/if}
  {#if publjobb}
    <Jobbrad jobb={publjobb} {onavbryt} />
  {/if}
  {#if utfall}
    <div class="utfall" role="status" tabindex="-1" bind:this={utfallEl}>
      <p>{sammanfatta(utfall)}</p>
      <ul>
        {#each utfall as u (u.fil)}
          <li class={u.typ}>{u.namn}: {u.text}</li>
        {/each}
      </ul>
      {#each varningar as v, i (i)}
        <p class="notis">{v}</p>
      {/each}
    </div>
    {#if !upptagen}
      <div><button type="button" class="knapp" onclick={onny}>Börja en ny omgång</button></div>
    {/if}
  {/if}
</section>

<style>
  .fot {
    display: flex;
    flex-direction: column;
    gap: 10px;
    margin-top: 16px;
    padding: 14px 16px;
    border: 1px solid var(--kortkant);
    border-radius: 4px;
    background: var(--yta);
  }
  .rad {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 16px;
  }
  .antal {
    display: flex;
    flex-wrap: wrap;
    gap: 6px 18px;
    margin: 0;
    padding: 0;
    list-style: none;
    font-size: 0.95rem;
  }
  .antal li {
    display: flex;
    align-items: center;
    gap: 6px;
  }
  .antal svg {
    flex: none;
    width: 18px;
    height: 18px;
  }
  .ok {
    color: var(--tema);
  }
  .fel {
    color: var(--fel);
  }
  .vantar {
    color: var(--dampad);
    font-style: italic;
  }
  .knappar {
    display: flex;
    flex-wrap: wrap;
    gap: 10px;
    margin-left: auto;
  }
  .under {
    margin: 0;
    min-height: 1.2em;
    font-size: 0.875rem;
    color: var(--dampad);
    text-align: right;
  }
  .utfall {
    display: flex;
    flex-direction: column;
    gap: 8px;
    padding: 0.6rem 0.8rem;
    border: 1px solid var(--tema);
    border-radius: 4px;
    background: var(--sida);
  }
  .utfall:focus {
    outline: 2px solid var(--tema);
    outline-offset: 2px;
  }
  .utfall p,
  .utfall ul {
    margin: 0;
  }
  .utfall ul {
    padding-left: 1.2rem;
    overflow-wrap: anywhere;
  }
  .utfall li.publiceras {
    color: var(--dampad);
  }
  .utfall li.inte_sparad,
  .utfall li.inte_publicerad {
    color: var(--fel);
  }
  .sr {
    position: absolute;
    width: 1px;
    height: 1px;
    overflow: hidden;
    clip-path: inset(50%);
    white-space: nowrap;
  }
</style>
