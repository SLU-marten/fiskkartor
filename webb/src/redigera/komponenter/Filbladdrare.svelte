<script lang="ts">
  // Filbläddraren: en modal <dialog> med mapparna och .tif-filerna under filrot (GET /api/filer). Varje
  // mapp och fil är en knapp, så att allt går med tangentbordet; "Upp en nivå" går tillbaka. Sökvägarna
  // är relativa till filrot och byggs av namnen precis som servern listade dem (en disk från macOS kan
  // ha NFD-namn), så att servern hittar rätt fil; de visas i NFC. Utan `flera` väljer ett klick på en
  // fil den; med `flera` kryssar man i filer, också i flera mappar, och väljer dem med "Välj N filer".
  // `forval` är filerna som redan är valda (till exempel omgångens filer): de är ikryssade från början.
  // Fokus går till rubriken när dialogen öppnas och till mappens namn när en mapp har lästs.
  import { onMount, tick, untrack } from 'svelte';
  import { SvelteSet } from 'svelte/reactivity';
  import { ApiFel, hamta, type FilerSvar } from '../api';
  import { storlek } from '../kartrad';

  type Props = {
    rubrik: string;
    /** Mappen att börja i, relativ till filrot. Tom: den översta. Finns den inte börjar bläddraren överst. */
    start?: string;
    flera?: boolean;
    /** Filer som är ikryssade från början (med `flera`), exakt som servern listade dem. */
    forval?: string[];
    onvalj: (filer: string[]) => void;
    /** När dialogen har stängts (vald fil, Avbryt eller Escape). */
    onstang: () => void;
  };
  let { rubrik, start = '', flera = false, forval = [], onvalj, onstang }: Props = $props();

  let dialog: HTMLDialogElement;
  let rubrikEl: HTMLHeadingElement;
  let platsEl = $state<HTMLParagraphElement | null>(null);
  const id = $props.id();

  let mapp = $state('');
  let lista = $state<FilerSvar | null>(null);
  let fel = $state<{ text: string; mapp: string } | null>(null);
  let laddar = $state(false);
  const valda = new SvelteSet<string>(untrack(() => forval));
  let fraga = 0;

  const visa = (t: string) => t.normalize('NFC');
  const sokvag = (namn: string) => (mapp ? `${mapp}/${namn}` : namn);
  const forelder = (m: string) => m.split('/').slice(0, -1).join('/');

  async function ladda(ny: string, fokus: boolean) {
    const nr = ++fraga;
    laddar = true;
    fel = null;
    try {
      const svar = await hamta<FilerSvar>(ny ? `/api/filer?mapp=${encodeURIComponent(ny)}` : '/api/filer');
      if (nr !== fraga) return;
      mapp = ny;
      lista = svar;
      laddar = false;
      if (fokus) {
        await tick();
        platsEl?.focus();
      }
    } catch (e) {
      if (nr !== fraga) return;
      laddar = false;
      if (ny && !lista && e instanceof ApiFel && e.status === 404) return ladda('', fokus);
      fel = { text: e instanceof ApiFel ? e.message : 'Mappen gick inte att läsa.', mapp: ny };
    }
  }

  onMount(() => {
    dialog.showModal();
    rubrikEl.focus();
    void ladda(start, false);
  });

  function valj(filer: string[]) {
    onvalj(filer);
    dialog.close();
  }

  function kryssa(fil: string, pa: boolean) {
    if (pa) valda.add(fil);
    else valda.delete(fil);
  }

  const antal = $derived(
    lista
      ? `${lista.mappar.length} ${lista.mappar.length === 1 ? 'mapp' : 'mappar'} och ${lista.filer.length} ${lista.filer.length === 1 ? 'fil' : 'filer'}`
      : '',
  );
</script>

