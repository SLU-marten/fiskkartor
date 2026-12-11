<script lang="ts">
  // Lagren i en omgång med modeller som har flera filer: ett kort per lager (lagernyckel, den del av
  // filnamnet som skiljer modellens filer åt, till exempel "binary" och "wmean"), med namn på svenska och
  // engelska, färgskala och värden eller klasser. Det som anges här gäller lagret i alla omgångens kartor.
  // Inget namn är bestämt i förväg: förslaget är delen av filnamnet, och användaren skriver det riktiga.
  import { legendfarger, palett as tillPalett, kontinuerligaSteg } from '../../karta/stil';
  import type { Klass } from '../../lib/katalog';
  import { medVarden, skrivKlasser, tolkaKlasser } from '../kartrad';
  import { PALETTVAL, type LagerInst } from '../lager';

  export type Lagernyckel = {
    nyckel: string;
    /** Förslaget på namn ur filnamnen. */
    forslag: string;
    /** Antal kartor som har lagret. */
    antal: number;
    /** klassad, kontinuerlig eller null medan filerna läses. */
    typ: string | null;
    /** Förslaget på enhet ur filernas värden (null för sannolikheter). */
    enhet: string | null;
    /** Filernas värden (klassade lager). */
    varden: number[];
  };
  type Props = {
    nycklar: Lagernyckel[];
    inst: Record<string, LagerInst>;
    /** De gemensamma klasserna, som ett klassat lager har tills det får egna. */
    gemensamma: { klasser: string | null; ofargade: string | null };
    onandra: (nyckel: string, del: LagerInst) => void;
  };
  let { nycklar, inst, gemensamma, onandra }: Props = $props();
  const id = $props.id();
  const fid = (i: number, f: string) => `${id}-${i}-${f}`;

  const typ = (n: Lagernyckel) => inst[n.nyckel]?.typ ?? n.typ;
  const enhet = (n: Lagernyckel) => {
    const i = inst[n.nyckel];
    return i && i.enhet !== undefined ? i.enhet : n.enhet;
  };
  const sannolikhet = (n: Lagernyckel) => !enhet(n) || enhet(n) === 'sannolikhet';
  // Lagrets egna klasser (utan namn ännu: bara filernas värden), annars de gemensamma, med en rad för
  // varje värde i filerna.
  function klasser(n: Lagernyckel): Klass[] | null {
    const i = inst[n.nyckel];
    const k =
      i?.klasser !== undefined
        ? i.klasser?.trim()
          ? tolkaKlasser(i.klasser, i.ofargade_klasser ?? null)
          : []
        : tolkaKlasser(gemensamma.klasser, gemensamma.ofargade);
    return k ? medVarden(k, n.varden) : null;
  }
  function andraKlass(n: Lagernyckel, i: number, del: Partial<Klass>) {
    const k = klasser(n);
    if (!k) return;
    const t = skrivKlasser(k.map((x, j) => (j === i ? { ...x, ...del } : x)));
    onandra(n.nyckel, { klasser: t.klasser, ofargade_klasser: t.ofargade });
  }
  const svep = (p: string | null | undefined) => `linear-gradient(to right, ${kontinuerligaSteg(tillPalett(p)).join(', ')})`;
  const kartor = (n: number) => `${n} ${n === 1 ? 'karta' : 'kartor'}`;
</script>

