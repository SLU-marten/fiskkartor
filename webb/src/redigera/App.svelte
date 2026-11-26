<script lang="ts">
  // Skalet: sidhuvudet, meddelandena från verktyget och den vy som hashen väljer. Vyerna för kartlistan,
  // ny karta, ny omgång, ändra flera och arter läggs till i vyer/ av de senare stegen; tills dess visar
  // skalet bara rubriken. Före första inställningen visas inställningarna oavsett hash.
  import { onMount, tick } from 'svelte';
  import Huvud from './komponenter/Huvud.svelte';
  import Skicka from './komponenter/Skicka.svelte';
  import { laddaLage, lagestate } from './lage.svelte';
  import { lank, tolkaRutt, type Vy } from './rutt';
  import Installningar from './vyer/Installningar.svelte';
  import './redigera.css';

  let rutt = $state(tolkaRutt(location.hash));
  let skickaOppen = $state(false);

  onMount(() => void laddaLage());

  const lage = $derived(lagestate.lage);
  const visaInstallningar = $derived(!!lage && (!lage.installningar || rutt.vy === 'installningar'));

  const RUBRIKER: Record<Vy, string> = {
    kartor: 'Kartor',
    ny: 'Ny karta',
    karta: 'Karta',
    omgang: 'Ny omgång',
    flera: 'Ändra flera',
    arter: 'Arter',
    installningar: 'Inställningar',
  };

  async function stangSkicka() {
    skickaOppen = false;
    await tick();
    document.getElementById('skicka-knapp')?.focus();
  }
</script>

<svelte:window onhashchange={() => (rutt = tolkaRutt(location.hash))} />

<Huvud {lage} vy={visaInstallningar ? 'installningar' : rutt.vy} onskicka={() => (skickaOppen = true)} />

<main id="innehall" tabindex="-1">
  {#if lagestate.fel && !lage}
    <p class="felruta" role="alert">{lagestate.fel}</p>
  {:else if !lage}
    <p role="status">Hämtar verktygets läge …</p>
  {:else}
    {#if lage.meddelanden.length > 0}
      <div class="meddelanden" role="status">
        {#each lage.meddelanden as m (m)}
          <p class="notis">{m}</p>
        {/each}
      </div>
    {/if}
    {#if visaInstallningar}
      <Installningar {lage} />
    {:else}
      <h1>{RUBRIKER[rutt.vy]}</h1>
    {/if}
  {/if}
</main>

<footer>
  {#if lage?.installningar}
    <a href={lank('installningar')}>Inställningar</a>
  {/if}
</footer>

{#if skickaOppen}
  <Skicka onstang={stangSkicka} />
{/if}

<style>
  main {
    max-width: 1360px;
    margin: 0 auto;
    padding: 24px 40px 40px;
    box-sizing: border-box;
  }
  main:focus {
    outline: none;
  }
  main > :global(h1) {
    margin: 0;
    font-size: 2rem;
    font-weight: 400;
  }
  .meddelanden {
    display: flex;
    flex-direction: column;
    gap: 0.5rem;
    margin-bottom: 1rem;
  }
  footer {
    max-width: 1360px;
    margin: 0 auto;
    padding: 0 40px 24px;
    box-sizing: border-box;
  }
</style>