<!-- Escape och dialog.close() ger händelsen close; onstang tar bort dialogen ur sidan. -->
<dialog bind:this={dialog} class="bladdrare" aria-labelledby="{id}-rubrik" onclose={onstang}>
  <h2 id="{id}-rubrik" tabindex="-1" bind:this={rubrikEl}>{rubrik}</h2>
  <p class="hjalp">Filerna ligger på den gemensamma disken. Här syns mapparna och .tif-filerna.</p>

  <div class="plats">
    <p class="mapp" tabindex="-1" bind:this={platsEl}>Mapp: {mapp ? visa(mapp) : 'den översta'}</p>
    {#if mapp}
      <button type="button" class="knapp" onclick={() => ladda(forelder(mapp), true)}
        ><svg aria-hidden="true" viewBox="0 0 24 24"><path d="M12 19V5M6 11l6-6 6 6" stroke="currentColor" stroke-width="2" fill="none" stroke-linecap="round" stroke-linejoin="round" /></svg
        >Upp en nivå</button
      >
    {/if}
  </div>

  <p class="sr" role="status">{laddar ? 'Läser mappen …' : antal}</p>
  {#if fel}
    <div class="felruta" role="alert">
      <p>{fel.text}</p>
      <button type="button" class="knapp" onclick={() => ladda(fel!.mapp, true)}>Försök igen</button>
    </div>
  {/if}

  {#if lista}
    <div class="listor" aria-busy={laddar}>
      {#if lista.mappar.length > 0}
        <h3>Mappar</h3>
        <ul>
          {#each lista.mappar as m (m)}
            <li>
              <button type="button" class="post" onclick={() => ladda(sokvag(m), true)}
                ><svg aria-hidden="true" viewBox="0 0 24 24"><path d="M3 6h6l2 2h10v11H3z" stroke="currentColor" stroke-width="1.8" fill="none" stroke-linejoin="round" /></svg
                ><span class="namn">{visa(m)}</span></button
              >
            </li>
          {/each}
        </ul>
      {/if}
      <h3>Filer</h3>
      {#if lista.filer.length === 0}
        <p class="tomt">Här finns inga .tif-filer.</p>
      {:else}
        <ul>
          {#each lista.filer as f (f.namn)}
            {@const fil = sokvag(f.namn)}
            <li>
              {#if flera}
                <label class="post"
                  ><input type="checkbox" checked={valda.has(fil)} onchange={(e) => kryssa(fil, e.currentTarget.checked)} /><span class="namn"
                    >{visa(f.namn)}</span
                  >
                  <span class="storlek">{storlek(f.bytes)}</span></label
                >
              {:else}
                <button type="button" class="post" onclick={() => valj([fil])}
                  ><svg aria-hidden="true" viewBox="0 0 24 24"><path d="M6 3h8l4 4v14H6z M14 3v4h4" stroke="currentColor" stroke-width="1.8" fill="none" stroke-linejoin="round" /></svg
                  ><span class="namn">{visa(f.namn)}</span>
                  <span class="storlek">{storlek(f.bytes)}</span></button
                >
              {/if}
            </li>
          {/each}
        </ul>
        {#if flera}
          <div>
            <button type="button" class="knapp" onclick={() => lista?.filer.forEach((f) => valda.add(sokvag(f.namn)))}>Markera alla filer i mappen</button>
          </div>
        {/if}
      {/if}
    </div>
  {/if}

  <div class="knappar">
    {#if flera}
      <button type="button" class="knapp primar" disabled={valda.size === 0} onclick={() => valj([...valda])}
        >{valda.size === 1 ? 'Välj 1 fil' : `Välj ${valda.size} filer`}</button
      >
    {/if}
    <button type="button" class="knapp" onclick={() => dialog.close()}>Avbryt</button>
  </div>
</dialog>

<style>
  dialog {
    width: min(40rem, calc(100vw - 2rem));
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
    gap: 0.75rem;
  }
  h2 {
    margin: 0;
    font-size: 1.5rem;
    font-weight: 500;
  }
  h2:focus,
  .mapp:focus {
    outline: none;
  }
  .mapp:focus-visible {
    outline: 2px solid var(--tema);
    outline-offset: 2px;
  }
  h3 {
    margin: 0.5rem 0 0.25rem;
    font-size: 1rem;
    font-weight: 500;
    color: var(--dampad);
  }
  p {
    margin: 0;
  }
  .hjalp {
    color: var(--dampad);
    font-size: 0.95rem;
  }
  .plats {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 0.75rem;
    min-height: 40px;
  }
  .mapp {
    flex: 1;
    font-weight: 500;
    overflow-wrap: anywhere;
  }
  .felruta {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 0.75rem;
  }
  .felruta p {
    flex: 1 1 16rem;
  }
  ul {
    margin: 0;
    padding: 0;
    list-style: none;
    border: 1px solid var(--kortkant);
    border-radius: 4px;
  }
  li + li {
    border-top: 1px solid var(--kortkant);
  }
  .post {
    display: flex;
    align-items: center;
    gap: 0.6rem;
    width: 100%;
    min-height: 44px;
    box-sizing: border-box;
    padding: 0.4rem 0.75rem;
    border: 0;
    background: var(--yta);
    color: var(--text);
    font: inherit;
    text-align: left;
    cursor: pointer;
  }
  button.post:hover,
  label.post:hover {
    background: var(--markering);
  }
  button.post:focus-visible {
    outline: 3px solid var(--tema);
    outline-offset: -3px;
  }
  .post svg {
    flex: none;
    width: 22px;
    height: 22px;
    color: var(--tema-mork);
  }
  .post input {
    flex: none;
    width: 20px;
    height: 20px;
    accent-color: var(--tema);
  }
  .namn {
    flex: 1;
    min-width: 0;
    overflow-wrap: anywhere;
  }
  .storlek {
    flex: none;
    font-size: 0.875rem;
    color: var(--dampad);
  }
  .tomt {
    color: var(--dampad);
  }
  .knappar {
    display: flex;
    flex-wrap: wrap;
    justify-content: flex-end;
    gap: 0.75rem;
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
