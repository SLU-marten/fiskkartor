<script lang="ts">
  // Ändra fält i flera kartor (Red-AndraFlera), nådd från "Ändra fält" i kartlistan (#/flera?ids=a,b,c).
  // Per fält visas vad kartorna har nu ("NMK (alla 12)" eller "3 olika värden" som går att fälla ut). Bara
  // fält som fylls i ändras. "Förhandsvisa ändringar" listar före och efter för varje karta, och först då
  // går det att spara; ändras ett fält efter förhandsvisningen gäller den inte längre. Formuläret är
  // låst medan ett anrop pågår. Titel, id och filer ändras en karta i taget och finns inte här.
  import { onMount, tick } from 'svelte';
  import { ApiFel, KATALOG_KOLUMNER, andra, hamta, type Andring, type KartorSvar, type KatalogKolumn } from '../api';
  import { laddaLage } from '../lage.svelte';
  import { ETIKETT } from '../kartrad';
  import { lank } from '../rutt';

  type Varde = { varde: string | null; antal: number };
  type SammanfattaSvar = { falt: Record<string, Varde[]> };
  type SparaSvar = { andringar: Andring[]; meddelanden?: string[] };

  let { ids }: { ids: string[] } = $props();

  // Fälten som alltid visas, i skissens ordning; resten läggs till med "Ändra ett fält till".
  const STANDARD: KatalogKolumn[] = ['projekt', 'kalla', 'citering', 'ar', 'kontakt', 'livsmiljo', 'licens', 'visas'];
  const KAN_INTE: readonly KatalogKolumn[] = ['id', 'titel', 'fil_klassad', 'fil_kontinuerlig', 'lager'];
  const EXTRA = KATALOG_KOLUMNER.filter((k) => !KAN_INTE.includes(k) && !STANDARD.includes(k));
  const VISAS: Record<string, string> = { ja: 'Ja', nej: 'Nej', utkast: 'Utkast' };
  const TOMT = 'tomt';
  const FORSTA = 8;

  let sammanfattning = $state<Record<string, Varde[]> | null>(null);
  let titlar = $state<Record<string, string>>({});
  let laddFel = $state<string | null>(null);
  let nya = $state<Partial<Record<KatalogKolumn, string>>>({});
  let tillagda = $state<KatalogKolumn[]>([]);
  let upptagen = $state<'forhandsvisar' | 'sparar' | null>(null);
  let fel = $state<string | null>(null);
  let forhandsvisning = $state<{ skickat: Record<string, string>; andringar: Andring[]; meddelanden: string[] } | null>(null);
  let sparat = $state<{ antal: number; meddelanden: string[] } | null>(null);
  let allaKartor = $state(false);

  const antal = $derived(ids.length);
  const kartor = (n: number) => `${n} ${n === 1 ? 'karta' : 'kartor'}`;
  const synliga = $derived([...STANDARD, ...tillagda]);
  const kvar = $derived(EXTRA.filter((k) => !tillagda.includes(k)));
  const titel = (id: string) => titlar[id] ?? id;
  const ifyllda = $derived(Object.fromEntries(synliga.flatMap((f) => (nya[f]?.trim() ? [[f, nya[f]!.trim()]] : []))) as Record<string, string>);
  const harIfyllt = $derived(Object.keys(ifyllda).length > 0);
  const listade = $derived(allaKartor ? ids : ids.slice(0, FORSTA));
  const andradeKartor = $derived(forhandsvisning ? new Set(forhandsvisning.andringar.map((a) => a.id)).size : 0);

  function varden(falt: string): Varde[] {
    const v = sammanfattning?.[falt];
    return v && v.length > 0 ? v : [{ varde: null, antal }];
  }
  const visa = (falt: string, v: string | null) => (v === null || v === '' ? TOMT : falt === 'visas' ? (VISAS[v] ?? v) : v);
  const forsta = (falt: string) => varden(falt)[0];

  async function ladda() {
    laddFel = null;
    sammanfattning = null;
    try {
      const [svar, lista] = await Promise.all([
        andra<SammanfattaSvar>('POST', '/api/flera/sammanfatta', { ids }),
        hamta<KartorSvar>('/api/kartor').catch(() => null),
      ]);
      for (const k of lista?.kartor ?? []) if (k.rad.id) titlar[k.rad.id] = k.rad.titel ?? k.rad.id;
      sammanfattning = svar.falt ?? {};
    } catch (e) {
      laddFel = e instanceof ApiFel ? e.message : 'Kartornas värden gick inte att hämta.';
    }
  }
  onMount(() => {
    if (ids.length > 0) void ladda();
  });

  function andrat(falt: KatalogKolumn, v: string) {
    nya[falt] = v;
    // En ny förhandsvisning behövs när något ändras.
    forhandsvisning = null;
    fel = null;
  }

  async function laggTill(e: Event) {
    const falt = (e.currentTarget as HTMLSelectElement).value as KatalogKolumn;
    (e.currentTarget as HTMLSelectElement).value = '';
    if (!falt) return;
    tillagda = [...tillagda, falt];
    await tick();
    document.getElementById(`falt-${falt}`)?.focus();
  }

  async function forhandsvisa() {
    if (upptagen || !harIfyllt) return;
    upptagen = 'forhandsvisar';
    fel = null;
    forhandsvisning = null;
    const skickas = { ...ifyllda };
    try {
      const svar = await andra<{ andringar: Andring[]; meddelanden?: string[] }>('POST', '/api/flera/forhandsvisa', { ids, andringar: skickas });
      forhandsvisning = { skickat: skickas, andringar: svar.andringar ?? [], meddelanden: svar.meddelanden ?? [] };
      await tick();
      document.getElementById('flera-forhandsvisning')?.focus();
    } catch (e) {
      fel = e instanceof ApiFel ? e.message : 'Förhandsvisningen gick inte att göra.';
    } finally {
      upptagen = null;
    }
  }

  async function spara() {
    if (upptagen || !forhandsvisning || andradeKartor === 0) return;
    upptagen = 'sparar';
    fel = null;
    try {
      const svar = await andra<SparaSvar>('POST', '/api/flera/spara', { ids, andringar: forhandsvisning.skickat });
      sparat = { antal: new Set((svar.andringar ?? []).map((a) => a.id)).size, meddelanden: svar.meddelanden ?? [] };
      void laddaLage();
      await tick();
      document.getElementById('flera-klart')?.focus();
    } catch (e) {
      fel = e instanceof ApiFel ? e.message : 'Ändringarna gick inte att spara.';
    } finally {
      upptagen = null;
    }
  }
