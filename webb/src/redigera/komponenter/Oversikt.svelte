<script lang="ts">
  // Översikten: kartan som den visas på webbplatsen. Överst portalens artkort (en bild, därför inert:
  // länken i kortet leder ingenstans här), sedan alla uppgifter. Det som saknas eller är fel står i
  // rött, och en sammanfattning (en liveregion) räknar upp det som måste rättas, med länkar till
  // fälten. Sist Spara och Publicera, förloppet och utfallet: ett lyckat utfall i en liveregion, ett fel
  // eller en konflikt (409) som larm, med "Läs in raden igen". fokusera() flyttar fokus till utfallet.
  import { tick } from 'svelte';
  import Artkort from '../../komponenter/Artkort.svelte';
  import type { Klass } from '../../lib/katalog';
  import type { Jobb, KatalogKolumn, Rad } from '../api';
  import { artgrupp, ETIKETT, klasstext, storlek, type FelPost } from '../kartrad';
  import { harLagerform, PALETTVAL, radensLager } from '../lager';
  import Jobbrad from './Jobbrad.svelte';

  type Props = {
    rad: Rad;
    visas: 'ja' | 'nej';
    fel: FelPost[];
    /** Falskt medan uppgifterna kontrolleras. */
    kontrollerad: boolean;
    klasser: Klass[] | null;
    /** Koordinatsystemets namn för den klassade filen. */
    crs: string | null;
    webbBytes: number | null;
    /** Ändras när silhuetterna har lästs, så att artkortet ritas om. */
    silhuetter?: number;
    /** Ny karta eller utkast: knappen heter "Spara utkast". */
    utkast: boolean;
    upptagen: boolean;
    kanPublicera: boolean;
    /** Publiceringsjobbet medan det pågår. */
    jobb: Jobb | null;
    meddelande: { typ: 'ok' | 'fel'; text: string } | null;
    varningar: string[];
    /** Texten i ett 409 från Spara. */
    konflikt: string | null;
    /** Raden finns i katalogen och kan läsas in igen. */
    kanLasaIn: boolean;
    /** Flyttar fokus till fältet (fellänkarna). */
    onfalt: (falt: string) => void;
    onspara: () => void;
    onpublicera: () => void;
    onavbryt: () => void;
    onlasin: () => void;
  };
  let {
    rad,
    visas,
    fel,
    kontrollerad,
    klasser,
    crs,
    webbBytes,
    silhuetter = 0,
    utkast,
    upptagen,
    kanPublicera,
    jobb,
    meddelande,
    varningar,
    konflikt,
    kanLasaIn,
    onfalt,
    onspara,
    onpublicera,
    onavbryt,
    onlasin,
  }: Props = $props();

  let utfall: HTMLDivElement;
  /** Fokus till utfallet efter Spara, Publicera och Läs in raden igen. */
  export async function fokusera() {
    await tick();
    utfall?.querySelector<HTMLElement>('[data-utfall]')?.focus();
  }

  const KRAVDA = new Set<string>(['id', 'titel', 'projekt', 'kalla', 'citering', 'ar', 'licens', 'kontakt', 'sprak', 'farg', 'fil_klassad']);
  const felFalt = $derived(new Set(fel.map((f) => f.falt).filter(Boolean) as string[]));
  const lagerform = $derived(harLagerform(rad));

  type Post = { etikett: string; falt: string; varde: string | null; lang?: string };
  const poster = $derived.by((): Post[] => {
    const r = rad;
    const p = (falt: KatalogKolumn, varde: string | null = r[falt], etikett = ETIKETT[falt]): Post => ({ etikett, falt, varde });
    const art = r.art ? (r.livsstadium ? `${r.art}, ${r.livsstadium.toLocaleLowerCase('sv')}` : r.art) : null;
    const lista: Post[] = [
      p('titel'),
      p('id'),
      p('art', art),
      { ...p('vetenskapligt_namn'), lang: 'la' },
      p('projekt'),
      p('kalla'),
      p('citering'),
      p('ar'),
      p('licens'),
      p('kontakt'),
      p('doi'),
      ...(lagerform
        ? [p('lager', radensLager(r).map((l) => l.namn || l.id || 'Namnlöst lager').join(', ') || null)]
        : [p('klasser', klasser ? klasstext(klasser) : r.klasser), p('fil_klassad'), p('fil_kontinuerlig')]),
      { etikett: 'Koordinatsystem', falt: '', varde: crs },
      { etikett: 'På webben', falt: '', varde: webbBytes ? `cirka ${storlek(webbBytes)}` : null },
      p('visas', visas === 'nej' ? 'Nej' : 'Ja', 'Visas'),
      p('sprak', r.sprak === 'sv' ? 'Svenska' : r.sprak === 'en' ? 'Engelska' : r.sprak, 'Språk'),
      p('havsomrade'),
      p('omrade'),
      p('rodlista'),
      p('simblasa'),
      p('livsmiljo'),
      p('fiskbarometern'),
      p('kvalitet'),
      ...(lagerform ? [] : [p('farg', PALETTVAL.find(([v]) => v === r.farg)?.[1] ?? r.farg)]),
    ];
    // En kontinuerlig karta behöver ingen klassad fil (eller klasser).
    const bara = (!r.fil_klassad && !!r.fil_kontinuerlig) || lagerform;
    return lista.filter(
      (x) => x.varde || (KRAVDA.has(x.falt) && !(bara && x.falt === 'fil_klassad')) || (lagerform && x.falt === 'lager') || felFalt.has(x.falt),
    );
  });

  function folj(e: MouseEvent, falt: string) {
    e.preventDefault();
    onfalt(falt);
  }
