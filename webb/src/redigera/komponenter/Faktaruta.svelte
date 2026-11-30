<script lang="ts">
  // Fakta om en rasterfil (Filfakta från jobbet filfakta) och kontrollen av den. Fel i filen, som fel
  // koordinatsystem eller inga giltiga värden, är rader i kontrollen och inte fel i verktyget; bara ett
  // jobb som inte gick att köra visas som fel. Medan jobbet pågår visas förloppet. Kontrollens rader har
  // en ikon och, för skärmläsare, ordet OK, Varning eller Fel först.
  import type { Filfakta, Jobb, Kontroll } from '../api';
  import { crsText, storlek, uppraknat } from '../kartrad';
  import Jobbrad from './Jobbrad.svelte';

  type Props = {
    fakta: Filfakta | null;
    /** Jobbet filfakta medan det pågår. */
    jobb?: Jobb | null;
    /** Jobbet gick inte att köra. */
    fel?: string | null;
    /** "filen", "den klassade filen" eller "den kontinuerliga filen", i rubrikerna. */
    namn?: string;
    /** Kontroller som gränssnittet gör själv, till exempel att filens värden finns bland klasserna. */
    extra?: Kontroll[];
    /** Läser filen igen efter ett fel. */
    onforsok?: () => void;
  };
  let { fakta, jobb = null, fel = null, namn = 'filen', extra = [], onforsok }: Props = $props();

  const TYP = { ok: 'OK', varning: 'Varning', fel: 'Fel' } as const;
  const tal = (n: number) => n.toLocaleString('sv-SE');

  const rader = $derived.by(() => {
    if (!fakta) return [];
    const f = fakta;
    const ut: [string, string][] = [];
    const last = f.bredd !== null;
    if (last || f.epsg !== null || f.crs) ut.push(['Koordinatsystem', crsText(f.epsg, f.crs)]);
    if (f.upplosning !== null) ut.push(['Upplösning', `${tal(f.upplosning)} m`]);
    if (f.bredd !== null && f.hojd !== null) ut.push(['Storlek', `${tal(f.bredd)} × ${tal(f.hojd)} celler`]);
    if (f.varden && f.varden.length) ut.push(['Värden', uppraknat(f.varden.map(tal))]);
    else if (f.varden && last) ut.push(['Värden', 'Inga giltiga värden']);
    else if (f.min !== null && f.max !== null) ut.push(['Värden', `Från ${tal(f.min)} till ${tal(f.max)}`]);
    if (last) ut.push(['Nodata', f.nodata === null ? 'Inget värde (NaN)' : tal(f.nodata)]);
    ut.push(['På disken', storlek(f.bytes)]);
    if (last) ut.push(['På webben', `cirka ${storlek(f.webbBytes)}`]);
    return ut;
  });
  const kontroll = $derived(fakta ? [...fakta.kontroll, ...extra] : []);
</script>

<div class="faktaruta">
  {#if jobb && jobb.tillstand === 'pagar'}
    <Jobbrad {jobb} etikett="Läser {namn}" />
  {/if}
  {#if fel}
    <div class="fel-jobb">
      <p class="felruta" role="alert">{namn.charAt(0).toLocaleUpperCase('sv') + namn.slice(1)} gick inte att läsa: {fel}</p>
      {#if onforsok}<button type="button" class="knapp" onclick={onforsok}>Försök igen</button>{/if}
    </div>
  {/if}
  {#if fakta}
    <div>
      <h3>Om {namn}</h3>
      <dl>
        {#each rader as [dt, dd] (dt)}
          <div><dt>{dt}</dt><dd>{dd}</dd></div>
        {/each}
      </dl>
    </div>
    {#if kontroll.length > 0}
      <div>
        <h3>Kontroll av {namn}</h3>
        <ul class="kontroll">
          {#each kontroll as k, i (i)}
            <li class={k.typ}>
              {#if k.typ === 'ok'}
                <svg aria-hidden="true" viewBox="0 0 24 24"><path d="m5 12 5 5 9-10" stroke="currentColor" stroke-width="2.2" fill="none" stroke-linecap="round" stroke-linejoin="round" /></svg>
              {:else if k.typ === 'varning'}
                <svg aria-hidden="true" viewBox="0 0 24 24"><path d="M12 4 2 20h20L12 4Z M12 10v4 M12 17v.5" stroke="currentColor" stroke-width="2" fill="none" stroke-linecap="round" stroke-linejoin="round" /></svg>
              {:else}
                <svg aria-hidden="true" viewBox="0 0 24 24"><circle cx="12" cy="12" r="9" stroke="currentColor" stroke-width="2" fill="none" /><path d="M12 7v6 M12 16.5v.5" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" /></svg>
              {/if}
              <span><span class="sr">{TYP[k.typ]}: </span>{k.text}</span>
            </li>
          {/each}
        </ul>
      </div>
    {/if}
  {/if}
</div>

<style>
  .faktaruta {
    display: flex;
    flex-direction: column;
    gap: 14px;
  }
  .fel-jobb {
    display: flex;
    flex-direction: column;
    align-items: flex-start;
    gap: 8px;
  }
  .fel-jobb p {
    overflow-wrap: anywhere;
  }
  h3 {
    margin: 0 0 4px;
    font-size: 1rem;
    font-weight: 500;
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
  .kontroll {
    margin: 0;
    padding: 0;
    list-style: none;
    font-size: 0.95rem;
  }
  .kontroll li {
    display: flex;
    gap: 8px;
    align-items: flex-start;
    padding: 4px 0;
  }
  .kontroll svg {
    flex: none;
    width: 18px;
    height: 18px;
    margin-top: 2px;
  }
  .ok svg {
    color: var(--tema);
  }
  .varning svg {
    color: var(--text);
  }
  .fel svg {
    color: var(--fel);
  }
  .fel {
    color: var(--fel);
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