<fieldset class="omgangslager">
  <legend>Lager</legend>
  <p class="hjalp">
    Filerna som hör till samma modell blir en karta med ett lager per fil. Skriv vad lagren heter och välj färgskala; det gäller lagret i alla kartor i
    omgången. Det första lagret visas när kartan öppnas, och klassade lager kommer först.
  </p>
  {#each nycklar as n, i (n.nyckel)}
    {@const k = typ(n) === 'klassad' ? klasser(n) : null}
    {@const farger = new Map((k ? legendfarger(k, tillPalett(inst[n.nyckel]?.palett)) : []).map(({ klass, rgb }) => [klass.varde, rgb]))}
    <section class="kort" aria-labelledby={fid(i, 'rubrik')}>
      <h3 id={fid(i, 'rubrik')}>
        Filer med ”{n.nyckel}” <span class="antal">({kartor(n.antal)}, {typ(n) === 'klassad' ? 'klassade' : typ(n) === 'kontinuerlig' ? 'kontinuerliga' : 'läses …'})</span>
      </h3>
      <div class="rutnat">
        <div class="falt">
          <label for={fid(i, 'namn')}>Lagrets namn</label>
          <input
            id={fid(i, 'namn')}
            type="text"
            value={inst[n.nyckel]?.namn ?? n.forslag}
            oninput={(e) => onandra(n.nyckel, { namn: e.currentTarget.value.trim() || null })}
          />
        </div>
        <div class="falt">
          <label for={fid(i, 'namn-en')}>Namn på engelska</label>
          <input
            id={fid(i, 'namn-en')}
            type="text"
            lang="en"
            value={inst[n.nyckel]?.namn_en ?? inst[n.nyckel]?.namn ?? n.forslag}
            oninput={(e) => onandra(n.nyckel, { namn_en: e.currentTarget.value.trim() || null })}
          />
        </div>
        <div class="falt">
          <label for={fid(i, 'palett')}>Färgskala</label>
          <div class="palettrad">
            <select id={fid(i, 'palett')} value={tillPalett(inst[n.nyckel]?.palett)} onchange={(e) => onandra(n.nyckel, { palett: e.currentTarget.value })}>
              {#each PALETTVAL as [v, t] (v)}<option value={v}>{t}</option>{/each}
            </select>
            <span class="svep" aria-hidden="true" style:background={svep(inst[n.nyckel]?.palett)}></span>
          </div>
        </div>
        {#if typ(n) === 'kontinuerlig'}
          <div class="falt">
            <label for={fid(i, 'varden')}>Värden</label>
            <select
              id={fid(i, 'varden')}
              value={sannolikhet(n) ? 'sannolikhet' : 'andra'}
              onchange={(e) => onandra(n.nyckel, { enhet: e.currentTarget.value === 'sannolikhet' ? null : 'värde' })}
            >
              <option value="sannolikhet">Sannolikhet</option>
              <option value="andra">Andra värden</option>
            </select>
          </div>
          {#if !sannolikhet(n)}
            <div class="falt">
              <label for={fid(i, 'enhet')}>Vad värdena är</label>
              <input
                id={fid(i, 'enhet')}
                type="text"
                value={enhet(n) === 'värde' ? '' : (enhet(n) ?? '')}
                placeholder="Till exempel standardavvikelse"
                oninput={(e) => onandra(n.nyckel, { enhet: e.currentTarget.value.trim() || 'värde' })}
              />
            </div>
          {/if}
        {/if}
      </div>
      {#if k}
        <table>
          <thead>
            <tr><th scope="col">Värde</th><th scope="col">Färg</th><th scope="col">Betydelse</th><th scope="col">Utan färg</th></tr>
          </thead>
          <tbody>
            {#each k as x, j (x.varde)}
              <tr>
                <td>{x.varde}</td>
                <td>
                  {#if farger.has(x.varde)}
                    <span class="farg" aria-hidden="true" style:background={farger.get(x.varde)}></span>
                  {:else}
                    <span class="farg ingen" role="img" aria-label="ingen färg"></span>
                  {/if}
                </td>
                <td>
                  <input
                    type="text"
                    aria-label="Betydelse för värdet {x.varde} i lagret {inst[n.nyckel]?.namn ?? n.forslag}"
                    aria-invalid={x.namn.trim() ? undefined : 'true'}
                    value={x.namn}
                    oninput={(e) => andraKlass(n, j, { namn: e.currentTarget.value })}
                  />
                </td>
                <td>
                  <input
                    type="checkbox"
                    aria-label="Värdet {x.varde} utan färg i lagret {inst[n.nyckel]?.namn ?? n.forslag}"
                    checked={!x.farg}
                    onchange={(e) => andraKlass(n, j, { farg: !e.currentTarget.checked })}
                  />
                </td>
              </tr>
            {/each}
          </tbody>
        </table>
      {/if}
    </section>
  {/each}
</fieldset>

<style>
  fieldset {
    min-width: 0;
    margin: 10px 0 0;
    padding: 16px 0 4px;
    border: 0;
    border-top: 1px solid var(--kortkant);
  }
  legend {
    padding: 0 8px 0 0;
    font-size: 1.0625rem;
    font-weight: 500;
  }
  .hjalp {
    margin: 4px 0 10px;
    font-size: 0.8125rem;
    color: var(--dampad);
  }
  .kort {
    padding: 12px 14px;
    border: 1px solid var(--kortkant);
    border-radius: 4px;
    background: var(--yta);
  }
  .kort + .kort {
    margin-top: 10px;
  }
  h3 {
    margin: 0 0 8px;
    font-size: 1rem;
    font-weight: 500;
  }
  .antal {
    color: var(--dampad);
    font-weight: 400;
  }
  .rutnat {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(14rem, 1fr));
    gap: 12px 14px;
  }
  label {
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
  .palettrad {
    display: flex;
    align-items: center;
    gap: 8px;
  }
  .svep {
    flex: none;
    width: 64px;
    height: 14px;
    border-radius: 3px;
  }
  table {
    width: 100%;
    margin-top: 10px;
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
