<script lang="ts">
  // "Skicka till webbplatsen": en modal <dialog> som visar vad som skickas (GET /api/skicka), hindren
  // och förloppet. Fokus går till rubriken när dialogen öppnas, och Escape eller "Stäng" lämnar den.
  // Har någon annan skickat först erbjuds "Börja om från deras version" (POST /api/borja-om), som
  // sparar kopior av de egna ändringarna (SparadeAndringar visar var) och hämtar deras version.
  import { onDestroy, onMount } from 'svelte';
  import { ApiFel, andra, hamta, type BorjaOmResultat, type JobbSvar, type Skickas } from '../api';
  import { Jobbkorning } from '../jobb.svelte';
  import { laddaLage, lagestate } from '../lage.svelte';
  import { arAndrasSkick } from '../text';
  import Jobbrad from './Jobbrad.svelte';
  import SparadeAndringar from './SparadeAndringar.svelte';

  // overlamna: jobbet som fortfarande pågår när dialogen stängs. Sidans jobbrad tar över det.
  // onloggain: knappen vid hindren när GitHub säger nej till inloggningen (sidan stänger dialogen och loggar in).
  type Props = { onstang: () => void; overlamna: (jobb: string) => void; onloggain?: () => void };
  let { onstang, overlamna, onloggain }: Props = $props();

  let dialog: HTMLDialogElement;
  let rubrik: HTMLHeadingElement;
  const id = $props.id();

  let skickas = $state<Skickas | null>(null);
  let fel = $state<string | null>(null);
  let aktion = $state<'skicka' | 'borja_om' | null>(null);
  let sparat = $state<BorjaOmResultat | null>(null);
  let upptagen = $state(false);
  const korning = new Jobbkorning();

  const borttagna = $derived(skickas?.borttagna ?? []);
  const finnsAtSkicka = $derived(
    !!skickas && (skickas.kartor.length > 0 || borttagna.length > 0 || skickas.katalog || skickas.silhuetter.length > 0),
  );
  const hinder = $derived(skickas?.hinder ?? []);
  const andrasSkick = $derived(hinder.some(arAndrasSkick));

  async function laddaSkickas() {
    try {
      skickas = await hamta<Skickas>('/api/skicka');
    } catch (e) {
      fel = e instanceof ApiFel ? e.message : 'Det gick inte att ta reda på vad som skickas.';
    }
  }

  onMount(() => {
    dialog.showModal();
    rubrik.focus();
    void laddaSkickas();
  });
  onDestroy(() => {
    const pagaende = korning.pagar ? korning.jobb?.id : null;
    korning.avsluta();
    if (pagaende) overlamna(pagaende);
  });

  async function kor(typ: 'skicka' | 'borja_om', sokvag: string) {
    fel = null;
    upptagen = true;
    try {
      const { jobb } = await andra<JobbSvar>('POST', sokvag);
      // Stängdes dialogen medan anropet väntade tar sidan över jobbet; här väntar vi inte på det.
      if (korning.avslutad) return overlamna(jobb);
      aktion = typ;
      lagestate.foljd = jobb;
      const slut = await korning.starta(jobb);
      // Ett slut på jobbet (också fel eller avbrutet, då en del kan ha skickats) ändrar kartornas status:
      // kartlistan bakom dialogen läses om. Stängdes dialogen under jobbet gör sidans jobbrad det i stället.
      if (slut && slut.tillstand !== 'pagar') lagestate.klara++;
      if (slut?.tillstand === 'klar') {
        if (typ === 'borja_om') sparat = (slut.resultat as BorjaOmResultat | null) ?? { fil: null, mapp: null, kopior: [] };
        await laddaLage();
      }
    } catch (e) {
      fel = e instanceof ApiFel ? e.message : 'Något gick fel.';
    } finally {
      upptagen = false;
    }
  }

  // Efter ett misslyckat jobb: tillbaka till vad som skickas, med nytt läge.
  async function forsokIgen() {
    aktion = null;
    korning.jobb = null;
    korning.fel = null;
    fel = null;
    await Promise.all([laddaSkickas(), laddaLage()]);
  }

  function stang() {
    dialog.close();
  }
</script>

