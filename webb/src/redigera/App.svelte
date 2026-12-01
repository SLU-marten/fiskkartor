<script lang="ts">
  // Skalet: sidhuvudet, meddelandena från verktyget och den vy som hashen väljer. Kartlistan, ny karta, en
  // karta, ny omgång, ändra flera och arter finns. Före första inställningen visas inställningarna oavsett hash.
  // Kartvyn skapas på nytt för varje ny hash ({#key rutt}); när en ny karta sparas byter vyn adressen
  // med history.replaceState, utan hashchange, så att den inte läses om. Lämnar man kartvyn eller
  // Skicka-dialogen (eller en omgång) medan ett jobb pågår tar sidans jobbrad över det (folj), och när ett jobb som sidan
  // följer är slut räknas lagestate.klara upp, så att kartlistan läses om.
  import { onDestroy, onMount, tick, untrack } from 'svelte';
  import { ApiFel, andra, type BorjaOmResultat, type JobbSvar, type Lage, type PubliceraResultat } from './api';
  import { Jobbkorning } from './jobb.svelte';
  import AnnanWebblasare from './komponenter/AnnanWebblasare.svelte';
  import Jobbrad from './komponenter/Jobbrad.svelte';
  import Huvud from './komponenter/Huvud.svelte';
  import Skicka from './komponenter/Skicka.svelte';
  import SparadeAndringar from './komponenter/SparadeAndringar.svelte';
  import { laddaLage, lagestate, sattLage } from './lage.svelte';
  import { lank, tolkaRutt, type Vy } from './rutt';
  import { PUBLICERINGSTEXT } from './text';
  import Installningar from './vyer/Installningar.svelte';
  import Arter from './vyer/Arter.svelte';
  import Flera from './vyer/Flera.svelte';
  import KartaVy from './vyer/Karta.svelte';
  import Kartor from './vyer/Kartor.svelte';
  import Omgang from './vyer/Omgang.svelte';
  import './redigera.css';

  let rutt = $state(tolkaRutt(location.hash));
  let skickaOppen = $state(false);

  onMount(() => void laddaLage());

  // Sidans jobbrad: jobbet som pågår när sidan öppnas eller sparas (Lage.jobb, till exempel hamta_data efter
  // de första inställningarna), och jobbet som Skicka-dialogen lämnar över när den stängs under ett jobb.
  const skal = new Jobbkorning();
  let skalResultat = $state<BorjaOmResultat | null>(null);
  let skalPublicering = $state<PubliceraResultat | null>(null);
  let skalDold = $state(false);
  onDestroy(() => skal.avsluta());

  async function folj(id: string) {
    lagestate.foljd = id;
    skalDold = false;
    skalResultat = null;
    skalPublicering = null;
    const slut = await skal.starta(id);
    if (!slut) return;
    if (slut.tillstand === 'klar' && slut.typ === 'borja_om') skalResultat = (slut.resultat as BorjaOmResultat | null) ?? { fil: null, mapp: null, kopior: [] };
    if (slut.tillstand === 'klar' && slut.typ === 'publicera') skalPublicering = (slut.resultat as PubliceraResultat | null) ?? [];
    if (slut.tillstand !== 'pagar') lagestate.klara++;
    if (slut.typ === 'logga_in') {
      // Servern läser inloggningens resultat (eller frågar GitHub på nytt) och svarar med det nya läget.
      try {
        sattLage(await andra<Lage>('POST', '/api/kontrollera-github'));
        skalDold = slut.tillstand === 'klar';
        return;
      } catch {
        // Läget läses som vanligt nedan.
      }
    }
    await laddaLage();
  }

  // Knappen vid meddelandet om inloggningen: öppnar GitHubs inloggningsfönster (jobbet logga_in).
  let loggarIn = $state(false);
  let inloggningsfel = $state<string | null>(null);
  async function loggaIn() {
    loggarIn = true;
    inloggningsfel = null;
    try {
      const { jobb } = await andra<JobbSvar>('POST', '/api/logga-in');
      await folj(jobb);
    } catch (e) {
      inloggningsfel = e instanceof ApiFel ? e.message : 'Inloggningen gick inte att starta.';
    } finally {
      loggarIn = false;
    }
  }

  // Knappen i Skicka-dialogen när GitHub säger nej till inloggningen: dialogen stängs och inloggningen
  // följs här, som från knappen vid meddelandet.
  async function loggaInFranSkicka() {
    await stangSkicka();
    await loggaIn();
  }

  $effect(() => {
    const id = lagestate.lage?.jobb;
    if (id && id !== lagestate.foljd) untrack(() => void folj(id));
  });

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
    {#if skal.jobb && !skalDold}
      <section class="jobbskal" aria-label="Pågående arbete">
        <Jobbrad jobb={skal.jobb} onavbryt={() => skal.avbryt()} />
        {#if skalResultat}
          <SparadeAndringar resultat={skalResultat} />
        {/if}
        {#if skalPublicering}
          <ul class="utfall">
            {#each skalPublicering as p (p.id)}
              <li>{p.id}: {PUBLICERINGSTEXT[p.status] ?? p.status}{#if p.status === 'fel' && p.meddelande}. {p.meddelande}{/if}</li>
            {/each}
          </ul>
        {/if}
        {#if !skal.pagar}
          <div><button type="button" class="knapp" onclick={() => (skalDold = true)}>Dölj meddelandet</button></div>
        {/if}
      </section>
    {/if}
    {#if skal.fel}
      <p class="felruta" role="alert">{skal.fel}</p>
    {/if}
    {#if lage.meddelanden.length > 0}
      <div class="meddelanden" role="status">
        {#each lage.meddelanden as m (m)}
          <p class="notis">{m}</p>
        {/each}
        {#if lage.inloggning}
          <div>
            <button type="button" class="knapp primar" disabled={loggarIn || skal.pagar} onclick={() => void loggaIn()}>
              {lage.inloggning === 'nekad' ? 'Logga in med ett annat konto' : 'Logga in på GitHub'}
            </button>
          </div>
        {/if}
      </div>
    {/if}
    {#if inloggningsfel}
      <p class="felruta" role="alert">{inloggningsfel}</p>
    {/if}
    {#if visaInstallningar}
      <Installningar {lage} />
    {:else if rutt.vy === 'kartor'}
      <Kartor />
    {:else if rutt.vy === 'ny' || rutt.vy === 'karta'}
      {#key rutt}
        <KartaVy id={rutt.vy === 'karta' ? (rutt.id ?? null) : null} overlamna={folj} />
      {/key}
    {:else if rutt.vy === 'omgang'}
      <Omgang overlamna={folj} />
    {:else if rutt.vy === 'flera'}
      {#key rutt}
        <Flera ids={[...new Set((rutt.q.get('ids') ?? '').split(',').filter(Boolean))]} />
      {/key}
    {:else if rutt.vy === 'arter'}
      <Arter />
    {:else}
      <h1>{RUBRIKER[rutt.vy]}</h1>
    {/if}
  {/if}
</main>

<footer>
  {#if lage?.installningar}
    <a href={lank('installningar')}>Inställningar</a>
  {/if}
  {#if lage}
    <AnnanWebblasare />
  {/if}
</footer>

{#if skickaOppen}
  <Skicka onstang={stangSkicka} overlamna={folj} onloggain={() => void loggaInFranSkicka()} />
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
  .jobbskal {
    display: flex;
    flex-direction: column;
    gap: 0.75rem;
    margin-bottom: 1rem;
    padding: 0.75rem 1rem;
    border: 1px solid var(--kortkant);
    border-radius: 4px;
    background: var(--yta);
  }
  .utfall {
    margin: 0;
    padding-left: 1.25rem;
    white-space: pre-line;
    overflow-wrap: anywhere;
  }
  .meddelanden {
    display: flex;
    flex-direction: column;
    gap: 0.5rem;
    margin-bottom: 1rem;
  }
  footer {
    display: flex;
    flex-direction: column;
    align-items: flex-start;
    gap: 1rem;
    max-width: 1360px;
    margin: 0 auto;
    padding: 0 40px 24px;
    box-sizing: border-box;
  }
</style>
