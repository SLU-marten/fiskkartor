<script lang="ts">
  // Katalogens fält i grupper (Red-NyKarta): Kartan, Art, Källa och licens, Filer och värden (den
  // kontinuerliga filen, skala och enhet), Klasser och en hopfälld "Fler uppgifter". Formuläret ändrar
  // inget själv: varje ändring går till `onandra`, så att vyn kan ta bort förslagsmärket och låta id:t
  // följa titeln. Ett fält med förslag har märket "Förslag" (och varifrån det kommer, för
  // skärmläsare) i sin beskrivning. Fel visas vid fälten, med aria-invalid och aria-describedby.
  // Fälten har id "<prefix>-<kolumn>", så att översiktens fellänkar kan flytta fokus dit.
  // `endast` visar bara vissa fält (de gemensamma uppgifterna i en ny omgång). `kandidater` är filer med
  // samma namn som den klassade i andra mappar; var och en går att välja som kontinuerlig fil. Fält i
  // `excel` är ifyllda från en uppladdad tabell och märks "Från Excel". `utanFiler` döljer filerna och
  // klasserna: en karta med lager har dem per lager (Lagerlista).
  import Artikon from '../../komponenter/Artikon.svelte';
  import { arEgen, fargskala, klassHex } from '../../karta/stil';
  import type { Klass } from '../../lib/katalog';
  import type { KatalogKolumn, Rad } from '../api';
  import { samma } from '../fillage.svelte';
  import { ETIKETT, uppraknat } from '../kartrad';
  import { efterKlassbyte, medKlassfarg } from '../lager';
  import Fargskalaval from './Fargskalaval.svelte';
  import Klassfarg from './Klassfarg.svelte';

  type Props = {
    rad: Rad;
    /** Om kartan ska synas på webbplatsen när den publiceras. */
    visas: 'ja' | 'nej';
    /** Fel per fält ("citering", "klasser", "klass-5" …). */
    fel: Map<string, string[]>;
    /** Fält med förslag, och varifrån förslaget kommer ("ur filnamnet", "från andra kartor"). */
    forslag: Map<KatalogKolumn, string>;
    /** Fält som är ifyllda från en Exceltabell. */
    excel?: ReadonlySet<KatalogKolumn>;
    /** Texten över klasstabellen. */
    klasshjalp?: string;
    /** Id:t går inte att ändra (kartan är publicerad). */
    idLast?: boolean;
    projekt?: string[];
    licenser?: string[];
    /** Text under Art, till exempel "Finns i 4 kartor. Silhuett finns." */
    artinfo?: string | null;
    /** En art med silhuett som Art bara skiljer sig från med å, ä, ö ("Siklöja" för "Sikloja"). */
    artforslag?: string | null;
    /** Klasstabellen, eller null när katalogens klasstext inte går att tolka. */
    klasser: Klass[] | null;
    /**
     * Värdena i filen eller filerna, när de är lästa. En klass för ett värde som inte finns där (till
     * exempel 5 och 10, som en tom klasstext betyder) går då att ta bort.
     */
    filvarden?: number[] | null;
    /** "filen" eller "filerna", i texten vid en klass som går att ta bort. */
    filord?: string;
    /** Kontinuerliga filer med samma namn som den klassade (POST /api/forslag). */
    kandidater?: string[];
    endast?: readonly KatalogKolumn[];
    /** Kartan har lager: filerna och klasserna ändras per lager, inte här. */
    utanFiler?: boolean;
    prefix?: string;
    onandra: (falt: KatalogKolumn, varde: string | null) => void;
    onvisas: (v: 'ja' | 'nej') => void;
    onklasser?: (k: Klass[]) => void;
    onvaljKontinuerlig?: () => void;
    ontaBortKontinuerlig?: () => void;
  };
  let {
    rad,
    visas,
    fel,
    forslag,
    excel,
    klasshjalp = 'Värdena är hämtade ur filen. Skriv vad varje värde betyder.',
    idLast = false,
    projekt = [],
    licenser = [],
    artinfo = null,
    artforslag = null,
    klasser,
    filvarden = null,
    filord = 'filen',
    kandidater = [],
    endast,
    utanFiler = false,
    prefix = 'falt',
    onandra,
    onvisas,
    onklasser,
    onvaljKontinuerlig,
    ontaBortKontinuerlig,
  }: Props = $props();

  // Med lager har varje lager sin färgskala, så kartans färgskala (för kartor utan lager) visas inte heller.
  const LAGERFALT: readonly KatalogKolumn[] = ['fil_klassad', 'fil_kontinuerlig', 'skala_kalla', 'enhet', 'klasser', 'ofargade_klasser', 'lager', 'farg'];
  const visa = (f: KatalogKolumn) => (!endast || endast.includes(f)) && !(utanFiler && LAGERFALT.includes(f));
  const nagon = (...f: KatalogKolumn[]) => f.some(visa);
  const fid = (f: string) => `${prefix}-${f}`;
  const felFor = (f: string) => fel.get(f) ?? [];
  const besk = (f: string, hjalp = false) =>
    [
      hjalp ? `${fid(f)}-hjalp` : null,
      forslag.has(f as KatalogKolumn) ? `${fid(f)}-forslag` : excel?.has(f as KatalogKolumn) ? `${fid(f)}-excel` : null,
      felFor(f).length ? `${fid(f)}-fel` : null,
    ]
      .filter(Boolean)
      .join(' ') || undefined;
  const ogiltig = (f: string) => (felFor(f).length ? 'true' : undefined);
  const satt = (f: KatalogKolumn, v: string) => onandra(f, v === '' ? null : v);
  const unika = (lista: (string | null)[]) => [...new Set(lista.filter((v): v is string => !!v))];

  const LIVSSTADIER = ['Lek', 'Uppväxt', 'Vuxen'];
  const LICENSER = ['CC BY 4.0', 'CC0 1.0'];
  const SPRAK: [string, string][] = [
    ['sv', 'Svenska'],
    ['en', 'Engelska'],
  ];
  const SKALOR: [string, string][] = [
    ['1', '0–1 (sannolikhet)'],
    ['1000', '0–1000 (sannolikhet × 1000)'],
  ];
  // Namnen i sammanfattningen av "Fler uppgifter".
  const FLERNAMN: Partial<Record<KatalogKolumn, string>> = {
    havsomrade: 'havsområde',
    omrade: 'område',
    rodlista: 'rödlista',
    simblasa: 'simblåsa',
    livsmiljo: 'livsmiljö',
    farg: 'färgskala',
    fiskbarometern: 'fiskbarometern',
    kvalitet: 'beskrivning',
  };
  const FLER: { f: KatalogKolumn; flerrad?: boolean }[] = [
    { f: 'havsomrade' },
    { f: 'omrade' },
    { f: 'rodlista' },
    { f: 'simblasa' },
    { f: 'livsmiljo' },
    { f: 'farg' },
    { f: 'fiskbarometern', flerrad: true },
    { f: 'kvalitet', flerrad: true },
  ];

  let nyttProjekt = $state(false);
  const projektval = $derived(unika([...projekt, nyttProjekt ? null : rad.projekt]));
  function valjProjekt(v: string) {
    if (v === '__nytt') {
      nyttProjekt = true;
      onandra('projekt', null);
      queueMicrotask(() => document.getElementById(fid('projekt-nytt'))?.focus());
    } else {
      nyttProjekt = false;
      satt('projekt', v);
    }
  }

  const kandidattext = $derived.by(() => {
    const antal = kandidater.length === 1 ? 'En fil har samma namn.' : `${kandidater.length} filer har samma namn.`;
    const vald = rad.fil_kontinuerlig;
    if (!vald) return `${antal} Ingen är vald.`;
    if (forslag.has('fil_kontinuerlig')) return `${antal} Den första är ifylld som förslag.`;
    return kandidater.some((k) => samma(k, vald)) ? `${antal} Du har valt en av dem.` : `${antal} Du har valt en annan fil.`;
  });

  const farger = $derived(klasser ? klassHex(klasser, fargskala(rad.farg)) : new Map<number, string>());
  // Klasserna som färgskalan väljs för: en karta med klassad fil (eller de gemensamma klasserna i en omgång)
  // väljer egna färger per klass i tabellen, en karta med bara en kontinuerlig fil färgerna längs skalan.
  const fargklasser = $derived(klasser && visa('klasser') && (endast || rad.fil_klassad) ? klasser : null);
  const kanTasBort = (k: Klass) => !!filvarden?.length && !filvarden.includes(k.varde);
  // Nya klasser; en egen färgskala följer med så att varje klass behåller sin färg.
  function nyaKlasser(nya: Klass[]) {
    const fore = klasser;
    onklasser?.(nya);
    if (fore && arEgen(rad.farg)) onandra('farg', efterKlassbyte(fore, nya, rad.farg));
  }
  function taBortKlass(i: number) {
    if (!klasser) return;
    nyaKlasser(klasser.filter((_, j) => j !== i));
  }
  function andraKlass(i: number, del: Partial<Klass>) {
    if (!klasser) return;
    nyaKlasser(klasser.map((k, j) => (j === i ? { ...k, ...del } : k)));
  }
