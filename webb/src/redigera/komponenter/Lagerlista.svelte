<script lang="ts">
  // Kartans lager (kolumnen lager): en lista med ett kort per lager i den ordning de visas på webbplatsen,
  // och under den det valda lagret: förhandsvisning, fakta och lagrets uppgifter (namn på svenska och
  // engelska, typ, färgskala, klasser eller värden). Listan ändrar inget själv: varje ändring går till
  // `onandra` med hela listan, som vyn skriver i raden.
  //
  // - Lägg till lager öppnar filfönstret; varje vald fil blir ett lager. Namnet föreslås ur den del av
  //   filnamnet som skiljer filen från kartans andra filer, och användaren byter det. Typen avgörs när
  //   filen är läst: heltal 0–254 blir klasser (med klassnamn ur filens värden och andra kartor), andra
  //   värden kontinuerliga, och de är sannolikheter bara när de ligger mellan 0 och 1.
  // - Varje fil läses en gång (Fillage per fil), så att växla mellan lagren går fort.
  // - Lagrets id (filnamnet på webbplatsen och i länkar) skapas ur namnet när lagret läggs till och ändras
  //   inte när namnet ändras, så att länkar till ett publicerat lager fortsätter att fungera.
  import { onDestroy, tick, untrack } from 'svelte';
  import { SvelteMap } from 'svelte/reactivity';
  import { kontinuerligaSteg, legendfarger, palett as tillPalett } from '../../karta/stil';
  import type { KartFil, Klass } from '../../lib/katalog';
  import type { Kontroll, Rad } from '../api';
  import { Fillage } from '../fillage.svelte';
  import { foreslaKlasser, medVarden, skrivKlasser, storlek, tolkaKlasser } from '../kartrad';
  import {
    arSannolikhet,
    lagerNamnUrFil,
    nyttLagerId,
    PALETTVAL,
    tomtLager,
    typUrFakta,
    type LagerRad,
  } from '../lager';
  import Faktaruta from './Faktaruta.svelte';
  import Filval from './Filval.svelte';
  import Forhandsvisning from './Forhandsvisning.svelte';

  type Props = {
    lager: LagerRad[];
    /** Fel om lagren (från kontrollen), som visas över listan. */
    fel: string[];
    /** Andra kartor, för förslag på klassernas namn. */
    andra: Rad[];
    /** De publicerade lagren per id (aktuell version) med samma källfil som i katalogen. */
    publicerade?: Map<string, { kf: KartFil; upplosning: number; min?: number; max?: number }>;
    /** Uppgifterna är låsta (kartan sparas eller publiceras). */
    last?: boolean;
    /** Öppna filfönstret för ett nytt lager direkt (när en karta precis har fått lager). */
    laggTillDirekt?: boolean;
    /** Mappen som filfönstret börjar i. */
    startmapp?: string;
    onandra: (lager: LagerRad[]) => void;
  };
  let { lager, fel, andra, publicerade = new Map(), last = false, laggTillDirekt = false, startmapp = '', onandra }: Props = $props();

  let valt = $state(0);
  const index = $derived(Math.min(valt, Math.max(lager.length - 1, 0)));
  const vald = $derived<LagerRad | null>(lager[index] ?? null);
  const id = $props.id();

  // ---- Filerna ---------------------------------------------------------------------------------------
  const nyckel = (fil: string) => fil.normalize('NFC');
  const filer = new SvelteMap<string, Fillage>();
  onDestroy(() => {
    for (const f of filer.values()) f.avsluta();
  });
  const fillage = (fil: string | null) => (fil ? filer.get(nyckel(fil)) ?? null : null);

  // Typ, enhet och klasser för lager vars typ inte är bestämd, när filen har lästs.
  function bestam(fil: string) {
    const fakta = fillage(fil)?.fakta;
    const typ = typUrFakta(fakta);
    if (!typ) return;
    let andrad = false;
    const nya = lager.map((l) => {
      if (l.typ || !l.fil || nyckel(l.fil) !== nyckel(fil)) return l;
      andrad = true;
      const ny = { ...l, ...typ };
      if (typ.typ === 'klassad' && fakta?.varden?.length && !l.klasser) {
        const t = skrivKlasser(foreslaKlasser(fakta.varden, [], andra));
        ny.klasser = t.klasser;
        ny.ofargade_klasser = t.ofargade;
      }
      return ny;
    });
    if (andrad) onandra(nya);
  }

  $effect(() => {
    const allaFiler = lager.map((l) => l.fil).filter((f): f is string => !!f);
    untrack(() => {
      for (const fil of allaFiler) {
        if (filer.has(nyckel(fil))) {
          if (filer.get(nyckel(fil))!.klar) bestam(fil);
          continue;
        }
        const fl = new Fillage();
        filer.set(nyckel(fil), fl);
        void fl.las(fil, () => bestam(fil));
      }
    });
  });

  // ---- Ändringar -------------------------------------------------------------------------------------
  function andraLager(i: number, del: Partial<LagerRad>) {
    onandra(lager.map((l, j) => (j === i ? { ...l, ...del } : l)));
  }
  async function flytta(i: number, steg: -1 | 1) {
    const j = i + steg;
    if (j < 0 || j >= lager.length) return;
    const nya = [...lager];
    [nya[i], nya[j]] = [nya[j], nya[i]];
    onandra(nya);
    if (valt === i) valt = j;
    else if (valt === j) valt = i;
    await tick();
    // Fokus följer med knappen, om den finns kvar i samma riktning.
    document.getElementById(`${id}-${steg < 0 ? 'upp' : 'ned'}-${j}`)?.focus();
  }
  async function taBort(i: number) {
    onandra(lager.filter((_, j) => j !== i));
    if (valt >= i && valt > 0) valt -= 1;
    await tick();
    document.getElementById(`${id}-lagg-till`)?.focus();
  }

  let filval = $state<{ ersatt: number | null } | null>(untrack(() => (laggTillDirekt ? { ersatt: null } : null)));
  function valjFiler(valda: string[]) {
    const ersatt = filval?.ersatt ?? null;
    if (ersatt !== null) {
      const fil = valda[0];
      if (fil) andraLager(ersatt, { fil, typ: null, enhet: null, klasser: null, ofargade_klasser: null, skala_kalla: null });
      return;
    }
    const alla = [...lager.map((l) => l.fil).filter((f): f is string => !!f), ...valda];
    const nya = [...lager];
    for (const fil of valda) {
      const namn = lagerNamnUrFil(fil, alla);
      nya.push(tomtLager({ id: nyttLagerId(namn, nya.map((l) => l.id)), namn, namn_en: namn, fil }));
    }
    onandra(nya);
    valt = lager.length;
  }
  async function stangFilval() {
    const ersatt = filval?.ersatt ?? null;
    filval = null;
    await tick();
    document.getElementById(ersatt === null ? `${id}-lagg-till` : `${id}-byt-fil`)?.focus();
  }

  // ---- Det valda lagret ------------------------------------------------------------------------------
  const filnamn = (fil: string | null) => (fil ? fil.split('/').pop()!.normalize('NFC') : 'Ingen fil');
  const typtext = (l: LagerRad) =>
    !l.typ ? 'Läser filen …' : l.typ === 'klassad' ? 'Klassad' : arSannolikhet(l) ? 'Sannolikhet' : `Värden${l.enhet && l.enhet !== 'värde' ? `: ${l.enhet}` : ''}`;
  const faktaValt = $derived(fillage(vald?.fil ?? null));
  // Klasserna med filens värden, så att ett värde utan klass får en rad att skriva namnet i.
  const klasstabell = $derived.by((): Klass[] | null => {
    if (!vald || vald.typ !== 'klassad') return null;
    const k = tolkaKlasser(vald.klasser, vald.ofargade_klasser);
    return k ? medVarden(k, faktaValt?.fakta?.varden ?? []) : null;
  });
  function andraKlass(i: number, del: Partial<Klass>) {
    if (!klasstabell) return;
    const t = skrivKlasser(klasstabell.map((k, j) => (j === i ? { ...k, ...del } : k)));
    andraLager(index, { klasser: t.klasser, ofargade_klasser: t.ofargade });
  }
  const farger = $derived(
    new Map((klasstabell ? legendfarger(klasstabell, tillPalett(vald?.palett)) : []).map(({ klass, rgb }) => [klass.varde, rgb])),
  );
  const klasskontroll = $derived.by((): Kontroll[] => {
    const varden = faktaValt?.fakta?.varden;
    if (!varden?.length || !klasstabell) return [];
    const saknas = varden.filter((v) => !klasstabell!.some((k) => k.varde === v && k.namn.trim()));
    if (!saknas.length) return [{ typ: 'ok', text: 'Alla värden finns bland klasserna' }];
    return [{ typ: 'fel', text: `${saknas.length === 1 ? 'Värdet' : 'Värdena'} ${saknas.join(', ')} saknar betydelse i klasserna` }];
  });
  const svep = (p: string | null) => `linear-gradient(to right, ${kontinuerligaSteg(tillPalett(p)).join(', ')})`;
  const utanOriginal = $derived(!!vald?.id && faktaValt?.fakta?.finns === false && publicerade.has(vald.id));
