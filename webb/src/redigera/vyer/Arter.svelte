<script lang="ts">
  // Arter (Red-NyArt): alla arter i katalogen med silhuett eller "Saknar silhuett". För en art utan silhuett
  // laddar man upp bilden från Artfakta i webbläsaren; servern kontrollerar den (POST /api/silhuett) och
  // ger silhuetten och en lista med kontroller, och Spara (PUT /api/silhuett?art=<katalogens namn>) sparar
  // bara silhuetten. Bilden skickas som råa byte med filens Content-Type, sparas aldrig i repot och
  // hålls inte kvar efter vyn: webbläsarens adress till bilden frigörs när man byter bild eller art, eller
  // lämnar vyn. Silhuetten visas som liten och stor ikon och på artkortet med portalens egna komponenter, som
  // läser silhuetterna ur lib/arter; den nya silhuetten läggs dit medan den förhandsvisas och tas bort igen.
  import { onDestroy, onMount, tick } from 'svelte';
  import inbyggda from '../../assets/arter/silhuetter.json';
  import Artikon from '../../komponenter/Artikon.svelte';
  import Artkort from '../../komponenter/Artkort.svelte';
  import { anvandSilhuetter, liknandeArt, silhuettFor, type Silhuett } from '../../lib/arter';
  import type { ArtGrupp } from '../../lib/artgrupper';
  import { ApiFel, hamta, type ArtSvar, type Kontroll } from '../api';
  import { laddaLage } from '../lage.svelte';

  type Art = ArtSvar['arter'][number];
  // POST /api/silhuett: w, h och d är null när bilden inte gick att göra en silhuett av (kontrollen har då ett fel).
  type Granskning = { w: number | null; h: number | null; d: string | null; kontroll: Kontroll[] };

  let arter = $state<Art[] | null>(null);
  let basis = $state<Record<string, Silhuett>>({});
  let laddFel = $state<string | null>(null);
  let valt = $state<string | null>(null);

  let fil = $state<File | null>(null);
  let bildUrl = $state<string | null>(null);
  let granskning = $state<Granskning | null>(null);
  let granskar = $state(false);
  let uppladdFel = $state<string | null>(null);
  let sparaFel = $state<string | null>(null);
  let sparar = $state(false);
  let sparad = $state<string | null>(null);
  // Räknas upp när silhuetterna i lib/arter byts, så att ikonerna och kortet ritas om (de läser dem en gång).
  let ver = $state(0);
  let lopnr = 0;

  let kontrollEl = $state<HTMLElement>();
  let felEl = $state<HTMLElement>();
  let klartEl = $state<HTMLElement>();
  let bildfil = $state<HTMLInputElement>();

  const grund = (): Record<string, Silhuett> => (Object.keys(basis).length > 0 ? { ...basis } : (inbyggda as Record<string, Silhuett>));
  const siffra = (n: number, en: string, flera: string) => `${n} ${n === 1 ? en : flera}`;

  async function ladda() {
    laddFel = null;
    try {
      const [a, s] = await Promise.all([hamta<ArtSvar>('/api/arter'), hamta<Record<string, Silhuett>>('/api/silhuetter')]);
      basis = s && typeof s === 'object' ? s : {};
      anvandSilhuetter(grund());
      arter = a.arter;
      if (!valt || !a.arter.some((x) => x.namn === valt)) valt = (a.arter.find((x) => !x.silhuett) ?? a.arter[0])?.namn ?? null;
      ver++;
    } catch (e) {
      laddFel = e instanceof ApiFel ? e.message : 'Arterna gick inte att hämta.';
    }
  }
  onMount(() => void ladda());

  function rensaBild() {
    lopnr++;
    if (bildUrl) URL.revokeObjectURL(bildUrl);
    bildUrl = null;
    fil = null;
    granskning = null;
    granskar = false;
    uppladdFel = null;
    sparaFel = null;
    if (bildfil) bildfil.value = '';
    anvandSilhuetter(grund());
    ver++;
  }
  onDestroy(() => {
    if (bildUrl) URL.revokeObjectURL(bildUrl);
    anvandSilhuetter(grund());
  });

  function valj(namn: string) {
    if (namn === valt) return;
    rensaBild();
    sparad = null;
    valt = namn;
  }

  const art = $derived(arter?.find((a) => a.namn === valt) ?? null);
  const saknar = $derived((arter ?? []).filter((a) => !a.silhuett).length);
  const felIKontroll = $derived(!!granskning?.kontroll.some((k) => k.typ === 'fel'));
  const ny = $derived<Silhuett | null>(granskning && !felIKontroll && granskning.d ? { w: granskning.w ?? 0, h: granskning.h ?? 0, d: granskning.d } : null);

  async function valjBild(e: Event & { currentTarget: HTMLInputElement }) {
    const f = e.currentTarget.files?.[0];
    if (!f || !art) return;
    const namn = art.namn;
    rensaBild();
    const min = lopnr;
    fil = f;
    bildUrl = URL.createObjectURL(f);
    granskar = true;
    try {
      const g = await hamta<Granskning>(`/api/silhuett?art=${encodeURIComponent(namn)}`, {
        method: 'POST',
        body: f,
        headers: { 'Content-Type': f.type || 'application/octet-stream' },
      });
      if (min !== lopnr) return;
      granskning = g;
      if (g.d && !g.kontroll.some((k) => k.typ === 'fel')) anvandSilhuetter({ ...grund(), [namn]: { w: g.w ?? 0, h: g.h ?? 0, d: g.d } });
      ver++;
      granskar = false;
      await tick();
      kontrollEl?.focus();
    } catch (err) {
      if (min !== lopnr) return;
      const text = err instanceof ApiFel ? err.message : 'Bilden gick inte att granska.';
      rensaBild();
      uppladdFel = text;
      await tick();
      felEl?.focus();
    }
  }

  async function spara() {
    if (!art || !fil || !ny || sparar) return;
    const namn = art.namn;
    sparar = true;
    sparaFel = null;
    try {
      const s = await hamta<Silhuett>(`/api/silhuett?art=${encodeURIComponent(namn)}`, {
        method: 'PUT',
        body: fil,
        headers: { 'Content-Type': fil.type || 'application/octet-stream' },
      });
      basis = { ...basis, [namn]: { w: s.w, h: s.h, d: s.d } };
      arter = (arter ?? []).map((a) => (a.namn === namn ? { ...a, silhuett: true } : a));
      rensaBild();
      sparad = namn;
      void laddaLage();
      await tick();
      klartEl?.focus();
    } catch (e) {
      sparaFel = e instanceof ApiFel ? e.message : 'Silhuetten gick inte att spara.';
    } finally {
      sparar = false;
    }
  }

  /** Silhuetten som ritas i listan: den sparade, annars den som portalen redan har för arten. */
  const listsil = (namn: string): Silhuett | null => basis[namn] ?? silhuettFor(namn);
  const skala = (s: Silhuett, bredd: number, hojd: number) => Math.min(bredd / s.w, hojd / s.h);

  const grupp = $derived<ArtGrupp | null>(art ? { nyckel: art.namn, namn: art.namn, latin: art.latin, art: art.namn, kartor: [] } : null);
  const visaIkoner = $derived(!!art && (art.silhuett || !!ny));
  // Ett namn utan silhuett som bara skiljer sig med å, ä, ö från en art som har en ("Sikloja").
  const liknande = $derived.by(() => {
    void ver;
    return art && !art.silhuett ? liknandeArt(art.namn) : null;
  });
  const KONTROLLPREFIX = { ok: 'Ok', varning: 'Varning', fel: 'Fel' } as const;