</script>

<nav class="smulor" aria-label="Du är här">
  <ol>
    <li><a href={lank('kartor')}>Kartor</a></li>
    <li aria-current="page">{antal > 0 ? `Ändra ${kartor(antal)}` : 'Ändra fält'}</li>
  </ol>
</nav>
<h1>{antal > 0 ? `Ändra fält i ${kartor(antal)}` : 'Ändra fält'}</h1>

{#if antal === 0}
  <div class="ruta">
    <p>Inga kartor är valda. Markera kartor i kartlistan och välj Ändra fält.</p>
    <a class="knapp primar" href={lank('kartor')}>Till kartlistan</a>
  </div>
{:else if sparat}
  <section class="ruta klart" aria-labelledby="flera-klart">
    <h2 id="flera-klart" tabindex="-1">Ändringarna är sparade</h2>
    <p>{kartor(sparat.antal)} ändrades. Ändringarna ligger på den här datorn tills du skickar dem.</p>
    {#each sparat.meddelanden as m (m)}
      <p class="notis">{m}</p>
    {/each}
    <div><a class="knapp primar" href={lank('kartor')}>Till kartlistan</a></div>
  </section>
{:else if laddFel}
  <p class="felruta" role="alert">{laddFel}</p>
  <div class="rad"><button type="button" class="knapp" onclick={() => void ladda()}>Försök igen</button><a class="knapp" href={lank('kartor')}>Till kartlistan</a></div>
{:else if !sammanfattning}
  <p role="status">Hämtar kartornas värden …</p>
{:else}
  <div class="spalter" aria-busy={upptagen !== null}>
    <section class="ruta markerade" aria-labelledby="h-mark">
      <h2 id="h-mark">Markerade kartor</h2>
      <ul>
        {#each listade as id (id)}<li>{titel(id)}</li>{/each}
      </ul>
      {#if !allaKartor && antal > FORSTA}
        <p>och {antal - FORSTA} till. <button type="button" class="lank" onclick={() => (allaKartor = true)}>Visa alla</button></p>
      {/if}
    </section>

    <div class="kolumn">
      <section class="ruta tabellruta" aria-labelledby="h-falt">
        <div class="huvud">
          <h2 id="h-falt">Fält</h2>
          <p class="under">Fält du lämnar tomma ändras inte. Titel, id och filer ändras en karta i taget.</p>
        </div>
        <table>
          <caption class="sr">Fält med nuvarande värden och nytt värde</caption>
          <thead>
            <tr>
              <th scope="col">Fält</th>
              <th scope="col">Nu</th>
              <th scope="col">Nytt värde</th>
            </tr>
          </thead>
          <tbody>
            {#each synliga as f (f)}
              {@const v = varden(f)}
              <tr class:andrad={!!nya[f]?.trim()}>
                <th scope="row" class="faltnamn"><label for="falt-{f}">{ETIKETT[f]}</label></th>
                <td id="nu-{f}">
                  {#if v.length === 1}
                    {visa(f, v[0].varde)}{#if antal > 1}{' '}<span class="dampad">(alla {antal})</span>{/if}
                  {:else}
                    <details>
                      <summary>{v.length} olika värden</summary>
                      <ul>
                        {#each v as x, i (i)}<li>{visa(f, x.varde)} <span class="dampad">({x.antal})</span></li>{/each}
                      </ul>
                    </details>
                  {/if}
                </td>
                <td class="nytt">
                  {#if f === 'visas'}
                    <select id="falt-{f}" aria-describedby="nu-{f}" disabled={upptagen !== null} value={nya[f] ?? ''} onchange={(e) => andrat(f, e.currentTarget.value)}>
                      <option value="">Behåll som det är</option>
                      <option value="ja">Ja</option>
                      <option value="nej">Nej</option>
                    </select>
                  {:else}
                    <input
                      id="falt-{f}"
                      type="text"
                      autocomplete="off"
                      placeholder="Behåll som det är"
                      aria-describedby="nu-{f}"
                      disabled={upptagen !== null}
                      value={nya[f] ?? ''}
                      oninput={(e) => andrat(f, e.currentTarget.value)}
                    />
                  {/if}
                </td>
              </tr>
            {/each}
          </tbody>
        </table>
        {#if kvar.length > 0}
          <div class="laggtill">
            <label for="nytt-falt">Ändra ett fält till</label>
            <select id="nytt-falt" disabled={upptagen !== null} value="" onchange={laggTill}>
              <option value="">Välj fält …</option>
              {#each kvar as f (f)}<option value={f}>{ETIKETT[f]}</option>{/each}
            </select>
          </div>
        {/if}
      </section>

      {#if fel}
        <p class="felruta" role="alert">{fel}</p>
      {/if}
      <p class="sr" role="status">{upptagen === 'sparar' ? 'Sparar ändringarna …' : upptagen === 'forhandsvisar' ? 'Gör förhandsvisningen …' : ''}</p>

      {#if forhandsvisning}
        <section class="ruta tabellruta" aria-labelledby="flera-forhandsvisning">
          <div class="huvud">
            {#if forhandsvisning.andringar.length > 0}
              <h2 id="flera-forhandsvisning" tabindex="-1">
                Förhandsvisning: {forhandsvisning.andringar.length}
                {forhandsvisning.andringar.length === 1 ? 'ändring' : 'ändringar'} i {kartor(andradeKartor)}
              </h2>
              <p class="under">Ändrade uppgifter ger ingen ny version av kartfilen.</p>
            {:else}
              <h2 id="flera-forhandsvisning" tabindex="-1">Förhandsvisning: inga ändringar</h2>
              <p class="under">
                {forhandsvisning.meddelanden.length > 0 ? 'Ingen karta skulle ändras.' : 'Ingen karta skulle ändras. De har redan de här värdena.'}
              </p>
            {/if}
            {#each forhandsvisning.meddelanden as m (m)}
              <p class="notis">{m}</p>
            {/each}
          </div>
          {#if forhandsvisning.andringar.length > 0}
            <table>
              <caption class="sr">Ändringar: före och efter, per karta och fält</caption>
              <thead>
                <tr>
                  <th scope="col">Karta</th>
                  <th scope="col">Fält</th>
                  <th scope="col">Före</th>
                  <th scope="col">Efter</th>
                </tr>
              </thead>
              <tbody>
                {#each forhandsvisning.andringar as a, i (i)}
                  <tr>
                    <td>{titel(a.id)}</td>
                    <td>{ETIKETT[a.falt as KatalogKolumn] ?? a.falt}</td>
                    <td class="dampad"><del>{visa(a.falt, a.fore)}</del></td>
                    <td>{visa(a.falt, a.efter)}</td>
                  </tr>
                {/each}
              </tbody>
            </table>
          {/if}
        </section>
      {/if}

      <div class="knappar">
        <a class="knapp text" href={lank('kartor')} aria-disabled={upptagen !== null} tabindex={upptagen !== null ? -1 : undefined}>Avbryt</a>
        {#if forhandsvisning && forhandsvisning.andringar.length > 0}
          <button type="button" class="knapp primar" disabled={upptagen !== null} onclick={spara}>Spara ändringar i {kartor(andradeKartor)}</button>
        {:else}
          <button type="button" class="knapp primar" disabled={upptagen !== null || !harIfyllt} onclick={forhandsvisa}>Förhandsvisa ändringar</button>
        {/if}
      </div>
    </div>
  </div>
{/if}

<style>
  .smulor ol {
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
    margin: 0 0 6px;
    padding: 0;
    list-style: none;
    font-size: 0.95rem;
  }
  .smulor li + li::before {
    content: '›';
    margin-right: 8px;
    color: var(--dampad);
  }
  h1 {
    margin: 0 0 18px;
    font-size: 2rem;
    font-weight: 400;
  }
  h2 {
    margin: 0;
    font-size: 1.0625rem;
    font-weight: 500;
  }
  h2:focus {
    outline: none;
  }
  h2:focus-visible {
    outline: 2px solid var(--tema);
    outline-offset: 2px;
  }
  .spalter {
    display: grid;
    grid-template-columns: minmax(240px, 320px) minmax(0, 1fr);
    gap: 20px;
    align-items: start;
  }
  .kolumn {
    display: flex;
    flex-direction: column;
    gap: 16px;
    min-width: 0;
  }
  .ruta {
    min-width: 0;
    padding: 14px 16px;
    border: 1px solid var(--kortkant);
    border-radius: 4px;
    background: var(--yta);
  }
  .ruta.klart {
    display: flex;
    flex-direction: column;
    gap: 12px;
    max-width: 640px;
  }
  .ruta p {
    margin: 0;
  }
  .markerade ul {
    margin: 6px 0 0;
    padding: 0;
    list-style: none;
    font-size: 0.95rem;
  }
  .markerade li {
    padding: 6px 0;
    border-bottom: 1px solid var(--kortkant);
    overflow-wrap: anywhere;
  }
  .markerade p {
    margin-top: 8px;
    font-size: 0.95rem;
  }
  .lank {
    padding: 0;
    border: 0;
    background: none;
    font: inherit;
    color: var(--tema);
    text-decoration: underline;
    cursor: pointer;
  }
  .tabellruta {
    padding: 0;
    overflow: hidden;
  }
  .huvud {
    padding: 14px 16px 6px;
  }
  .under {
    margin: 2px 0 0;
    font-size: 0.875rem;
    color: var(--dampad);
  }
  table {
    width: 100%;
    border-collapse: collapse;
  }
  th,
  td {
    padding: 10px 12px;
    border-bottom: 1px solid var(--kortkant);
    text-align: left;
    vertical-align: top;
    font-size: 0.95rem;
  }
  thead th {
    font-size: 0.875rem;
    font-weight: 500;
    color: var(--dampad);
    border-bottom-color: var(--linje);
  }
  tbody th {
    font-weight: 500;
  }
  tr.andrad {
    background: var(--sida);
  }
  .faltnamn {
    width: 170px;
  }
  .nytt {
    width: 38%;
  }
  .dampad {
    color: var(--dampad);
  }
  summary {
    cursor: pointer;
    color: var(--tema);
  }
  details ul {
    margin: 6px 0 0;
    padding-left: 18px;
    font-size: 0.875rem;
  }
  input[type='text'],
  select {
    font: inherit;
    font-size: 0.95rem;
    width: 100%;
    min-height: 38px;
    box-sizing: border-box;
    padding: 6px 10px;
    border: 1px solid var(--kant);
    border-radius: 4px;
    background: var(--yta);
    color: var(--text);
  }
  input:disabled,
  select:disabled {
    background: var(--mjuk);
    color: var(--dampad);
  }
  .laggtill {
    display: flex;
    flex-direction: column;
    gap: 4px;
    max-width: 280px;
    padding: 10px 12px 14px;
  }
  .laggtill label {
    font-size: 0.875rem;
    color: var(--dampad);
  }
  .rad,
  .knappar {
    display: flex;
    gap: 10px;
  }
  .knappar {
    justify-content: flex-end;
  }
  .knapp.text {
    border-color: transparent;
    background: transparent;
  }
  .knapp[aria-disabled='true'] {
    pointer-events: none;
    color: var(--dampad);
  }
  .sr {
    position: absolute;
    width: 1px;
    height: 1px;
    margin: -1px;
    padding: 0;
    overflow: hidden;
    clip: rect(0 0 0 0);
    white-space: nowrap;
    border: 0;
  }
  @media (max-width: 900px) {
    .spalter {
      grid-template-columns: minmax(0, 1fr);
    }
  }
</style>