</script>

<div class="lagerlista" id="falt-lager" tabindex="-1">
  {#if fel.length}
    <div class="felruta" role="alert">
      {#each fel as f (f)}<p>{f}</p>{/each}
    </div>
  {/if}
  <fieldset class="lista" disabled={last}>
    <legend>Lager <span class="antal">({lager.length})</span></legend>
    <p class="hjalp">Lagren visas på webbplatsen i den här ordningen; det första visas när kartan öppnas.</p>
    <ol>
      {#each lager as l, i (l.id ?? i)}
        <li class:vald={i === index}>
          <label class="valj">
            <input type="radio" name="{id}-visa" checked={i === index} onchange={() => (valt = i)} />
            <span class="namn">{l.namn || 'Namnlöst lager'}</span>
            <span class="typ">{typtext(l)}</span>
            <span class="fil">{filnamn(l.fil)}</span>
          </label>
          <span class="svep" aria-hidden="true" style:background={svep(l.palett)}></span>
          <div class="knappar">
            <button type="button" class="ikon" id="{id}-upp-{i}" aria-label="Flytta upp {l.namn ?? ''}" disabled={i === 0} onclick={() => flytta(i, -1)}>↑</button>
            <button type="button" class="ikon" id="{id}-ned-{i}" aria-label="Flytta ned {l.namn ?? ''}" disabled={i === lager.length - 1} onclick={() => flytta(i, 1)}>↓</button>
            <button type="button" class="ikon" aria-label="Ta bort {l.namn ?? 'lagret'}" onclick={() => taBort(i)}>✕</button>
          </div>
        </li>
      {/each}
    </ol>
    <button type="button" class="knapp" class:primar={!lager.length} id="{id}-lagg-till" onclick={() => (filval = { ersatt: null })}>Lägg till lager</button>
  </fieldset>

  {#if vald}
    <Forhandsvisning
      fil={vald.fil}
      roll={vald.typ === 'kontinuerlig' ? 'kontinuerlig' : 'klassad'}
      klasser={vald.klasser}
      ofargadeKlasser={vald.ofargade_klasser}
      skalaKalla={vald.skala_kalla}
      klasstabell={klasstabell ?? []}
      enhet={vald.enhet}
      upplosning={faktaValt?.fakta?.upplosning ?? null}
      redo={!!vald.typ && (vald.typ !== 'klassad' || !!vald.klasser || !!faktaValt?.klar)}
      publicerad={vald.id ? (publicerade.get(vald.id) ?? null) : null}
      palett={vald.palett}
    />
    {#if faktaValt && !utanOriginal}
      <Faktaruta
        fakta={faktaValt.fakta}
        jobb={faktaValt.korning.jobb}
        fel={faktaValt.fel}
        namn="lagrets fil"
        extra={klasskontroll}
        onforsok={() => vald?.fil && void faktaValt.forsok(() => bestam(vald!.fil!))}
      />
    {/if}

    <fieldset class="uppgifter" disabled={last}>
      <legend>Lagret {vald.namn || ''}</legend>
      <div class="rutnat">
        <div class="falt">
          <label for="{id}-namn">Namn</label>
          <input id="{id}-namn" type="text" value={vald.namn ?? ''} oninput={(e) => andraLager(index, { namn: e.currentTarget.value || null })} />
        </div>
        <div class="falt">
          <label for="{id}-namn-en">Namn på engelska</label>
          <input id="{id}-namn-en" type="text" lang="en" value={vald.namn_en ?? ''} oninput={(e) => andraLager(index, { namn_en: e.currentTarget.value || null })} />
        </div>
        <div class="falt bred">
          <span class="etikett" id="{id}-fil-etikett">Fil</span>
          <div class="filrad">
            <span class="sokvag" aria-labelledby="{id}-fil-etikett">{vald.fil?.normalize('NFC') ?? 'Ingen fil'}{#if faktaValt?.fakta && faktaValt.fakta.finns !== false}, {storlek(faktaValt.fakta.bytes)}{/if}</span>
            <button type="button" class="knapp" id="{id}-byt-fil" onclick={() => (filval = { ersatt: index })}>Byt fil</button>
          </div>
        </div>
        <div class="falt">
          <label for="{id}-typ">Typ</label>
          <select
            id="{id}-typ"
            value={vald.typ ?? ''}
            onchange={(e) => andraLager(index, { typ: e.currentTarget.value || null })}
          >
            {#if !vald.typ}<option value="">Avgörs när filen är läst</option>{/if}
            <option value="klassad">Klassad (klasser)</option>
            <option value="kontinuerlig">Kontinuerlig (värden)</option>
          </select>
        </div>
        <div class="falt">
          <label for="{id}-palett">Färgskala</label>
          <div class="palettrad">
            <select id="{id}-palett" value={tillPalett(vald.palett)} onchange={(e) => andraLager(index, { palett: e.currentTarget.value })}>
              {#each PALETTVAL as [v, t] (v)}<option value={v}>{t}</option>{/each}
            </select>
            <span class="svep stor" aria-hidden="true" style:background={svep(vald.palett)}></span>
          </div>
        </div>
        {#if vald.typ === 'kontinuerlig'}
          <div class="falt">
            <label for="{id}-varden">Värden</label>
            <select
              id="{id}-varden"
              value={arSannolikhet(vald) ? 'sannolikhet' : 'andra'}
              onchange={(e) => andraLager(index, e.currentTarget.value === 'sannolikhet' ? { enhet: null } : { enhet: 'värde', skala_kalla: null })}
            >
              <option value="sannolikhet">Sannolikhet</option>
              <option value="andra">Andra värden</option>
            </select>
          </div>
          {#if arSannolikhet(vald)}
            <div class="falt">
              <label for="{id}-skala">Skala i källfilen</label>
              <select id="{id}-skala" value={vald.skala_kalla ?? ''} onchange={(e) => andraLager(index, { skala_kalla: e.currentTarget.value || null })}>
                <option value="">Avgörs av värdena</option>
                <option value="1">0–1 (sannolikhet)</option>
                <option value="1000">0–1000 (sannolikhet × 1000)</option>
              </select>
            </div>
          {:else}
            <div class="falt">
              <label for="{id}-enhet">Vad värdena är</label>
              <input
                id="{id}-enhet"
                type="text"
                value={vald.enhet === 'värde' ? '' : (vald.enhet ?? '')}
                placeholder="Till exempel standardavvikelse"
                aria-describedby="{id}-enhet-hjalp"
                oninput={(e) => andraLager(index, { enhet: e.currentTarget.value.trim() || 'värde' })}
              />
              <span class="hjalp" id="{id}-enhet-hjalp">Till exempel osäkerhet. Står i teckenförklaringen; färgerna går från lagrets lägsta till högsta värde.</span>
            </div>
          {/if}
        {/if}
      </div>

      {#if vald.typ === 'klassad'}
        {#if klasstabell}
          <p class="hjalp">Skriv vad varje värde betyder. Värden utan färg syns inte i kartan.</p>
          <table>
            <thead>
              <tr><th scope="col">Värde</th><th scope="col">Färg</th><th scope="col">Betydelse</th><th scope="col">Utan färg</th></tr>
            </thead>
            <tbody>
              {#each klasstabell as k, i (k.varde)}
                <tr>
                  <td>{k.varde}</td>
                  <td>
                    {#if farger.has(k.varde)}
                      <span class="farg" aria-hidden="true" style:background={farger.get(k.varde)}></span>
                    {:else}
                      <span class="farg ingen" role="img" aria-label="ingen färg"></span>
                    {/if}
                  </td>
                  <td>
                    <input
                      type="text"
                      aria-label="Betydelse för värdet {k.varde}"
                      aria-invalid={k.namn.trim() ? undefined : 'true'}
                      value={k.namn}
                      oninput={(e) => andraKlass(i, { namn: e.currentTarget.value })}
                    />
                  </td>
                  <td>
                    <input type="checkbox" aria-label="Värdet {k.varde} utan färg" checked={!k.farg} onchange={(e) => andraKlass(i, { farg: !e.currentTarget.checked })} />
                  </td>
                </tr>
              {/each}
            </tbody>
          </table>
        {:else}
          <p class="felruta">Lagrets klasser går inte att tolka ({vald.klasser}). Byt fil eller skriv om klasserna i Excel.</p>
        {/if}
      {/if}
    </fieldset>
  {/if}
</div>

{#if filval}
  <Filval
    rubrik={filval.ersatt === null ? 'Välj filerna för de nya lagren' : 'Välj lagrets fil'}
    start={startmapp}
    flera={filval.ersatt === null}
    onvalj={valjFiler}
    onstang={stangFilval}
  />
{/if}

<style>
  .lagerlista {
    display: flex;
    flex-direction: column;
    gap: 12px;
    outline: none;
  }
  .felruta p {
    margin: 0;
  }
  fieldset {
    min-width: 0;
    margin: 0;
    padding: 0;
    border: 0;
  }
  legend {
    padding: 0;
    font-size: 1.0625rem;
    font-weight: 500;
  }
  .antal {
    color: var(--dampad);
    font-weight: 400;
  }
  .hjalp {
    margin: 4px 0 8px;
    font-size: 0.8125rem;
    color: var(--dampad);
  }
  ol {
    display: flex;
    flex-direction: column;
    gap: 6px;
    margin: 0 0 10px;
    padding: 0;
    list-style: none;
  }
  li {
    display: grid;
    grid-template-columns: minmax(0, 1fr) auto;
    grid-template-areas: 'valj knappar' 'svep svep';
    gap: 4px 8px;
    padding: 8px 10px;
    border: 1px solid var(--kortkant);
    border-radius: 4px;
    background: var(--yta);
  }
  li.vald {
    border: 2px solid var(--tema);
    padding: 7px 9px;
  }
  .valj {
    grid-area: valj;
    display: grid;
    grid-template-columns: auto minmax(0, 1fr);
    gap: 0 8px;
    align-items: baseline;
    cursor: pointer;
  }
  .valj input {
    grid-row: span 3;
    accent-color: var(--tema);
  }
  .namn {
    font-weight: 500;
  }
  .typ,
  .fil {
    font-size: 0.85rem;
    color: var(--dampad);
    overflow-wrap: anywhere;
  }
  .svep {
    grid-area: svep;
    display: block;
    height: 6px;
    border-radius: 3px;
  }
  .svep.stor {
    flex: none;
    width: 64px;
    height: 14px;
  }
  .knappar {
    grid-area: knappar;
    display: flex;
    gap: 4px;
    align-items: flex-start;
  }
  .ikon {
    min-width: 32px;
    min-height: 32px;
    border: 1px solid var(--kant);
    border-radius: 4px;
    background: var(--yta);
    color: var(--tema);
    cursor: pointer;
  }
  .ikon:disabled {
    color: var(--kant);
    cursor: not-allowed;
  }
  .uppgifter {
    padding-top: 12px;
    border-top: 1px solid var(--kortkant);
  }
  .rutnat {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 12px 14px;
    margin-top: 8px;
  }
  .bred {
    grid-column: 1 / -1;
  }
  label,
  .etikett {
    font-size: 0.875rem;
    color: var(--dampad);
  }
  select,
  input[type='text'] {
    box-sizing: border-box;
    width: 100%;
    min-height: 38px;
    padding: 6px 10px;
    border: 1px solid var(--kant);
    border-radius: 4px;
    background: var(--yta);
    color: var(--text);
    font: inherit;
    font-size: 0.95rem;
  }
  [aria-invalid='true'] {
    border: 2px solid var(--fel);
  }
  .palettrad,
  .filrad {
    display: flex;
    align-items: center;
    gap: 8px;
  }
  .sokvag {
    flex: 1;
    min-width: 0;
    font-size: 0.875rem;
    overflow-wrap: anywhere;
  }
  table {
    width: 100%;
    border-collapse: collapse;
    font-size: 0.95rem;
  }
  th {
    text-align: left;
    font-size: 0.8125rem;
    font-weight: 500;
    color: var(--dampad);
    padding: 4px 6px;
  }
  td {
    padding: 4px 6px;
    border-top: 1px solid var(--kortkant);
  }
  .farg {
    display: inline-block;
    width: 18px;
    height: 18px;
    border-radius: 3px;
    vertical-align: middle;
  }
  .farg.ingen {
    border: 1px dashed var(--kant);
  }
</style>