</script>

<div class="rubrikrad">
  <div>
    <h1>Arter</h1>
    {#if arter}
      <p class="under">{siffra(arter.length, 'art', 'arter')} i katalogen. {saknar === 0 ? 'Alla har silhuett.' : `${saknar} saknar silhuett.`}</p>
    {/if}
  </div>
</div>

{#if laddFel}
  <p class="felruta" role="alert">{laddFel}</p>
  <div><button type="button" class="knapp" onclick={() => void ladda()}>Försök igen</button></div>
{:else if !arter}
  <p role="status">Hämtar arterna …</p>
{:else if arter.length === 0}
  <div class="ruta tomt"><p>Katalogen har inga arter än.</p></div>
{:else}
  <div class="rutnat">
    <div class="ruta lista">
      <ul aria-label="Arter i katalogen">
        {#each arter as a (a.namn)}
          {@const s = a.silhuett ? listsil(a.namn) : null}
          <li>
            <button type="button" class="rad" class:vald={a.namn === valt} aria-current={a.namn === valt ? 'true' : undefined} onclick={() => valj(a.namn)}>
              <span class="mini">
                {#if s}
                  <svg role="img" aria-label="Silhuett av {a.namn}" viewBox={`0 0 ${s.w} ${s.h}`} width={s.w * skala(s, 56, 22)} height={s.h * skala(s, 56, 22)}>
                    <path d={s.d} />
                  </svg>
                {:else}
                  <span class="tom" aria-hidden="true"></span>
                {/if}
              </span>
              <span class="namn">{a.namn}</span>
              <span class="sida">
                {#if !a.silhuett}
                  <span class="saknas"
                    ><svg aria-hidden="true" viewBox="0 0 24 24"><path d="M12 4 2 20h20L12 4Z M12 10v4 M12 17v.5" /></svg>Saknar silhuett</span
                  >
                {:else}
                  <span class="antal">{siffra(a.antal, 'karta', 'kartor')}</span>
                {/if}
              </span>
            </button>
          </li>
        {/each}
      </ul>
    </div>

    {#if art && grupp}
      <section class="ruta panel" aria-labelledby="h-art">
        <div>
          <h2 id="h-art">{art.namn}</h2>
          <p class="under">
            {#if art.silhuett}Har silhuett. Finns i {siffra(art.antal, 'karta', 'kartor')}.{:else}Ny art i {siffra(art.antal, 'karta', 'kartor')}.{/if}
          </p>
        </div>

        {#if sparad === art.namn}
          <p class="notis" role="status" tabindex="-1" bind:this={klartEl}>Silhuetten för {art.namn} är sparad. Den syns i listan och ändringen väntar på att skickas.</p>
        {/if}

        <dl class="namnrad">
          <div><dt>Namn i katalogen</dt><dd>{art.namn}</dd></div>
          <div><dt>Vetenskapligt namn</dt><dd>{art.latin ?? '–'}</dd></div>
        </dl>

        {#if !art.silhuett && liknande}
          <p class="notis" id="art-liknande">
            {liknande} har redan en silhuett. Är det samma art är namnet stavat utan å, ä eller ö: ändra Art till {liknande} på kartans sida, så används
            silhuetten och arten blir inte två arter på webbplatsen.
          </p>
        {/if}
        {#if !art.silhuett}
          <div class="falt">
            <label for="bildfil">Välj bilden från Artfakta</label>
            <input id="bildfil" type="file" accept="image/png,image/jpeg" bind:this={bildfil} onchange={valjBild} aria-describedby="bildhjalp" />
            <p class="hjalp" id="bildhjalp">PNG eller JPEG, högst 20 MB. Bilden sparas inte i repot, bara silhuetten. Silhuetten sparas under katalogens namn: {art.namn}.</p>
          </div>

          {#if uppladdFel}
            <p class="felruta" role="alert" tabindex="-1" bind:this={felEl}>{uppladdFel}</p>
          {/if}
          {#if granskar}
            <p role="status">Kontrollerar bilden …</p>
          {/if}

          {#if bildUrl && fil && !granskar}
            <div class="tva">
              <div class="kol">
                <h3>Bilden från Artfakta</h3>
                <div class="ram bild"><img src={bildUrl} alt="Bilden från Artfakta: {fil.name}" /></div>
                <p class="filnamn">{fil.name}</p>
              </div>
              <div class="kol">
                <h3>Silhuetten</h3>
                <div class="ram sil">
                  {#if ny}
                    <svg role="img" aria-label="Silhuetten som gjordes av bilden" viewBox={`0 0 ${ny.w} ${ny.h}`}><path d={ny.d} /></svg>
                  {:else}
                    <p class="ingen">Ingen silhuett kunde göras av bilden.</p>
                  {/if}
                </div>
                {#if granskning}
                  <div role="group" aria-label="Kontroll av bilden" tabindex="-1" bind:this={kontrollEl} class="kontroll">
                    <ul>
                      {#each granskning.kontroll as k (k.text)}
                        <li class={k.typ}>
                          <svg aria-hidden="true" viewBox="0 0 24 24">
                            {#if k.typ === 'ok'}<path d="m5 12 5 5 9-10" />{:else if k.typ === 'varning'}<path d="M12 4 2 20h20L12 4Z M12 10v4 M12 17v.5" />{:else}<path d="M6 6l12 12M18 6 6 18" />{/if}
                          </svg>
                          <span><span class="sr">{KONTROLLPREFIX[k.typ]}:&nbsp;</span>{k.text}</span>
                        </li>
                      {/each}
                    </ul>
                  </div>
                {/if}
              </div>
            </div>
          {/if}
        {/if}

        {#if visaIkoner}
          <section aria-labelledby="h-app">
            <h3 id="h-app">Så här ser den ut i appen</h3>
            {#key ver}
              <div class="ikoner">
                <span class="ikon"><Artikon art={art.namn} /><span>Lek och uppväxt</span></span>
                <span class="ikon"><Artikon art={art.namn} livsstadium="vuxen" /><span>Vuxen</span></span>
                <div class="kort"><Artkort {grupp} lank={() => '#'} lang="sv" /></div>
              </div>
            {/key}
          </section>
        {/if}

        {#if !art.silhuett && bildUrl && !granskar}
          <div class="spara">
            <button type="button" class="knapp primar" disabled={!ny || sparar} aria-describedby="sparahjalp" onclick={() => void spara()}>Spara silhuetten</button>
            <span class="hjalp" id="sparahjalp">
              {#if felIKontroll}Det går inte att spara förrän kontrollen är utan fel. Välj en annan bild.{:else}Bilden sparas inte i repot, bara silhuetten. Webbplatsen byggs om när du skickar ändringarna.{/if}
            </span>
          </div>
          {#if sparaFel}
            <p class="felruta" role="alert">{sparaFel}</p>
          {/if}
        {/if}
      </section>
    {/if}
  </div>
{/if}

<style>
  .rubrikrad {
    margin-bottom: 18px;
  }
  h1 {
    margin: 0;
    font-size: 2rem;
    font-weight: 400;
  }
  h2 {
    margin: 0;
    font-size: 1.4rem;
    font-weight: 500;
  }
  h3 {
    margin: 0 0 8px;
    font-size: 1rem;
    font-weight: 500;
  }
  .under {
    margin: 2px 0 0;
    color: var(--dampad);
  }
  .rutnat {
    display: grid;
    grid-template-columns: 340px minmax(0, 1fr);
    gap: 20px;
    align-items: start;
  }
  .ruta {
    border: 1px solid var(--kortkant);
    border-radius: 4px;
    background: var(--yta);
  }
  .tomt {
    padding: 32px 12px;
    text-align: center;
  }
  .lista ul {
    margin: 0;
    padding: 0;
    list-style: none;
    max-height: 70vh;
    overflow-y: auto;
  }
  .rad {
    display: flex;
    align-items: center;
    gap: 12px;
    width: 100%;
    min-height: 44px;
    box-sizing: border-box;
    padding: 9px 12px;
    border: 0;
    border-bottom: 1px solid var(--linje);
    background: var(--yta);
    color: var(--text);
    font: inherit;
    font-size: 0.95rem;
    text-align: left;
    cursor: pointer;
  }
  .rad:hover {
    background: var(--mjuk);
  }
  .rad.vald {
    background: var(--markering);
    font-weight: 500;
  }
  .mini {
    flex: none;
    display: flex;
    align-items: center;
    width: 56px;
  }
  .mini svg path {
    fill: var(--tema);
  }
  .tom {
    display: block;
    width: 56px;
    height: 22px;
    box-sizing: border-box;
    border: 1px dashed var(--kant);
    border-radius: 3px;
  }
  .sida {
    margin-left: auto;
    font-size: 0.8125rem;
    color: var(--dampad);
  }
  .saknas {
    display: flex;
    align-items: center;
    gap: 4px;
    color: var(--text);
  }
  .saknas svg,
  .kontroll svg {
    flex: none;
    width: 18px;
    height: 18px;
    fill: none;
    stroke: currentColor;
    stroke-width: 2;
    stroke-linecap: round;
    stroke-linejoin: round;
  }
  .panel {
    display: flex;
    flex-direction: column;
    gap: 16px;
    padding: 18px 20px;
  }
  .namnrad {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 16px;
    margin: 0;
  }
  .namnrad dt {
    font-size: 0.8125rem;
    color: var(--dampad);
  }
  .namnrad dd {
    margin: 0;
  }
  .falt input[type='file'] {
    font: inherit;
    font-size: 0.95rem;
    color: var(--text);
  }
  .tva {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 16px;
  }
  .kol {
    display: flex;
    flex-direction: column;
    min-width: 0;
  }
  .ram {
    display: flex;
    align-items: center;
    justify-content: center;
    height: 220px;
    box-sizing: border-box;
    border: 1px solid var(--kortkant);
    border-radius: 4px;
    overflow: hidden;
  }
  .bild {
    background: var(--yta);
  }
  .bild img {
    max-width: 100%;
    max-height: 100%;
    object-fit: contain;
  }
  .sil {
    background: var(--sida);
  }
  .sil svg {
    width: 300px;
    max-width: 90%;
    max-height: 90%;
    display: block;
  }
  .sil path {
    fill: var(--tema);
  }
  .ingen {
    margin: 0;
    padding: 0 12px;
    text-align: center;
  }
  .filnamn {
    margin: 4px 0 0;
    font-size: 0.875rem;
    color: var(--dampad);
    overflow-wrap: anywhere;
  }
  .kontroll {
    margin-top: 8px;
  }
  .kontroll:focus-visible {
    outline: 3px solid var(--tema);
    outline-offset: 2px;
  }
  .kontroll ul {
    margin: 0;
    padding: 0;
    list-style: none;
  }
  .kontroll li {
    display: flex;
    gap: 8px;
    align-items: flex-start;
    padding: 4px 0;
  }
  .kontroll li.ok svg {
    color: var(--tema);
  }
  .kontroll li.fel svg {
    color: var(--fel);
  }
  .ikoner {
    display: flex;
    flex-wrap: wrap;
    gap: 28px;
    align-items: center;
  }
  .ikon {
    display: flex;
    gap: 10px;
    align-items: center;
    font-size: 0.875rem;
  }
  .kort {
    width: 280px;
  }
  .spara {
    display: flex;
    flex-wrap: wrap;
    gap: 10px;
    align-items: center;
    padding-top: 14px;
    border-top: 1px solid var(--linje);
  }
  .hjalp {
    margin: 0;
    font-size: 0.875rem;
    color: var(--dampad);
  }
  [tabindex='-1']:focus-visible {
    outline: 3px solid var(--tema);
    outline-offset: 2px;
  }
  .sr {
    position: absolute;
    width: 1px;
    height: 1px;
    overflow: hidden;
    clip-path: inset(50%);
    margin: 0;
  }
  @media (max-width: 56rem) {
    .rutnat,
    .tva,
    .namnrad {
      grid-template-columns: 1fr;
    }
    .lista ul {
      max-height: 40vh;
    }
  }
  @media (forced-colors: active) {
    .mini svg path,
    .sil path {
      fill: CanvasText;
    }
  }
</style>