<!-- Escape och dialog.close() ger händelsen close; onstang tar bort dialogen ur sidan. -->
<dialog bind:this={dialog} aria-labelledby="{id}-rubrik" onclose={onstang}>
  <h2 id="{id}-rubrik" tabindex="-1" bind:this={rubrik}>Skicka till webbplatsen</h2>

  {#if fel}
    <p class="felruta" role="alert">{fel}</p>
  {/if}

  {#if !skickas && !fel}
    <p>Tar reda på vad som skickas …</p>
  {:else if skickas && !aktion}
    {#if finnsAtSkicka}
      <p>Det här skickas till webbplatsen:</p>
      <ul class="skickas">
        {#if skickas.kartor.length > 0}
          <li>
            Kartor ({skickas.kartor.length})
            <ul>
              {#each skickas.kartor as k (k.id)}
                <li>{k.titel}</li>
              {/each}
            </ul>
          </li>
        {/if}
        {#if borttagna.length > 0}
          <li>
            Tas bort från webbplatsen ({borttagna.length})
            <ul>
              {#each borttagna as k (k.id)}
                <li>{k.titel || k.id}</li>
              {/each}
            </ul>
          </li>
        {/if}
        {#if skickas.katalog}
          <li>Katalogen</li>
        {/if}
        {#if skickas.silhuetter.length > 0}
          <li>
            Silhuetter
            <ul>
              {#each skickas.silhuetter as s (s)}
                <li>{s}</li>
              {/each}
            </ul>
          </li>
        {/if}
      </ul>
    {:else}
      <p>Det finns inget att skicka.</p>
    {/if}

    {#if hinder.length > 0}
      <div class="felruta hinder">
        <p>Det går inte att skicka just nu:</p>
        <ul>
          {#each hinder as h (h)}
            <li>{h}</li>
          {/each}
        </ul>
        {#if skickas.inloggning && onloggain}
          <div>
            <button type="button" class="knapp primar" id="skicka-logga-in" disabled={upptagen} onclick={onloggain}>
              {skickas.inloggning === 'nekad' ? 'Logga in med ett annat konto' : 'Logga in på GitHub'}
            </button>
          </div>
        {/if}
      </div>
    {/if}
  {/if}

  {#if korning.jobb}
    <Jobbrad jobb={korning.jobb} onavbryt={() => korning.avbryt()} />
  {/if}
  {#if korning.fel}
    <p class="felruta" role="alert">{korning.fel}</p>
  {/if}
  {#if sparat}
    <SparadeAndringar resultat={sparat} />
  {/if}

  <div class="knappar">
    {#if aktion && (korning.jobb?.tillstand === 'fel' || korning.jobb?.tillstand === 'avbrutet' || korning.fel)}
      <button type="button" class="knapp primar" onclick={forsokIgen}>Försök igen</button>
    {/if}
    {#if skickas && !aktion}
      {#if andrasSkick}
        <button type="button" class="knapp" disabled={upptagen} onclick={() => kor('borja_om', '/api/borja-om')}
          >Börja om från deras version</button
        >
      {/if}
      <button
        type="button"
        class="knapp primar"
        disabled={upptagen || hinder.length > 0 || !finnsAtSkicka}
        onclick={() => kor('skicka', '/api/skicka')}>Skicka</button
      >
    {/if}
    <button type="button" class="knapp" onclick={stang}>Stäng</button>
  </div>
</dialog>

<style>
  dialog {
    width: min(36rem, calc(100vw - 2rem));
    max-height: calc(100vh - 4rem);
    box-sizing: border-box;
    padding: 1.5rem;
    border: 1px solid var(--kortkant);
    border-radius: 4px;
    background: var(--yta);
    color: var(--text);
    overflow: auto;
  }
  dialog::backdrop {
    background: rgb(34 34 34 / 55%);
  }
  dialog[open] {
    display: flex;
    flex-direction: column;
    gap: 1rem;
  }
  h2 {
    margin: 0;
    font-size: 1.5rem;
  }
  h2:focus {
    outline: none;
  }
  p {
    margin: 0;
  }
  ul {
    margin: 0.25rem 0 0;
    padding-left: 1.25rem;
  }
  .hinder p {
    margin-bottom: 0.25rem;
  }
  .hinder ul {
    margin: 0;
  }
  .hinder > div {
    margin-top: 0.5rem;
  }
  .knappar {
    display: flex;
    flex-wrap: wrap;
    justify-content: flex-end;
    gap: 0.75rem;
  }
</style>
