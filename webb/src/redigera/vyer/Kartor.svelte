<script module lang="ts">
  // Filter och markering överlever byte av vy (till exempel till en karta och tillbaka).
  import { SvelteSet } from 'svelte/reactivity';

  const minne = $state({ sok: '', projekt: '', status: '', dolda: false });
  const markerade = new SvelteSet<string>();
</script>

<script lang="ts">
  // Startvyn (Red-Kartor): alla kartor i katalogen med status, sökning, filter, markering och
  // massåtgärderna "Ändra fält", "Dölj markerade" och "Ta bort". Högst 50 rader åt gången ("Visa fler"). Syns
  // några av de markerade kartorna inte med filtren frågar "Dölj markerade" först. "Ta bort" frågar alltid
  // och varnar tydligt när publicerade kartor är med (de försvinner från webbplatsen när man skickar).
  // Källfiler som ännu inte är kontrollerade har status "Kontrolleras"; servern hashar dem i bakgrunden
  // (`jobb` i svaret) och listan läses på nytt när jobbet är klart.
  import { onDestroy, onMount, untrack } from 'svelte';
  import Artikon from '../../komponenter/Artikon.svelte';
  import { anvandSilhuetter, type Silhuett } from '../../lib/arter';
  import { normalisera } from '../../lib/sok';
  import { ApiFel, andra, hamta, type DoljSvar, type KartorSvar, type KartRad, type Status, type TaBortSvar } from '../api';
  import Bekrafta from '../komponenter/Bekrafta.svelte';
  import Jobbrad from '../komponenter/Jobbrad.svelte';
  import StatusPille from '../komponenter/Status.svelte';
  import { Jobbkorning } from '../jobb.svelte';
  import { laddaLage, lagestate } from '../lage.svelte';
  import { lank } from '../rutt';
  import { STATUSTEXT } from '../text';

  const SIDSTORLEK = 50;
  const STATUSVAL: Status[] = ['publicerad', 'andrad', 'inte_skickad', 'utkast', 'fel', 'kontrolleras', 'dold'];

  let kartor = $state<KartRad[] | null>(null);
  let laddFel = $state<string | null>(null);
  let upptagen = $state(false);
  let doljFel = $state<string | null>(null);
  let doljNotis = $state(false);
  let meddelanden = $state<string[]>([]);
  let fragaDolj = $state(false);
  let fragaTaBort = $state(false);
  let borttagna = $state(0);
  let borttagnaPublicerade = $state(0);
  let utokat = $state({ nyckel: '', n: SIDSTORLEK });

  const hash = new Jobbkorning();
  const vantade = new Set<string>();
  let silhuetterLasta = false;
  onDestroy(() => hash.avsluta());

  async function hamtaSilhuetter() {
    if (silhuetterLasta) return;
    silhuetterLasta = true;
    try {
      const s = await hamta<Record<string, Silhuett>>('/api/silhuetter');
      if (s && typeof s === 'object' && Object.keys(s).length > 0) anvandSilhuetter(s);
    } catch {
      // Utan datamappens silhuetter gäller de inbyggda.
    }
  }

  async function ladda() {
    laddFel = null;
    try {
      const [svar] = await Promise.all([hamta<KartorSvar>('/api/kartor'), hamtaSilhuetter()]);
      kartor = svar.kartor;
      const finns = new Set(svar.kartor.map((k) => k.rad.id));
      for (const id of [...markerade]) if (!finns.has(id)) markerade.delete(id);
      if (svar.jobb && !vantade.has(svar.jobb) && !hash.avslutad) {
        vantade.add(svar.jobb);
        if (lagestate.lage?.jobb === svar.jobb) lagestate.foljd = svar.jobb;
        const slut = await hash.starta(svar.jobb);
        if (slut && !hash.avslutad) await ladda();
      }
    } catch (e) {
      laddFel = e instanceof ApiFel ? e.message : 'Kartorna gick inte att hämta.';
    }
  }
  onMount(() => void ladda());
  // Ett jobb som sidan följde är slut (till exempel en publicering som lämnades över från kartvyn).
  let klaraSedda = untrack(() => lagestate.klara);
  $effect(() => {
    const n = lagestate.klara;
    if (n === klaraSedda) return;
    klaraSedda = n;
    untrack(() => void ladda());
  });

  const norm = (t: string | null | undefined) => normalisera(t ?? '');
  const forstaArt = (k: KartRad) => norm(k.rad.art).split('/')[0].trim();

  const sorterade = $derived([...(kartor ?? [])].sort((a, b) => (a.rad.titel ?? a.rad.id ?? '').localeCompare(b.rad.titel ?? b.rad.id ?? '', 'sv')));
  const projekt = $derived([...new Set((kartor ?? []).map((k) => k.rad.projekt).filter((p): p is string => !!p))].sort((a, b) => a.localeCompare(b, 'sv')));
  const antalArter = $derived(new Set((kartor ?? []).map(forstaArt).filter(Boolean)).size);

  const filtrerade = $derived.by(() => {
    const q = norm(minne.sok).trim();
    return sorterade.filter((k) => {
      const r = k.rad;
      if (r.visas === 'nej' && !minne.dolda && minne.status !== 'dold') return false;
      if (minne.projekt && r.projekt !== minne.projekt) return false;
      if (minne.status && k.status !== minne.status) return false;
      return !q || [r.titel, r.id, r.art, r.projekt].some((f) => norm(f).includes(q));
    });
  });

  const filternyckel = $derived(JSON.stringify([minne.sok, minne.projekt, minne.status, minne.dolda]));
  const grans = $derived(utokat.nyckel === filternyckel ? utokat.n : SIDSTORLEK);
  const visade = $derived(filtrerade.slice(0, grans));
  const matchar = (n: number) => `${n} ${n === 1 ? 'karta' : 'kartor'}`;

  const markeradeHar = $derived(filtrerade.filter((k) => markerade.has(k.rad.id!)).length);
  const alla = $derived(filtrerade.length > 0 && markeradeHar === filtrerade.length);
  const nagra = $derived(markeradeHar > 0 && !alla);
  const antalMarkerade = $derived(markerade.size);
  const markeradeIds = $derived(sorterade.map((k) => k.rad.id!).filter((id) => markerade.has(id)));
  const flera = $derived(`#/flera?ids=${markeradeIds.map(encodeURIComponent).join(',')}`);

  function markeraAlla(e: Event) {
    const pa = (e.currentTarget as HTMLInputElement).checked;
    for (const k of filtrerade) {
      if (pa) markerade.add(k.rad.id!);
      else markerade.delete(k.rad.id!);
    }
  }
  function markera(id: string, pa: boolean) {
    if (pa) markerade.add(id);
    else markerade.delete(id);
  }
  function rensaFilter() {
    minne.sok = '';
    minne.projekt = '';
    minne.status = '';
    minne.dolda = false;
  }

  // Dölj markerade: syns några av de markerade inte nu frågar en dialog först.
  function doljMarkerade() {
    if (markeradeIds.length === 0 || upptagen) return;
    if (antalMarkerade > markeradeHar) fragaDolj = true;
    else void dolj();
  }

  async function dolj() {
    const ids = markeradeIds;
    if (ids.length === 0 || upptagen) return;
    upptagen = true;
    doljFel = null;
    doljNotis = false;
    borttagna = 0;
    meddelanden = [];
    try {
      const svar = await andra<DoljSvar>('POST', '/api/dolj', { ids });
      const nya = new Map(svar.kartor.map((k) => [k.rad.id, k]));
      kartor = (kartor ?? []).map((k) => nya.get(k.rad.id) ?? k);
      for (const id of ids) markerade.delete(id);
      meddelanden = svar.meddelanden ?? [];
      doljNotis = true;
      void laddaLage();
    } catch (e) {
      doljFel = e instanceof ApiFel ? e.message : 'Kartorna gick inte att dölja.';
    } finally {
      upptagen = false;
    }
  }

  // Ta bort: frågar alltid. En publicerad karta (den har en version) tas också bort från webbplatsen när
  // man skickar, och då slutar länkar och citeringar till den att fungera; dialogen säger det tydligt och
  // föreslår Dölj markerade i stället.
  const attTaBort = $derived(sorterade.filter((k) => markerade.has(k.rad.id!)));
  const publiceradeMarkerade = $derived(attTaBort.filter((k) => k.version != null).length);
  const LISTMAX = 10;
  // Namnen i dialogen; två kartor med samma titel skiljs åt med id (listan i Bekrafta är nycklad på texten).
  const taBortLista = $derived([
    ...attTaBort.slice(0, LISTMAX).map((k) => {
      const t = k.rad.titel;
      const namn = t && attTaBort.filter((x) => x.rad.titel === t).length === 1 ? t : t ? `${t} (${k.rad.id})` : k.rad.id!;
      return k.version != null ? `${namn} (publicerad)` : namn;
    }),
    ...(attTaBort.length > LISTMAX ? [`och ${attTaBort.length - LISTMAX} till`] : []),
  ]);
  const taBortText = $derived.by(() => {
    const p = publiceradeMarkerade;
    const alla = attTaBort.length;
    if (p === 0) return 'Raderna tas bort ur katalogen. Dina rasterfiler rörs inte. Det går inte att ångra.';
    const vilka = alla === 1 ? 'Kartan är publicerad. Den' : p === alla ? `Alla ${p} är publicerade. De` : p === 1 ? '1 av dem är publicerad. Den' : `${p} av dem är publicerade. De`;
    return (
      `${vilka} tas bort från webbplatsen när du skickar, och länkar och citeringar till ${p === 1 ? 'den' : 'dem'} slutar fungera. ` +
      `Vill du bara att ${p === 1 ? 'den' : 'de'} inte ska synas, välj Dölj markerade i stället. Dina rasterfiler rörs inte. Det går inte att ångra.`
    );
  });
  const taBortJa = $derived(
    publiceradeMarkerade > 0 ? 'Ta bort, även från webbplatsen' : attTaBort.length === 1 ? 'Ta bort' : `Ta bort ${attTaBort.length}`,
  );

  function taBortMarkerade() {
    if (markeradeIds.length === 0 || upptagen) return;
    doljFel = null;
    doljNotis = false;
    borttagna = 0;
    borttagnaPublicerade = 0;
    fragaTaBort = true;
  }

  async function taBort() {
    const ids = attTaBort.map((k) => k.rad.id!);
    const publicerade = publiceradeMarkerade;
    if (ids.length === 0 || upptagen) return;
    upptagen = true;
    meddelanden = [];
    try {
      const svar = await andra<TaBortSvar>('POST', '/api/ta-bort', { ids, avenPublicerade: publicerade > 0 });
      const bort = new Set(svar.borttagna);
      kartor = (kartor ?? []).filter((k) => !bort.has(k.rad.id!));
      for (const id of bort) markerade.delete(id);
      borttagna = bort.size;
      borttagnaPublicerade = publicerade;
      meddelanden = svar.meddelanden ?? [];
      void laddaLage();
    } catch (e) {
      doljFel = e instanceof ApiFel ? e.message : 'Kartorna gick inte att ta bort.';
    } finally {
      upptagen = false;
    }
  }
