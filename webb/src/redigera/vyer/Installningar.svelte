<script lang="ts">
  // Första gången (och via #/installningar): var klonen, källfilerna och dataträdet ligger. Sparas med
  // PUT /api/installningar, som kontrollerar mapparna och svarar med det nya läget.
  import { ApiFel, andra, type Lage } from '../api';
  import { sattLage } from '../lage.svelte';

  type Props = { lage: Lage | null };
  let { lage }: Props = $props();

  // Fälten börjar med det som redan är sparat; formuläret läser bara det när vyn öppnas.
  // svelte-ignore state_referenced_locally
  let repo = $state(lage?.installningar?.repo ?? '');
  // svelte-ignore state_referenced_locally
  let filrot = $state(lage?.installningar?.filrot ?? '');
  // svelte-ignore state_referenced_locally
  let data = $state(lage?.installningar?.data ?? '');
  let fel = $state<string | null>(null);
  let sparar = $state(false);

  // Utforskarens "Kopiera som sökväg" ger citattecken runt sökvägen; de tas bort (som i R).
  const rensa = (s: string) => s.trim().replace(/^["“”](.*)["“”]$/, '$1').trim();

  async function spara(e: SubmitEvent) {
    e.preventDefault();
    fel = null;
    sparar = true;
    try {
      sattLage(await andra<Lage>('PUT', '/api/installningar', { repo: rensa(repo), filrot: rensa(filrot), data: rensa(data) }));
      location.hash = '#/kartor';
    } catch (e) {
      fel = e instanceof ApiFel ? e.message : 'Inställningarna gick inte att spara.';
    } finally {
      sparar = false;
    }
  }
</script>

<h1>Inställningar</h1>
<p class="ingress">
  {lage?.installningar ? 'Här ändrar du var verktyget hittar sina mappar.' : 'Berätta var mapparna ligger. Det görs en gång på varje dator.'}
</p>

<form onsubmit={spara}>
  <div class="falt">
    <label for="inst-repo">Repo</label>
    <input id="inst-repo" type="text" required autocomplete="off" spellcheck="false" bind:value={repo} aria-describedby="inst-repo-hjalp" />
    <p class="hjalp" id="inst-repo-hjalp">
      Mappen där du klonat fiskkartor från GitHub. Den ska innehålla katalog/katalog.xlsx.
    </p>
  </div>
  <div class="falt">
    <label for="inst-filrot">Källfiler</label>
    <input id="inst-filrot" type="text" required autocomplete="off" spellcheck="false" bind:value={filrot} aria-describedby="inst-filrot-hjalp" />
    <p class="hjalp" id="inst-filrot-hjalp">
      Mappen på den gemensamma disken där kartornas rasterfiler (.tif) ligger. Du väljer filer i den mappen när du lägger till en karta.
    </p>
  </div>
  <div class="falt">
    <label for="inst-data">Dataträd</label>
    <input id="inst-data" type="text" required autocomplete="off" spellcheck="false" bind:value={data} aria-describedby="inst-data-hjalp" />
    <p class="hjalp" id="inst-data-hjalp">En mapp utanför repot. Finns den inte hämtar verktyget dataträdet dit.</p>
  </div>

  {#if fel}
    <p class="felruta" role="alert">{fel}</p>
  {/if}
  <div>
    <button type="submit" class="knapp primar" disabled={sparar}>Spara inställningarna</button>
  </div>
</form>

<style>
  h1 {
    margin: 0;
    font-size: 2rem;
    font-weight: 400;
  }
  .ingress {
    margin: 2px 0 1.25rem;
    color: var(--dampad);
  }
  form {
    display: flex;
    flex-direction: column;
    gap: 1.25rem;
    max-width: 44rem;
    padding: 1.25rem;
    border: 1px solid var(--kortkant);
    border-radius: 4px;
    background: var(--yta);
  }
</style>