</script>

{#snippet felikon()}
  <svg aria-hidden="true" viewBox="0 0 24 24"
    ><circle cx="12" cy="12" r="9" stroke="currentColor" stroke-width="2" fill="none" /><path d="M12 7v6 M12 16.5v.5" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" /></svg
  >
{/snippet}

<div class="oversikt">
  <div>
    <h2 id="oversikt-rubrik">Översikt</h2>
    <p class="under">Så här visas kartan på webbplatsen.</p>
  </div>

  {#if rad.titel || rad.art}
    {#key silhuetter}
      <div class="kort" inert>
        <Artkort grupp={artgrupp(rad)} lank={() => '#'} lang="sv" />
      </div>
    {/key}
  {/if}

  <dl>
    {#each poster as post (post.etikett)}
      {@const egna = fel.filter((f) => f.falt === post.falt)}
      <div>
        <dt>{post.etikett}</dt>
        {#if !post.varde}
          <dd class="saknas">{@render felikon()}Saknas</dd>
        {:else}
          <dd lang={post.lang}>
            {post.varde}{#if egna.length}<span class="feltext">{@render felikon()}{egna.map((f) => f.text).join(' ')}</span>{/if}
          </dd>
        {/if}
      </div>
    {/each}
  </dl>

  <div role="status" class="sammanfattning" class:felyta={kontrollerad && fel.length > 0}>
    {#if !kontrollerad}
      <p>Kontrollerar uppgifterna …</p>
    {:else if fel.length > 0}
      {@render felikon()}
      <div>
        <p>{fel.length === 1 ? '1 sak' : `${fel.length} saker`} att rätta innan kartan kan publiceras:</p>
        <ul>
          {#each fel as f, i (i)}
            {@const falt = f.falt}
            <li>{#if falt}<a href="#falt-{falt}" onclick={(e) => folj(e, falt)}>{f.text}</a>{:else}{f.text}{/if}</li>
          {/each}
        </ul>
      </div>
    {:else}
      <p>Allt är ifyllt. Kartan kan publiceras.</p>
    {/if}
  </div>

  <div class="knappar">
    <button type="button" class="knapp" disabled={upptagen} onclick={onspara}>{utkast ? 'Spara utkast' : 'Spara'}</button>
    <button type="button" class="knapp primar" disabled={!kanPublicera} aria-describedby="publicera-hjalp" onclick={onpublicera}>Publicera</button>
  </div>
  <p class="under" id="publicera-hjalp">
    Publicera gör om filen för webben och lägger kartan i katalogen. Den syns på webbplatsen när du har skickat ändringarna.
  </p>
  {#if jobb}
    <Jobbrad {jobb} {onavbryt} />
  {/if}
  <div class="utfall" bind:this={utfall}>
    <div role="status" class="utfall">
      {#if meddelande?.typ === 'ok'}
        <p class="klart" tabindex="-1" data-utfall>{meddelande.text}</p>
      {/if}
      {#each varningar as v, i (i)}
        <p class="notis">{v}</p>
      {/each}
    </div>
    {#if meddelande?.typ === 'fel'}
      <p class="felruta" role="alert" tabindex="-1" data-utfall>{meddelande.text}</p>
    {/if}
    {#if konflikt}
      <div class="felruta konflikt" role="alert" tabindex="-1" data-utfall>
        <p>{konflikt}</p>
        {#if kanLasaIn}
          <p>Läser du in raden igen ersätts det du har ändrat här av raden i Excel.</p>
          <button type="button" class="knapp" onclick={onlasin}>Läs in raden igen</button>
        {:else}
          <p>Välj ett annat id.</p>
        {/if}
      </div>
    {/if}
  </div>
</div>

<style>
  .oversikt {
    display: flex;
    flex-direction: column;
    gap: 14px;
  }
  h2 {
    margin: 0;
    font-size: 1.1875rem;
    font-weight: 500;
  }
  .under {
    margin: 2px 0 0;
    font-size: 0.875rem;
    color: var(--dampad);
  }
  .kort :global(.artkort) {
    height: auto;
  }
  dl {
    margin: 0;
  }
  dl > div {
    display: grid;
    grid-template-columns: 8.25rem 1fr;
    gap: 10px;
    padding: 7px 0;
    border-bottom: 1px solid var(--sida);
  }
  dt {
    font-size: 0.875rem;
    color: var(--dampad);
  }
  dd {
    margin: 0;
    font-size: 0.95rem;
    overflow-wrap: anywhere;
  }
  dd svg,
  .sammanfattning > svg {
    flex: none;
    width: 18px;
    height: 18px;
  }
  .saknas,
  .feltext {
    display: flex;
    gap: 6px;
    align-items: center;
    color: var(--fel);
  }
  .feltext {
    margin-top: 2px;
    font-size: 0.875rem;
  }
  .sammanfattning {
    display: flex;
    gap: 8px;
    padding: 10px 12px;
    border-radius: 4px;
    background: var(--sida);
    font-size: 0.95rem;
  }
  .sammanfattning.felyta {
    background: var(--fel-yta);
  }
  .sammanfattning > svg {
    margin-top: 2px;
    color: var(--fel);
  }
  .sammanfattning p {
    margin: 0;
  }
  .sammanfattning ul {
    margin: 4px 0 0;
    padding-left: 1.1rem;
  }
  .sammanfattning a {
    color: var(--text);
  }
  .knappar {
    display: flex;
    flex-wrap: wrap;
    gap: 10px;
  }
  .utfall {
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
  .klart {
    margin: 0;
    padding: 0.6rem 0.8rem;
    border: 1px solid var(--tema);
    border-radius: 4px;
    background: var(--sida);
  }
  .klart:focus,
  .felruta:focus {
    outline: 2px solid var(--tema);
    outline-offset: 2px;
  }
  .felruta {
    white-space: pre-line;
    overflow-wrap: anywhere;
  }
  .konflikt {
    display: flex;
    flex-direction: column;
    align-items: flex-start;
    gap: 8px;
    white-space: normal;
  }
  .konflikt p {
    margin: 0;
  }
</style>