</script>

<div class="rubrikrad">
  <div>
    <h1>Kartor</h1>
    {#if kartor}
      <p class="under">{kartor.length} kartor, {antalArter} arter. Ändringar sparas på den här datorn tills du skickar dem.</p>
    {/if}
  </div>
  <div class="knappar">
    <a class="knapp" href={lank('omgang')}
      ><svg aria-hidden="true" viewBox="0 0 24 24"><path d="M12 3 2 8l10 5 10-5-10-5Z M2 12l10 5 10-5 M2 16l10 5 10-5" stroke="currentColor" stroke-width="1.8" fill="none" stroke-linejoin="round" /></svg>Ny omgång</a
    >
    <a class="knapp primar" href={lank('ny')}
      ><svg aria-hidden="true" viewBox="0 0 24 24"><path d="M12 5v14M5 12h14" stroke="currentColor" stroke-width="2" stroke-linecap="round" fill="none" /></svg>Ny karta</a
    >
  </div>
</div>

{#if hash.jobb && (hash.pagar || hash.jobb.tillstand === 'fel')}
  <section class="jobbruta" aria-label="Pågående kontroll">
    <Jobbrad jobb={hash.jobb} />
  </section>
{/if}

<div role="status" class="notiser">
  {#if doljNotis}
    <p class="notis">Dolda. De försvinner från webbplatsen när du skickar.</p>
    {#each meddelanden as m (m)}
      <p class="notis">{m}</p>
    {/each}
  {/if}
  {#if borttagna > 0}
    <p class="notis">
      {borttagna === 1 ? 'Kartan är borttagen' : `${borttagna} kartor är borttagna`} ur katalogen.
      {borttagnaPublicerade > 0
        ? `${borttagnaPublicerade === 1 ? 'Den publicerade kartan' : 'De publicerade kartorna'} försvinner från webbplatsen när du skickar.`
        : 'Ändringen följer med när du skickar.'}
    </p>
    {#each meddelanden as m (m)}
      <p class="notis">{m}</p>
    {/each}
  {/if}
</div>
{#if doljFel}
  <p class="felruta" role="alert">{doljFel}</p>
{/if}

{#if laddFel}
  <p class="felruta" role="alert">{laddFel}</p>
  <div><button type="button" class="knapp" onclick={() => void ladda()}>Försök igen</button></div>
{:else if !kartor}
  <p role="status">Hämtar kartorna …</p>
{:else if kartor.length === 0}
  <div class="ruta tomt">
    <p>Det finns inga kartor än.</p>
    <p>Börja med <a href={lank('ny')}>Ny karta</a>.</p>
  </div>
{:else}
  <form class="ruta filter" role="search" aria-label="Filtrera kartor" onsubmit={(e) => e.preventDefault()}>
    <div class="falt sok">
      <label for="sok">Sök</label>
      <div class="sokruta">
        <input id="sok" type="search" autocomplete="off" placeholder="Titel, art, id eller projekt" bind:value={minne.sok} />
        <svg aria-hidden="true" viewBox="0 0 24 24"><circle cx="10.5" cy="10.5" r="6.5" stroke="currentColor" stroke-width="2" fill="none" /><path d="M15.5 15.5 21 21" stroke="currentColor" stroke-width="2" stroke-linecap="round" /></svg>
      </div>
    </div>
    <div class="falt val">
      <label for="filter-projekt">Projekt</label>
      <select id="filter-projekt" bind:value={minne.projekt}>
        <option value="">Alla projekt</option>
        {#each projekt as p (p)}
          <option value={p}>{p}</option>
        {/each}
      </select>
    </div>
    <div class="falt val">
      <label for="filter-status">Status</label>
      <select id="filter-status" bind:value={minne.status}>
        <option value="">Alla</option>
        {#each STATUSVAL as s (s)}
          <option value={s}>{STATUSTEXT[s]}</option>
        {/each}
      </select>
    </div>
    <label class="kryss"><input type="checkbox" bind:checked={minne.dolda} /> Visa dolda kartor</label>
  </form>

  <p class="sr" role="status">{matchar(filtrerade.length)} matchar</p>

  {#if antalMarkerade > 0}
    <div class="markerade" role="region" aria-label="Markerade kartor">
      <strong>
        {antalMarkerade}
        {antalMarkerade === 1 ? 'karta markerad' : 'kartor markerade'}{#if antalMarkerade > markeradeHar}
          ({antalMarkerade - markeradeHar} syns inte med filtren){/if}
      </strong>
      <a class="knapp primar" href={flera}>Ändra fält</a>
      <button type="button" class="knapp" disabled={upptagen} onclick={doljMarkerade}>Dölj markerade</button>
      <button type="button" class="knapp" disabled={upptagen} onclick={taBortMarkerade}>Ta bort</button>
      <button type="button" class="knapp text" onclick={() => markerade.clear()}>Avmarkera</button>
    </div>
  {/if}

  <div class="ruta tabellruta">
    {#if filtrerade.length === 0}
      <div class="tomt">
        <p>Inga kartor matchar sökningen och filtren.</p>
        <button type="button" class="knapp" onclick={rensaFilter}>Rensa sökning och filter</button>
      </div>
    {:else}
      <table>
        <caption>Visar {visade.length} av {filtrerade.length} kartor, sorterade på titel</caption>
        <thead>
          <tr>
            <th scope="col" class="smal"><input type="checkbox" aria-label="Markera alla" checked={alla} indeterminate={nagra} onchange={markeraAlla} /></th>
            <th scope="col" class="smal"><span class="sr">Artsilhuett</span></th>
            <th scope="col">Titel och id</th>
            <th scope="col">Art</th>
            <th scope="col">Projekt</th>
            <th scope="col">År</th>
            <th scope="col">Version</th>
            <th scope="col">Status</th>
          </tr>
        </thead>
        <tbody>
          {#each visade as k (k.rad.id)}
            {@const r = k.rad}
            <tr class:vald={markerade.has(r.id!)}>
              <td class="smal"><input type="checkbox" aria-label="Markera {r.titel ?? r.id}" checked={markerade.has(r.id!)} onchange={(e) => markera(r.id!, e.currentTarget.checked)} /></td>
              <td class="ikon"><Artikon art={r.art} livsstadium={r.livsstadium} kompakt /></td>
              <td>
                <a class="titel" href={lank('karta', r.id!)}>{r.titel ?? r.id}</a>
                <div class="id">{r.id}</div>
              </td>
              <td>{r.art ?? '–'}</td>
              <td>{r.projekt ?? '–'}</td>
              <td>{r.ar ?? '–'}</td>
              <td>{k.version ? `v${k.version}` : '–'}</td>
              <td><StatusPille status={k.status} /></td>
            </tr>
          {/each}
        </tbody>
      </table>
      {#if visade.length < filtrerade.length}
        <div class="fler">
          <button type="button" class="knapp" onclick={() => (utokat = { nyckel: filternyckel, n: grans + SIDSTORLEK })}>Visa fler</button>
        </div>
      {/if}
    {/if}
  </div>
{/if}

{#if fragaDolj}
  <Bekrafta
    rubrik="Dölj markerade kartor?"
    text="{antalMarkerade - markeradeHar} av de markerade syns inte nu. Dölj ändå alla {antalMarkerade}?"
    ja="Dölj alla {antalMarkerade}"
    nej="Dölj inte"
    onja={() => {
      fragaDolj = false;
      void dolj();
    }}
    onnej={() => (fragaDolj = false)}
  />
{/if}

{#if fragaTaBort}
  <Bekrafta
    rubrik={attTaBort.length === 1 ? 'Ta bort kartan?' : `Ta bort ${attTaBort.length} kartor?`}
    text={taBortText}
    lista={taBortLista}
    ja={taBortJa}
    nej="Avbryt"
    onja={() => {
      fragaTaBort = false;
      void taBort();
    }}
    onnej={() => (fragaTaBort = false)}
  />
{/if}

<style>
  .rubrikrad {
    display: flex;
    align-items: flex-end;
    gap: 16px;
    margin-bottom: 18px;
  }
  h1 {
    margin: 0;
    font-size: 2rem;
    font-weight: 400;
  }
  .under {
    margin: 2px 0 0;
    color: var(--dampad);
  }
  .knappar {
    display: flex;
    gap: 10px;
    margin-left: auto;
  }
  a.knapp {
    text-decoration: none;
  }
  .jobbruta,
  .ruta {
    margin-bottom: 12px;
    border: 1px solid var(--kortkant);
    border-radius: 4px;
    background: var(--yta);
  }
  .jobbruta {
    padding: 12px 16px;
  }
  .notiser {
    display: flex;
    flex-direction: column;
    gap: 0.5rem;
  }
  .notiser:not(:empty) {
    margin-bottom: 12px;
  }
  .felruta {
    margin-bottom: 12px;
  }
  .filter {
    display: flex;
    flex-wrap: wrap;
    align-items: flex-end;
    gap: 14px;
    padding: 14px 16px;
  }
  .sok {
    flex: 1 1 320px;
  }
  .val {
    width: 200px;
  }
  .sokruta {
    position: relative;
  }
  .sokruta svg {
    position: absolute;
    left: 10px;
    top: 9px;
    width: 20px;
    height: 20px;
    color: var(--dampad);
    pointer-events: none;
  }
  input[type='search'],
  select {
    font: inherit;
    font-size: 0.95rem;
    min-height: 38px;
    box-sizing: border-box;
    width: 100%;
    padding: 6px 10px;
    border: 1px solid var(--kant);
    border-radius: 4px;
    background: var(--yta);
    color: var(--text);
  }
  input[type='search'] {
    padding-left: 36px;
  }
  .kryss {
    display: flex;
    gap: 8px;
    align-items: center;
    min-height: 38px;
  }
  input[type='checkbox'] {
    width: 20px;
    height: 20px;
    accent-color: var(--tema);
  }
  .markerade {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 12px;
    margin-bottom: 12px;
    padding: 10px 16px;
    border: 1px solid #b9d2db;
    border-radius: 4px;
    background: var(--markering);
  }
  .markerade strong {
    font-weight: 500;
  }
  .markerade .primar {
    margin-left: 12px;
  }
  .knapp.text {
    border-color: transparent;
    background: transparent;
    color: var(--tema-mork); /* ligger på --markering, där --tema inte når 4,5:1 */
  }
  .tabellruta {
    overflow: hidden;
  }
  table {
    width: 100%;
    border-collapse: collapse;
    font-size: 0.95rem;
  }
  caption {
    padding: 12px 12px 4px;
    text-align: left;
    font-size: 0.875rem;
    color: var(--dampad);
  }
  th {
    padding: 10px 12px;
    border-bottom: 1px solid var(--linje);
    text-align: left;
    font-size: 0.875rem;
    font-weight: 500;
    color: var(--dampad);
  }
  td {
    padding: 8px 12px;
    border-bottom: 1px solid #e8eef0;
  }
  .smal {
    width: 44px;
  }
  td.ikon {
    width: 48px;
    padding: 8px 4px;
  }
  tr.vald {
    background: var(--markering);
  }
  tr.vald .titel {
    color: var(--tema-mork);
  }
  .titel {
    font-weight: 500;
  }
  .id {
    font-size: 0.8125rem;
    color: var(--dampad);
    overflow-wrap: anywhere;
  }
  .fler,
  .tomt {
    display: flex;
    justify-content: center;
    padding: 12px;
  }
  .tomt {
    flex-direction: column;
    align-items: center;
    gap: 12px;
    padding: 32px 12px;
  }
  .tomt p {
    margin: 0;
  }
  .sr {
    position: absolute;
    width: 1px;
    height: 1px;
    overflow: hidden;
    clip-path: inset(50%);
    margin: 0;
  }
</style>
