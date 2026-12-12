<script lang="ts">
  // Den valda kartan i en ny omgång, större (Red-Omgang): rubriken, "Föregående fil" och "Nästa fil",
  // förhandsvisningen (en full COG görs först nu, med POST /api/forhandsvisning som för en karta), alla
  // uppgifter som kartan sparas med, kontrollen och fakta om filerna i en utfällbar ruta. Den
  // kontinuerliga filens fakta läses först när rutan fälls ut. "Öppna alla uppgifter för den här kartan"
  // öppnar dialogen där varje fält går att ändra för just den kartan.
  //
  // En karta med lager (flera filer från samma modell) visar sina lager i stället för klasser och
  // kontinuerlig fil, och "Lager som visas" väljer vilket lager förhandsvisningen visar. Valet följer med
  // till nästa karta när den har ett lager med samma id, så att det går att bläddra mellan arterna i samma
  // lager.
  //
  // "Filer i kartan" visar kartans filer. Verktyget föreslår vilka filer som hör ihop, men användaren väljer:
  // "Gör till egen karta" tar ut ett lager ur kartan, och "Lägg till som lager" flyttar in en annan karta i
  // omgången (med dess lager) som lager i den här.
  import type { Jobb, KatalogKolumn } from '../api';
  import { Fillage } from '../fillage.svelte';
  import { crsText, ETIKETT, klasstext, tolkaKlasser } from '../kartrad';
  import { arSannolikhet, tolkaLager, type LagerRad } from '../lager';
  import { filnyckel, type Radvy } from '../omgang';
  import type { Faktapost } from '../omgang.svelte';
  import Faktaruta from './Faktaruta.svelte';
  import Forhandsvisning from './Forhandsvisning.svelte';

  type Props = {
    vy: Radvy | null;
    /** Radens plats i tabellen (från 0) och antalet rader. */
    plats: number;
    antal: number;
    fakta: Faktapost | null;
    /** Jobbet filfakta för den klassade filen medan det pågår. */
    faktajobb: Jobb | null;
    upptagen: boolean;
    onforeg: () => void;
    onnast: () => void;
    onoppna: () => void;
    /** Läs filen igen efter ett fel: ett lagers fil, annars radens. */
    onforsok: (fil?: string) => void;
    /** Fakta om en annan fil i omgången (kartans övriga lager). */
    faktaFor?: (fil: string) => Faktapost | null;
    /** De andra kartorna i omgången som går att lägga till som lager: radens nyckel och namn. */
    andraKartor?: { nyckel: string; namn: string }[];
    onlaggTill?: (fran: string) => void;
    ondelaUt?: (fil: string) => void;
  };
  let {
    vy, plats, antal, fakta, faktajobb, upptagen, onforeg, onnast, onoppna, onforsok, faktaFor = () => null, andraKartor = [], onlaggTill, ondelaUt,
  }: Props = $props();
  let laggTill = $state('');
  const filnamn = (f: string) => filnyckel(f).split('/').pop() ?? f;
  const lagretFor = (f: string) => lager.find((l) => l.fil && filnyckel(l.fil) === filnyckel(f)) ?? null;

  const lager = $derived(vy ? (tolkaLager(vy.rad.lager) ?? []) : []);
  let valtLager = $state<string | null>(null);
  const visat = $derived<LagerRad | null>(lager.find((l) => l.id === valtLager) ?? lager[0] ?? null);
  const visatFakta = $derived(visat?.fil ? faktaFor(visat.fil) : null);
  const typtext = (l: LagerRad) =>
    l.typ === 'klassad' ? 'klassad' : arSannolikhet(l) ? 'sannolikhet' : `värden${l.enhet && l.enhet !== 'värde' ? `: ${l.enhet}` : ''}`;

  const kont = new Fillage();
  let oppen = $state(false);
  /** En kontinuerlig karta utan klassad fil: filen i tabellen är den kontinuerliga. */
  const bara = $derived(!!vy && !lager.length && !vy.rad.fil_klassad && !!vy.rad.fil_kontinuerlig);
  $effect(() => {
    const fil = oppen && !bara && !lager.length ? (vy?.rad.fil_kontinuerlig ?? null) : null;
    if (oppen) void kont.las(fil);
  });
  $effect(() => () => kont.avsluta());

  const titel = $derived(vy ? vy.rad.titel?.trim() || vy.namn : 'Vald karta');
  const klasser = $derived(vy ? tolkaKlasser(vy.rad.klasser, vy.rad.ofargade_klasser) : null);
  const KRAVDA = new Set<KatalogKolumn>(['id', 'projekt', 'kalla', 'citering', 'ar', 'licens', 'kontakt', 'sprak', 'farg']);
  const OVRIGA: KatalogKolumn[] = ['doi', 'skala_kalla', 'enhet', 'havsomrade', 'omrade', 'rodlista', 'simblasa', 'livsmiljo', 'fiskbarometern', 'kvalitet', 'farg'];

  const poster = $derived.by((): { etikett: string; varde: string | null; saknas?: boolean; lang?: string }[] => {
    if (!vy) return [];
    const r = vy.rad;
    const p = (f: KatalogKolumn, varde: string | null = r[f], etikett: string = ETIKETT[f]) => ({ etikett, varde, saknas: !varde && KRAVDA.has(f) });
    const art = r.art ? `${r.art}${r.vetenskapligt_namn ? ` (${r.vetenskapligt_namn})` : ''}${r.livsstadium ? `, ${r.livsstadium.toLocaleLowerCase('sv')}` : ''}` : null;
    const ut = [
      lager.length
        ? { etikett: 'Lager', varde: lager.map((l) => `${l.namn || l.id} (${typtext(l)})`).join('; ') }
        : { etikett: 'Fil', varde: filnyckel(r.fil_klassad ?? r.fil_kontinuerlig) },
      p('id'),
      { etikett: 'Art', varde: art },
      p('projekt'),
      p('kalla'),
      p('citering'),
      p('ar'),
      p('licens'),
      p('kontakt'),
      p('sprak', r.sprak === 'sv' ? 'Svenska' : r.sprak === 'en' ? 'Engelska' : r.sprak, 'Språk'),
      ...(lager.length
        ? []
        : !r.fil_klassad && r.fil_kontinuerlig
        ? [{ etikett: 'Karta', varde: 'Kontinuerlig (utan klasser)' }]
        : [
            { etikett: 'Klasser', varde: klasser ? klasstext(klasser) : r.klasser },
            { etikett: 'Kontinuerlig fil', varde: r.fil_kontinuerlig ? filnyckel(r.fil_kontinuerlig) : 'Ingen' },
          ]),
      { etikett: 'Koordinatsystem', varde: fakta?.fakta ? crsText(fakta.fakta.epsg, fakta.fakta.crs, false) : fakta?.fel ? 'Okänt' : 'Läser filen …' },
      // En karta med lager har färgskalan per lager.
      ...OVRIGA.filter((f) => (r[f] || KRAVDA.has(f)) && !(lager.length && f === 'farg')).map((f) => p(f)),
    ];
    return ut.filter((x) => x.varde || ('saknas' in x && x.saknas));
  });
