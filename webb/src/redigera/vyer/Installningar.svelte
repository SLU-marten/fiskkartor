<script lang="ts">
  // Första gången (och via #/installningar): var klonen och dataträdet ligger, och mappen för källfiler.
  // Sparas med PUT /api/installningar, som kontrollerar mapparna och svarar med det nya läget. Med
  // datorns filfönster (Windows, macOS) väljs rasterfiler var som helst, och mappen för källfiler behövs
  // bara för äldre kartor vars filer katalogen anger relativt till den: rutan visas då när katalogen har
  // sådana filer (GET /api/kallfiler) eller när den redan har ett värde, så att den går att tömma. Utan
  // filfönster väljs filerna i den mappen.
  import { onMount } from 'svelte';
  import { ApiFel, andra, hamta, type KallfilerSvar, type Lage, type ValjMappSvar } from '../api';
  import { sattLage } from '../lage.svelte';

  type Props = { lage: Lage | null };
  let { lage }: Props = $props();

  // Fälten börjar med det som redan är sparat; formuläret läser bara det när vyn öppnas.
  // Första gången föreslås repot som startfilen ligger i.
  // svelte-ignore state_referenced_locally
  let repo = $state(lage?.installningar?.repo ?? lage?.startrepo ?? '');
  // svelte-ignore state_referenced_locally
  let filrot = $state(lage?.installningar?.filrot ?? '');
  // svelte-ignore state_referenced_locally
  let data = $state(lage?.installningar?.data ?? '');
  let kallfiler = $state<KallfilerSvar | null>(null);
  onMount(() => {
    if (!lage?.installningar) return;
    hamta<KallfilerSvar>('/api/kallfiler').then(
      (s) => (kallfiler = s),
      () => undefined,
    );
  });
  // svelte-ignore state_referenced_locally
  const harFilrot = !!lage?.installningar?.filrot;
  const visaFilrot = $derived(!lage?.mappdialog || harFilrot || (kallfiler?.antal ?? 0) > 0);
  const visaHittas = $derived(!!kallfiler && kallfiler.antal > 0 && harFilrot);
  const aldre = $derived(lage?.mappdialog && kallfiler && kallfiler.antal > 0 ? kallfiler : null);
  let fel = $state<string | null>(null);
  let sparar = $state(false);
  type Falt = 'repo' | 'filrot' | 'data';
  // Fältet vars mappdialog är öppen (servern svarar först när dialogen stängs).
  let valjer = $state<Falt | null>(null);

  // Utforskarens "Kopiera som sökväg" ger citattecken runt sökvägen; de tas bort (som i R).
  const rensa = (s: string) => s.trim().replace(/^["“”](.*)["“”]$/, '$1').trim();

  // Datorns egen mappdialog öppnas av servern, eftersom en webbsida inte får veta var en mapp ligger.
  async function bladdra(falt: Falt) {
    fel = null;
    valjer = falt;
    const start = { repo, filrot, data }[falt];
    try {
      const svar = await andra<ValjMappSvar>('POST', '/api/valj-mapp', { falt, start: rensa(start), repo: rensa(repo) });
      if (svar.sokvag) {
        if (falt === 'repo') repo = svar.sokvag;
        else if (falt === 'filrot') filrot = svar.sokvag;
        else data = svar.sokvag;
      }
    } catch (e) {
      fel = e instanceof ApiFel ? e.message : 'Mappdialogen gick inte att öppna. Skriv sökvägen i rutan.';
    } finally {
      valjer = null;
    }
  }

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
    <div class="inmatning">
      <input id="inst-repo" type="text" required autocomplete="off" spellcheck="false" bind:value={repo} aria-describedby="inst-repo-hjalp" />
      {#if lage?.mappdialog}
        <button type="button" class="knapp" aria-label="Bläddra efter repot" disabled={valjer !== null || sparar} onclick={() => void bladdra('repo')}>Bläddra …</button>
      {/if}
    </div>
    <p class="hjalp" id="inst-repo-hjalp">
      Mappen där du klonat fiskkartor från GitHub. Den ska innehålla katalog/katalog.xlsx.
    </p>
  </div>
  {#if visaFilrot}
    <div class="falt">
      <label for="inst-filrot">Källfiler{lage?.mappdialog ? (aldre ? ' för äldre kartor' : ' (behövs oftast inte)') : ''}</label>
      <div class="inmatning">
        <input id="inst-filrot" type="text" autocomplete="off" spellcheck="false" bind:value={filrot} aria-describedby={visaHittas ? 'inst-filrot-hjalp inst-filrot-hittas' : 'inst-filrot-hjalp'} />
        {#if lage?.mappdialog}
          <button type="button" class="knapp" aria-label="Bläddra efter mappen med källfiler" disabled={valjer !== null || sparar} onclick={() => void bladdra('filrot')}>Bläddra …</button>
        {/if}
      </div>
      <p class="hjalp" id="inst-filrot-hjalp">
        {#if aldre}
          {aldre.mapp
            ? `${aldre.antal} originalfiler till äldre kartor ligger i en mapp som heter ${aldre.mapp}. Välj mappen som innehåller ${aldre.mapp}, så kan verktyget visa originalen.`
            : `Katalogen anger ${aldre.antal} originalfiler till äldre kartor inuti en mapp. Välj den, så kan verktyget visa originalen.`}
          Utan den visas de publicerade kartorna, och du kan ändra och publicera som vanligt. Nya rasterfiler väljer du var som helst när du lägger till en karta.
        {:else if lage?.mappdialog}
          Nya rasterfiler väljer du var som helst när du lägger till en karta. Mappen behövs bara för äldre kartor vars filer katalogen anger inuti den. Du kan
          tömma rutan.
        {:else}
          Mappen på den gemensamma disken där kartornas rasterfiler (.tif) ligger. Du väljer filer i den mappen när du lägger till en karta.
        {/if}
      </p>
      {#if visaHittas && kallfiler}
        <p class="hjalp" id="inst-filrot-hittas">
          {kallfiler.hittas === kallfiler.antal
            ? `Alla ${kallfiler.antal} originalfiler hittas i mappen.`
            : kallfiler.hittas === 0
              ? `Ingen av de ${kallfiler.antal} originalfilerna hittas i mappen.${kallfiler.mapp ? ` Välj mappen som innehåller ${kallfiler.mapp}.` : ''}`
              : `${kallfiler.hittas} av ${kallfiler.antal} originalfiler hittas i mappen.`}
        </p>
      {/if}
    </div>
  {/if}
  <div class="falt">
    <label for="inst-data">Dataträd</label>
    <div class="inmatning">
      <input id="inst-data" type="text" required autocomplete="off" spellcheck="false" bind:value={data} aria-describedby="inst-data-hjalp" />
      {#if lage?.mappdialog}
        <button type="button" class="knapp" aria-label="Bläddra efter mappen för dataträdet" disabled={valjer !== null || sparar} onclick={() => void bladdra('data')}>Bläddra …</button>
      {/if}
    </div>
    <p class="hjalp" id="inst-data-hjalp">En mapp utanför repot. Finns den inte hämtar verktyget dataträdet dit.</p>
  </div>

  {#if valjer}
    <p class="hjalp" role="status">Välj mappen i fönstret som öppnades. Syns det inte kan det ligga bakom webbläsaren.</p>
  {/if}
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
  .inmatning {
    display: flex;
    gap: 8px;
  }
  .inmatning input {
    flex: 1;
    min-width: 0;
  }
  .inmatning .knapp {
    flex: none;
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
