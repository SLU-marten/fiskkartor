<script lang="ts">
  // "Öppna i en annan webbläsare" längst ner på sidan: kopierar verktygets adress med nyckeln
  // (GET /api/adress). Adressfältet räcker inte, eftersom nyckeln inte står kvar där efter starten, och
  // en webbläsare utan nyckeln får bara en sida som förklarar det. Går det inte att kopiera står adressen
  // markerad i ett fält, så att man kan kopiera den själv.
  import { tick } from 'svelte';
  import { ApiFel, hamta } from '../api';

  let adress = $state<string | null>(null);
  let kopierad = $state(false);
  let fel = $state<string | null>(null);
  let falt = $state<HTMLInputElement>();

  async function kopiera() {
    fel = null;
    kopierad = false;
    try {
      adress = (await hamta<{ adress: string }>('/api/adress')).adress;
    } catch (e) {
      adress = null;
      fel = e instanceof ApiFel ? e.message : 'Adressen gick inte att hämta.';
      return;
    }
    try {
      await navigator.clipboard.writeText(adress);
      kopierad = true;
    } catch {
      kopierad = false;
    }
    await tick();
    falt?.focus();
    falt?.select();
  }
</script>

<div class="annan">
  <button type="button" class="knapp" id="annan-webblasare" onclick={() => void kopiera()}>Öppna i en annan webbläsare</button>
  {#if adress}
    <div class="notis ruta" role="status">
      <p>
        {kopierad ? 'Adressen är kopierad.' : 'Kopiera adressen i fältet (Ctrl+C).'} Klistra in den i adressfältet i den andra
        webbläsaren och tryck på Enter.
      </p>
      <div class="rad">
        <input bind:this={falt} type="text" readonly value={adress} aria-label="Verktygets adress" onfocus={(e) => e.currentTarget.select()} />
        <button type="button" class="knapp" onclick={() => (adress = null)}>Stäng</button>
      </div>
    </div>
  {/if}
  {#if fel}
    <p class="felruta" role="alert">{fel}</p>
  {/if}
</div>

<style>
  .annan {
    display: flex;
    flex-direction: column;
    align-items: flex-start;
    gap: 0.5rem;
  }
  .ruta {
    display: flex;
    flex-direction: column;
    gap: 0.5rem;
    max-width: 40rem;
    box-sizing: border-box;
    width: 100%;
  }
  .ruta p {
    margin: 0;
  }
  .rad {
    display: flex;
    gap: 0.5rem;
  }
  .rad input {
    flex: 1;
    min-width: 0;
    min-height: 38px;
    box-sizing: border-box;
    padding: 6px 10px;
    border: 1px solid var(--kant);
    border-radius: 4px;
    background: var(--yta);
    color: var(--text);
    font: inherit;
    font-size: 0.9rem;
  }
</style>