</script>

{#snippet etikett(f: KatalogKolumn, text = ETIKETT[f])}
  <div class="etikettrad">
    <label for={fid(f)}>{text}</label>
    {#if forslag.has(f)}
      <span class="forslag" id="{fid(f)}-forslag">Förslag<span class="sr"> {forslag.get(f)}</span></span>
    {:else if excel?.has(f)}
      <span class="forslag" id="{fid(f)}-excel">Från Excel</span>
    {/if}
  </div>
{/snippet}

{#snippet felrad(f: string)}
  {#if felFor(f).length}
    <span class="feltext" id="{fid(f)}-fel"
      ><svg aria-hidden="true" viewBox="0 0 24 24"
        ><circle cx="12" cy="12" r="9" stroke="currentColor" stroke-width="2" fill="none" /><path d="M12 7v6 M12 16.5v.5" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" /></svg
      >{felFor(f).join(' ')}</span
    >
  {/if}
{/snippet}

{#snippet text(f: KatalogKolumn, o: { hjalp?: string; platshallare?: string; las?: boolean; flerrad?: boolean; lang?: string } = {})}
  {#if visa(f)}
    <div class="falt" class:bred={o.flerrad}>
      {@render etikett(f)}
      {#if o.flerrad}
        <textarea
          id={fid(f)}
          rows="3"
          value={rad[f] ?? ''}
          aria-invalid={ogiltig(f)}
          aria-describedby={besk(f, !!o.hjalp)}
          oninput={(e) => satt(f, e.currentTarget.value)}
        ></textarea>
      {:else}
        <input
          id={fid(f)}
          type="text"
          value={rad[f] ?? ''}
          readonly={o.las}
          placeholder={o.platshallare}
          lang={o.lang}
          aria-invalid={ogiltig(f)}
          aria-describedby={besk(f, !!o.hjalp)}
          oninput={(e) => satt(f, e.currentTarget.value)}
        />
      {/if}
      {#if o.hjalp}<span class="hjalp" id="{fid(f)}-hjalp">{o.hjalp}</span>{/if}
      {@render felrad(f)}
    </div>
  {/if}
{/snippet}

{#snippet val(f: KatalogKolumn, alternativ: [string, string][], tomt?: string)}
  {#if visa(f)}
    {@const finns = alternativ.some(([v]) => v === (rad[f] ?? ''))}
    <div class="falt">
      {@render etikett(f)}
      <select id={fid(f)} value={rad[f] ?? ''} aria-invalid={ogiltig(f)} aria-describedby={besk(f)} onchange={(e) => satt(f, e.currentTarget.value)}>
        {#if tomt !== undefined || !rad[f]}<option value="">{tomt ?? 'Välj'}</option>{/if}
        {#if rad[f] && !finns}<option value={rad[f]}>{rad[f]}</option>{/if}
        {#each alternativ as [v, t] (v)}<option value={v}>{t}</option>{/each}
      </select>
      {@render felrad(f)}
    </div>
  {/if}
{/snippet}

<div class="formular">
  {#if nagon('titel', 'id', 'visas', 'sprak')}
    <fieldset>
      <legend>Kartan</legend>
      <div class="rutnat">
        {@render text('titel')}
        {@render text('id', {
          las: idLast,
          hjalp: idLast ? 'Kartans adress. Kartan är publicerad, så adressen kan inte ändras.' : 'Kartans adress. Kan inte ändras efter publicering.',
        })}
        {#if visa('visas')}
          <div class="falt">
            <div class="etikettrad"><label for={fid('visas')}>{ETIKETT.visas}</label></div>
            <select id={fid('visas')} value={visas} aria-describedby={besk('visas')} aria-invalid={ogiltig('visas')} onchange={(e) => onvisas(e.currentTarget.value as 'ja' | 'nej')}>
              <option value="ja">Ja</option>
              <option value="nej">Nej</option>
            </select>
            {@render felrad('visas')}
          </div>
        {/if}
        {@render val('sprak', SPRAK)}
      </div>
    </fieldset>
  {/if}

  {#if nagon('art', 'vetenskapligt_namn', 'livsstadium')}
    <fieldset>
      <legend>Art</legend>
      <div class="rutnat">
        {#if visa('art')}
          <div class="falt">
            {@render etikett('art')}
            <div class="medikon">
              <input
                id={fid('art')}
                type="text"
                value={rad.art ?? ''}
                aria-invalid={ogiltig('art')}
                aria-describedby={besk('art', !!artinfo)}
                oninput={(e) => satt('art', e.currentTarget.value)}
              />
              <Artikon art={rad.art} livsstadium={rad.livsstadium} kompakt />
            </div>
            {#if artinfo}<span class="hjalp" id="{fid('art')}-hjalp">{artinfo}</span>{/if}
            {#if artforslag}
              <button type="button" class="knapp artforslag" id="{fid('art')}-forslag" onclick={() => satt('art', artforslag)}>
                Byt till {artforslag}
              </button>
            {/if}
            {@render felrad('art')}
          </div>
        {/if}
        {@render text('vetenskapligt_namn', { lang: 'la' })}
        {@render val(
          'livsstadium',
          LIVSSTADIER.map((l) => [l, l]),
          'Inget',
        )}
      </div>
    </fieldset>
  {/if}

  {#if nagon('projekt', 'kalla', 'citering', 'ar', 'licens', 'kontakt', 'doi')}
    <fieldset>
      <legend>Källa och licens</legend>
      <div class="rutnat">
        {#if visa('projekt')}
          <div class="falt">
            {@render etikett('projekt')}
            <select
              id={fid('projekt')}
              value={nyttProjekt ? '__nytt' : (rad.projekt ?? '')}
              aria-invalid={nyttProjekt ? undefined : ogiltig('projekt')}
              aria-describedby={nyttProjekt ? undefined : besk('projekt')}
              onchange={(e) => valjProjekt(e.currentTarget.value)}
            >
              {#if !rad.projekt && !nyttProjekt}<option value="">Välj</option>{/if}
              {#each projektval as p (p)}<option value={p}>{p}</option>{/each}
              <option value="__nytt">Nytt projekt …</option>
            </select>
            {#if nyttProjekt}
              <label class="underetikett" for={fid('projekt-nytt')}>Namn på det nya projektet</label>
              <input
                id={fid('projekt-nytt')}
                type="text"
                value={rad.projekt ?? ''}
                aria-invalid={ogiltig('projekt')}
                aria-describedby={besk('projekt')}
                oninput={(e) => satt('projekt', e.currentTarget.value)}
              />
            {/if}
            {@render felrad('projekt')}
          </div>
        {/if}
        {@render text('kalla')}
        {@render text('citering', { platshallare: 'Till exempel Florin m fl 2025' })}
        {@render text('ar')}
        {@render val(
          'licens',
          unika([...LICENSER, ...licenser]).map((l) => [l, l]),
        )}
        {@render text('kontakt')}
        {@render text('doi', { platshallare: 'Frivilligt' })}
      </div>
    </fieldset>
  {/if}

  {#if nagon('fil_kontinuerlig', 'skala_kalla', 'enhet')}
    <fieldset>
      <legend>Filer och värden</legend>
      <div class="rutnat">
        {#if visa('fil_kontinuerlig')}
          <div class="falt bred">
            {@render etikett('fil_kontinuerlig')}
            <input
              id={fid('fil_kontinuerlig')}
              type="text"
              readonly
              value={rad.fil_kontinuerlig ?? ''}
              placeholder="Ingen (frivillig)"
              aria-invalid={ogiltig('fil_kontinuerlig')}
              aria-describedby={besk('fil_kontinuerlig', true)}
            />
            <span class="hjalp" id="{fid('fil_kontinuerlig')}-hjalp"
              >Modellens sannolikhet, som visas när man väljer det kontinuerliga lagret. En fil med samma namn i en annan mapp föreslås.</span
            >
            {@render felrad('fil_kontinuerlig')}
            {#if kandidater.length > 0}
              <fieldset class="kandidater">
                <legend>Filer med samma namn i andra mappar</legend>
                <p class="hjalp">{kandidattext}</p>
                {#each kandidater as k (k)}
                  <label
                    ><input type="radio" name="{prefix}-kandidat" checked={samma(rad.fil_kontinuerlig, k)} onchange={() => onandra('fil_kontinuerlig', k)} />
                    <span>{k.normalize('NFC')}</span></label
                  >
                {/each}
              </fieldset>
            {/if}
            <div class="filknappar">
              <button type="button" class="knapp" id="{fid('fil_kontinuerlig')}-knapp" onclick={() => onvaljKontinuerlig?.()}
                >{kandidater.length > 0 ? 'Välj en annan fil' : rad.fil_kontinuerlig ? 'Byt kontinuerlig fil' : 'Välj kontinuerlig fil'}</button
              >
              {#if rad.fil_kontinuerlig}
                <button type="button" class="knapp text" aria-label="Ta bort den kontinuerliga filen" onclick={() => ontaBortKontinuerlig?.()}>Ta bort</button>
              {/if}
            </div>
          </div>
        {/if}
        {@render val('skala_kalla', SKALOR, 'Avgörs av värdena')}
        {@render text('enhet', { platshallare: 'sannolikhet' })}
      </div>
    </fieldset>
  {/if}

  {#if visa('klasser')}
    <fieldset>
      <legend>Klasser</legend>
      {#if klasser}
        <p class="hjalp">
          <span id="{fid('klasser')}-hjalp">{klasshjalp}</span>
          {#if forslag.has('klasser')}
            <span class="forslag" id="{fid('klasser')}-forslag">Förslag<span class="sr"> {forslag.get('klasser')}</span></span>
          {/if}
        </p>
        {@render felrad('klasser')}
        <table>
          <thead>
            <tr><th scope="col">Värde</th><th scope="col">Färg</th><th scope="col">Betydelse</th><th scope="col">Utan färg</th></tr>
          </thead>
          <tbody>
            {#each klasser as k, i (k.varde)}
              {@const felk = felFor(`klass-${k.varde}`)}
              <tr>
                <td>{k.varde}</td>
                <td>
                  <Klassfarg varde={k.varde} farg={farger.get(k.varde)} onvalj={(f) => klasser && onandra('farg', medKlassfarg(klasser, rad.farg, k.varde, f))} />
                </td>
                <td>
                  <input
                    id={i === 0 ? fid('klasser') : fid(`klass-${k.varde}`)}
                    type="text"
                    aria-label="Betydelse för värdet {k.varde}"
                    value={k.namn}
                    aria-invalid={felk.length || (i === 0 && felFor('klasser').length) ? 'true' : undefined}
                    aria-describedby={[
                      felk.length ? `${fid(`klass-${k.varde}`)}-fel` : null,
                      i === 0 ? besk('klasser', true) : null,
                    ]
                      .filter(Boolean)
                      .join(' ') || undefined}
                    oninput={(e) => andraKlass(i, { namn: e.currentTarget.value })}
                  />
                  {@render felrad(`klass-${k.varde}`)}
                  {#if kanTasBort(k)}
                    <p class="inte-i-fil">
                      <span id="{fid(`klass-${k.varde}`)}-inte">Finns inte i {filord}.</span>
                      <button type="button" class="lanknapp" aria-label="Ta bort värdet {k.varde}" aria-describedby="{fid(`klass-${k.varde}`)}-inte" onclick={() => taBortKlass(i)}>Ta bort</button>
                    </p>
                  {/if}
                </td>
                <td>
                  <input type="checkbox" aria-label="Värdet {k.varde} utan färg" checked={!k.farg} onchange={(e) => andraKlass(i, { farg: !e.currentTarget.checked })} />
                </td>
              </tr>
            {/each}
          </tbody>
        </table>
      {:else}
        <p class="hjalp">Klasserna i katalogen går inte att tolka. Skriv dem som 5=Viktigt;10=Mycket viktigt.</p>
        <div class="rutnat">
          {@render text('klasser')}
          {@render text('ofargade_klasser', { platshallare: 'Till exempel 0' })}
        </div>
      {/if}
    </fieldset>
  {/if}

  {#if FLER.some(({ f }) => visa(f))}
    <details>
      <summary>Fler uppgifter: {uppraknat(FLER.filter(({ f }) => visa(f)).map(({ f }) => FLERNAMN[f]!))}</summary>
      <div class="rutnat">
        {#each FLER as { f, flerrad } (f)}
          {#if f === 'farg'}
            {#if visa('farg')}
              <div class="falt">
                {@render etikett('farg')}
                <Fargskalaval
                  id={fid('farg')}
                  palett={rad.farg}
                  klasser={fargklasser}
                  tomt="Välj"
                  ogiltig={ogiltig('farg')}
                  beskrivning={besk('farg')}
                  onandra={(p) => onandra('farg', p)}
                />
                {@render felrad('farg')}
              </div>
            {/if}
          {:else}
            {@render text(f, { flerrad, hjalp: f === 'kvalitet' ? 'Visas som Kvalitet på webbplatsen.' : undefined })}
          {/if}
        {/each}
      </div>
    </details>
  {/if}
</div>

<style>
  fieldset {
    min-width: 0;
    margin: 0;
    padding: 16px 0 4px;
    border: 0;
    border-top: 1px solid var(--kortkant);
  }
  fieldset + fieldset {
    margin-top: 10px;
  }
  legend {
    padding: 0 8px 0 0;
    font-size: 1.0625rem;
    font-weight: 500;
  }
  .rutnat {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 14px 16px;
    margin-top: 6px;
  }
  .falt {
    display: flex;
    flex-direction: column;
    gap: 4px;
    min-width: 0;
  }
  .bred {
    grid-column: 1 / -1;
  }
  .etikettrad {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 6px;
  }
  label,
  .underetikett {
    font-size: 0.875rem;
    color: var(--dampad);
  }
  .underetikett {
    margin-top: 4px;
  }
  input[type='text'],
  select,
  textarea {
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
  textarea {
    resize: vertical;
  }
  input[readonly] {
    background: var(--mjuk);
  }
  [aria-invalid='true'] {
    border: 2px solid var(--fel);
  }
  .medikon {
    display: flex;
    align-items: center;
    gap: 10px;
  }
  .hjalp {
    margin: 0;
    font-size: 0.8125rem;
    color: var(--dampad);
  }
  .artforslag {
    align-self: flex-start;
  }
  fieldset > .hjalp {
    margin: 4px 0 8px;
  }
  .forslag {
    display: inline-flex;
    padding: 0 6px;
    border: 1px solid var(--tema);
    border-radius: 3px;
    font-size: 0.75rem;
    line-height: 1.4;
    color: var(--tema-mork);
  }
  .feltext {
    display: flex;
    gap: 6px;
    align-items: flex-start;
    font-size: 0.875rem;
    color: var(--fel);
  }
  .feltext svg {
    flex: none;
    width: 18px;
    height: 18px;
  }
  .kandidater {
    display: flex;
    flex-direction: column;
    gap: 6px;
    margin: 6px 0 0;
    padding: 10px 12px;
    border: 1px solid var(--kortkant);
    border-radius: 4px;
  }
  .kandidater legend {
    padding: 0 4px;
    font-size: 0.875rem;
    font-weight: 500;
  }
  .kandidater label {
    display: flex;
    gap: 8px;
    align-items: flex-start;
    font-size: 0.95rem;
    color: var(--text);
    overflow-wrap: anywhere;
  }
  .kandidater input {
    flex: none;
    width: 18px;
    height: 18px;
    margin: 2px 0 0;
    accent-color: var(--tema);
  }
  .filknappar {
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
    margin-top: 4px;
  }
  .knapp.text {
    border-color: transparent;
    background: transparent;
  }
  table {
    width: 100%;
    border-collapse: collapse;
    font-size: 0.95rem;
  }
  th {
    padding: 4px 8px 6px;
    text-align: left;
    font-size: 0.8125rem;
    font-weight: 400;
    color: var(--dampad);
  }
  th:first-child,
  td:first-child {
    padding-left: 0;
  }
  td {
    padding: 4px 8px;
    vertical-align: top;
  }
  td:first-child,
  td:nth-child(2),
  td:last-child {
    padding-top: 12px;
  }
  .inte-i-fil {
    margin: 4px 0 0;
    font-size: 0.8125rem;
    color: var(--dampad);
  }
  .lanknapp {
    padding: 0;
    border: 0;
    background: none;
    color: var(--tema);
    font: inherit;
    text-decoration: underline;
    cursor: pointer;
  }
  .lanknapp:hover {
    color: var(--tema-mork);
  }
  input[type='checkbox'] {
    width: 20px;
    height: 20px;
    accent-color: var(--tema);
  }
  details {
    margin-top: 10px;
    padding-top: 14px;
    border-top: 1px solid var(--kortkant);
  }
  summary {
    cursor: pointer;
    color: var(--tema);
    font-weight: 500;
  }
  details[open] summary {
    margin-bottom: 8px;
  }
  .sr {
    position: absolute;
    width: 1px;
    height: 1px;
    overflow: hidden;
    clip-path: inset(50%);
    white-space: nowrap;
  }
  @media (max-width: 40rem) {
    .rutnat {
      grid-template-columns: 1fr;
    }
  }
</style>