</script>

<div class="vald">
  <div class="huvud">
    <h2 id="omgang-vald">{titel}</h2>
    <button type="button" class="knapp pil" aria-label="Föregående fil" disabled={!vy || plats <= 0} onclick={onforeg}>‹</button>
    <button type="button" class="knapp pil" aria-label="Nästa fil" disabled={!vy || plats >= antal - 1} onclick={onnast}>›</button>
  </div>
  <p class="sr" role="status">{vy ? `Karta ${plats + 1} av ${antal}: ${titel}` : ''}</p>

  {#if !vy}
    <p class="tom">Välj en karta i tabellen för att se den större med alla uppgifter. Kartan görs då för förhandsvisningen, så det kan ta en stund.</p>
  {:else if visat}
    {#if lager.length > 1}
      <label class="lagerval">
        <span>Lager som visas</span>
        <select value={visat.id} onchange={(e) => (valtLager = e.currentTarget.value)}>
          {#each lager as l (l.id)}<option value={l.id}>{l.namn || l.id}</option>{/each}
        </select>
      </label>
    {/if}
    <Forhandsvisning
      fil={visat.fil}
      roll={visat.typ === 'klassad' ? 'klassad' : 'kontinuerlig'}
      klasser={visat.klasser}
      ofargadeKlasser={visat.ofargade_klasser}
      skalaKalla={visat.skala_kalla}
      klasstabell={tolkaKlasser(visat.klasser, visat.ofargade_klasser) ?? []}
      enhet={visat.enhet}
      palett={visat.palett}
      upplosning={visatFakta?.fakta?.upplosning ?? null}
    />
  {:else}
    <Forhandsvisning
      fil={vy.rad.fil_klassad ?? vy.rad.fil_kontinuerlig}
      roll={bara ? 'kontinuerlig' : 'klassad'}
      klasser={vy.rad.klasser}
      ofargadeKlasser={vy.rad.ofargade_klasser}
      skalaKalla={vy.rad.skala_kalla}
      klasstabell={klasser ?? []}
      enhet={vy.rad.enhet}
      upplosning={fakta?.fakta?.upplosning ?? null}
    />
  {/if}
  {#if vy}
    <section class="filer" aria-labelledby="omgang-filer">
      <h3 id="omgang-filer">Filer i kartan</h3>
      <ul>
        {#each [vy.r.fil, ...vy.r.lagerfiler] as f, i (filnyckel(f))}
          {@const l = lagretFor(f)}
          <li>
            <span class="filnamn">{filnamn(f)}</span>
            {#if l}<span class="lagernamn">Lager: {l.namn || l.id}</span>{/if}
            {#if i > 0 && ondelaUt}
              <button type="button" class="lank" disabled={upptagen} aria-label="Gör {filnamn(f)} till en egen karta" onclick={() => ondelaUt(f)}>Gör till egen karta</button>
            {/if}
          </li>
        {/each}
      </ul>
      {#if andraKartor.length && onlaggTill}
        <div class="laggtill">
          <label for="omgang-laggtill">Lägg till en annan fil i omgången som lager</label>
          <div class="rad">
            <select id="omgang-laggtill" bind:value={laggTill} disabled={upptagen}>
              <option value="">Välj fil</option>
              {#each andraKartor as a (a.nyckel)}<option value={a.nyckel}>{a.namn}</option>{/each}
            </select>
            <button
              type="button"
              class="knapp"
              disabled={!laggTill || upptagen}
              onclick={() => {
                onlaggTill(laggTill);
                laggTill = '';
              }}>Lägg till som lager</button
            >
          </div>
        </div>
      {/if}
    </section>
    <dl>
      {#each poster as post (post.etikett)}
        <div>
          <dt>{post.etikett}</dt>
          {#if post.varde}
            <dd>{post.varde}</dd>
          {:else}
            <dd class="saknas">Saknas</dd>
          {/if}
        </div>
      {/each}
      <div>
        <dt>Kontroll</dt>
        <dd>
          {#if vy.bedomning.typ === 'vantar'}
            Kontrolleras …
          {:else if vy.bedomning.typ === 'klar'}
            Klar att publicera
          {:else}
            <ul class="kontroll">
              {#each vy.bedomning.fel as f, i (i)}<li class="fel"><span class="sr">{'Att rätta: '}</span>{f.text}</li>{/each}
              {#each vy.bedomning.varningar as w, i (i)}<li><span class="sr">{'Varning: '}</span>{w.text}</li>{/each}
            </ul>
          {/if}
        </dd>
      </div>
    </dl>
    <details bind:open={oppen}>
      <summary>{lager.length ? 'Om filerna' : 'Om filen'}</summary>
      {#if lager.length}
        {#each lager as l (l.id)}
          {@const f = l.fil ? faktaFor(l.fil) : null}
          <Faktaruta fakta={f?.fakta ?? null} fel={f?.fel ?? null} namn={`lagret ${l.namn || l.id}`} onforsok={() => onforsok(l.fil ?? undefined)} />
        {/each}
      {:else}
        <Faktaruta fakta={fakta?.fakta ?? null} jobb={faktajobb} fel={fakta?.fel ?? null} namn={vy.rad.fil_kontinuerlig && !bara ? 'den klassade filen' : 'filen'} {onforsok} />
        {#if vy.rad.fil_kontinuerlig && !bara}
          <Faktaruta fakta={kont.fakta} jobb={kont.korning.jobb} fel={kont.fel} namn="den kontinuerliga filen" onforsok={() => void kont.forsok()} />
        {/if}
      {/if}
    </details>
    <div>
      <button type="button" class="lank" id="omgang-alla" disabled={upptagen} onclick={onoppna}>Öppna alla uppgifter för den här kartan</button>
    </div>
  {/if}
</div>

<style>
  .vald {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }
  .huvud {
    display: flex;
    align-items: center;
    gap: 8px;
  }
  h2 {
    flex: 1;
    margin: 0;
    font-size: 1.125rem;
    font-weight: 500;
    overflow-wrap: anywhere;
  }
  .pil {
    padding: 0 10px;
    font-size: 1.25rem;
  }
  .lagerval {
    display: flex;
    align-items: center;
    gap: 8px;
    font-size: 0.875rem;
    color: var(--dampad);
  }
  .lagerval select {
    flex: 1;
    min-width: 0;
    min-height: 36px;
    padding: 5px 10px;
    border: 1px solid var(--kant);
    border-radius: 4px;
    background: var(--yta);
    color: var(--text);
    font: inherit;
    font-size: 0.95rem;
  }
  .filer h3 {
    margin: 0 0 6px;
    font-size: 0.95rem;
    font-weight: 500;
  }
  .filer ul {
    margin: 0;
    padding: 0;
    list-style: none;
  }
  .filer li {
    display: flex;
    flex-wrap: wrap;
    align-items: baseline;
    gap: 4px 10px;
    padding: 5px 0;
    border-bottom: 1px solid var(--sida);
    font-size: 0.875rem;
  }
  .filnamn {
    overflow-wrap: anywhere;
  }
  .lagernamn {
    color: var(--dampad);
  }
  .filer li .lank {
    margin-left: auto;
  }
  .laggtill {
    display: flex;
    flex-direction: column;
    gap: 4px;
    margin-top: 10px;
    font-size: 0.875rem;
  }
  .laggtill .rad {
    display: flex;
    gap: 8px;
  }
  .laggtill select {
    flex: 1;
    min-width: 0;
    min-height: 36px;
    padding: 5px 10px;
    border: 1px solid var(--kant);
    border-radius: 4px;
    background: var(--yta);
    color: var(--text);
    font: inherit;
  }
  .tom {
    margin: 0;
    color: var(--dampad);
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
  .saknas,
  .fel {
    color: var(--fel);
  }
  .kontroll {
    margin: 0;
    padding-left: 1.1rem;
  }
  details {
    padding-top: 10px;
    border-top: 1px solid var(--kortkant);
  }
  summary {
    cursor: pointer;
    color: var(--tema);
    font-weight: 500;
  }
  details[open] summary {
    margin-bottom: 10px;
  }
  .lank {
    padding: 0;
    border: 0;
    background: none;
    color: var(--tema);
    font: inherit;
    text-decoration: underline;
    cursor: pointer;
  }
  .lank:hover:not(:disabled) {
    color: var(--tema-mork);
  }
  .lank:disabled {
    color: var(--dampad);
    cursor: not-allowed;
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
