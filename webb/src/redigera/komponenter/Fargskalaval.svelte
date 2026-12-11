<script lang="ts">
  // Färgskalan för ett lager (eller för en karta utan lager): en rullgardin med de färdiga färgskalorna och
  // Egen färgskala, och ett svep som visar skalan. Med Egen färgskala väljer användaren färgerna själv i
  // webbläsarens färgväljare. Ett kontinuerligt lager får färgerna från lägsta till högsta värde här (de går
  // att lägga till och ta bort); klasserna väljer färg vid varje klass i klasstabellen (Klassfarg), och den
  // egna skalan börjar med de färger klasserna har nu. Komponenten ritar inte etiketten: `id` är rullgardinens
  // id, som etiketten pekar på.
  import { arEgen, egenSkala, egnaFarger, fargskala, hex, kontinuerligaSteg, PALETTER } from '../../karta/stil';
  import type { Klass } from '../../lib/katalog';
  import { EGEN, PALETTVAL, startEgen } from '../lager';

  type Props = {
    id: string;
    palett: string | null | undefined;
    /** Klasstabellen för ett klassat lager, null för ett kontinuerligt. */
    klasser: Klass[] | null;
    /**
     * Texten för ett tomt val, när färgskalan går att lämna tom (katalogens kolumn farg). Då visas också ett
     * okänt äldre färgnamn som det är, med "(visas som Hav)".
     */
    tomt?: string;
    ogiltig?: 'true';
    beskrivning?: string;
    onandra: (p: string | null) => void;
  };
  let { id, palett, klasser, tomt, ogiltig, beskrivning, onandra }: Props = $props();

  const egen = $derived(arEgen(palett));
  const kand = $derived(!!palett && palett in PALETTER);
  const varde = $derived(egen ? EGEN : tomt !== undefined ? (palett ?? '') : fargskala(palett));
  const farger = $derived(egen ? egnaFarger(palett)! : []);
  const svep = $derived(`linear-gradient(to right, ${kontinuerligaSteg(fargskala(palett)).join(', ')})`);

  function valj(v: string) {
    if (v === EGEN) onandra(startEgen(palett, klasser));
    else onandra(v || null);
  }
  const skriv = (lista: string[]) => onandra(egenSkala(egnaFarger(lista.join(','))!));
  const hexlista = () => farger.map(hex);
  function byt(i: number, f: string) {
    const ny = hexlista();
    ny[i] = f;
    skriv(ny);
  }
  function taBort(i: number) {
    skriv(hexlista().filter((_, j) => j !== i));
  }
  function laggTill() {
    const ny = hexlista();
    skriv([...ny, ny[ny.length - 1] ?? '#000000']);
  }
</script>

<div class="fargskalaval">
  <select {id} value={varde} aria-invalid={ogiltig} aria-describedby={beskrivning} onchange={(e) => valj(e.currentTarget.value)}>
    {#if tomt !== undefined}<option value="">{tomt}</option>{/if}
    {#if tomt !== undefined && palett && !egen && !kand}<option value={palett}>{palett} (visas som Hav)</option>{/if}
    {#each PALETTVAL as [v, t] (v)}<option value={v}>{t}</option>{/each}
    <option value={EGEN}>Egen färgskala</option>
  </select>
  <span class="svep" aria-hidden="true" style:background={svep}></span>
  {#if egen && !klasser}
    <div class="egna" role="group" aria-label="Egna färger, från lägsta till högsta värde">
      {#each farger as f, i (i)}
        <span class="stopp">
          <input type="color" value={hex(f)} aria-label="Färg {i + 1} av {farger.length}" onchange={(e) => byt(i, e.currentTarget.value)} />
          {#if farger.length > 2}
            <button type="button" class="ta-bort" aria-label="Ta bort färg {i + 1}" onclick={() => taBort(i)}>✕</button>
          {/if}
        </span>
      {/each}
      <button type="button" class="lanknapp" onclick={laggTill}>Lägg till färg</button>
    </div>
    <p class="hjalp">Färgerna går från lagrets lägsta värde (vänster) till det högsta (höger).</p>
  {:else if egen}
    <p class="hjalp">Välj färgen vid varje klass i tabellen.</p>
  {/if}
</div>

<style>
  .fargskalaval {
    display: flex;
    flex-direction: column;
    gap: 6px;
  }
  select {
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
  .svep {
    display: block;
    height: 8px;
    border-radius: 4px;
  }
  .egna {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 6px 10px;
  }
  .stopp {
    display: inline-flex;
    align-items: center;
    gap: 2px;
  }
  input[type='color'] {
    width: 36px;
    height: 30px;
    padding: 2px;
    border: 1px solid var(--kant);
    border-radius: 4px;
    background: var(--yta);
    cursor: pointer;
  }
  .ta-bort {
    min-width: 24px;
    min-height: 24px;
    padding: 0;
    border: 0;
    background: none;
    color: var(--dampad);
    cursor: pointer;
  }
  .ta-bort:hover {
    color: var(--fel);
  }
  .lanknapp {
    padding: 0;
    border: 0;
    background: none;
    color: var(--tema);
    font: inherit;
    font-size: 0.875rem;
    text-decoration: underline;
    cursor: pointer;
  }
  .hjalp {
    margin: 0;
    font-size: 0.8125rem;
    color: var(--dampad);
  }
</style>
