<script lang="ts">
  // Tabellen i en ny omgång: en rad per karta med miniatyren (en knapp som visar kartan större), filens
  // namn och titeln, arten med ikonen, livsstadiet, året och kontrollen. Fälten heter efter filen ("Art för
  // Torsk_vuxen.tif"), så att varje rads fält går att skilja åt. Ett förslag ur filnamnet beskrivs för
  // skärmläsare; ett värde ur Exceltabellen märks "Från Excel". Kontrollen är text med ikon, och för
  // skärmläsare börjar den med "Varning:" eller "Att rätta:". Under titeln står kartans lager (när
  // flera filer från samma modell blev en karta) eller om en kontinuerlig fil hittades. En miniatyr som inte är klar än visar "Skapas …", en som inte gick att göra "Ingen bild".
  // Tabellen ändrar inget själv: ändringar går till `onandra`.
  import Artikon from '../../komponenter/Artikon.svelte';
  import type { KatalogKolumn } from '../api';
  import { tolkaLager } from '../lager';
  import { filnyckel, type Radvy } from '../omgang';
  import { lank } from '../rutt';
  import StatusPille from './Status.svelte';

  type Props = {
    vyer: Radvy[];
    vald: string | null;
    /** Ändras när silhuetterna har lästs, så att ikonerna ritas om. */
    silhuetter?: number;
    onvalj: (nyckel: string) => void;
    onandra: (nyckel: string, falt: KatalogKolumn, varde: string | null) => void;
  };
  let { vyer, vald, silhuetter = 0, onvalj, onandra }: Props = $props();

  const id = $props.id();
  const LIVSSTADIER = ['Lek', 'Uppväxt', 'Vuxen'];
  const fid = (i: number, f: string) => `${id}-${i}-${f}`;
  const markning = (v: Radvy, i: number, f: KatalogKolumn) =>
    v.kalla[f] === 'forslag' ? fid(i, `${f}-forslag`) : v.kalla[f] === 'excel' ? fid(i, `${f}-excel`) : undefined;
  const satt = (v: Radvy, f: KatalogKolumn, varde: string) => onandra(v.nyckel, f, varde === '' ? null : varde);
  function kontinuerlig(v: Radvy): string {
    const lager = tolkaLager(v.rad.lager);
    if (lager?.length) return `${lager.length} lager: ${lager.map((l) => l.namn || l.id).join(', ')}`;
    return !v.rad.fil_klassad && v.rad.fil_kontinuerlig
      ? 'Kontinuerlig karta (utan klasser)'
      : v.rad.fil_kontinuerlig
        ? `Kontinuerlig fil: ${filnyckel(v.rad.fil_kontinuerlig).split('/').pop()}`
        : 'Ingen kontinuerlig fil hittades';
  }
</script>

{#snippet marke(v: Radvy, i: number, f: KatalogKolumn)}
  {#if v.kalla[f] === 'forslag'}
    <span class="sr" id={fid(i, `${f}-forslag`)}>Förslag ur filnamnet</span>
  {:else if v.kalla[f] === 'excel'}
    <span class="excel" id={fid(i, `${f}-excel`)}>Från Excel</span>
  {/if}
{/snippet}

<table>
  <caption class="sr">Kartorna i omgången, en rad per fil</caption>
  <thead>
    <tr>
      <th scope="col">Karta</th>
      <th scope="col">Fil och titel</th>
      <th scope="col">Art</th>
      <th scope="col">Livsstadium</th>
      <th scope="col">År</th>
      <th scope="col">Kontroll</th>
    </tr>
  </thead>
  <tbody>
    {#each vyer as v, i (v.nyckel)}
      {@const b = v.bedomning}
      <tr class:vald={v.nyckel === vald}>
        <td class="bild">
          <button type="button" class="miniatyr" aria-current={v.nyckel === vald ? 'true' : undefined} onclick={() => onvalj(v.nyckel)}>
            <span class="sr">Visa {v.namn} större</span>
            {#if v.miniatyr}
              <img src={v.miniatyr} alt="" width="72" height="54" loading="lazy" decoding="async" />
            {:else if v.miniatyr === null}
              <span class="ingen">Ingen bild</span>
            {:else}
              <span class="ingen">Skapas …</span>
            {/if}
          </button>
        </td>
        <th scope="row" class="titel">
          <div class="filrad">
            <label for={fid(i, 'titel')}>{v.namn}</label>
            {#if v.r.status}<StatusPille status={v.r.status} />{/if}
          </div>
          <input
            id={fid(i, 'titel')}
            type="text"
            value={v.rad.titel ?? ''}
            aria-describedby={markning(v, i, 'titel')}
            oninput={(e) => satt(v, 'titel', e.currentTarget.value)}
          />
          {@render marke(v, i, 'titel')}
          <span class="kont">{kontinuerlig(v)}</span>
        </th>
        <td class="art">
          <div class="medikon">
            {#key silhuetter}<Artikon art={v.rad.art} livsstadium={v.rad.livsstadium} kompakt />{/key}
            <input
              type="text"
              aria-label="Art för {v.namn}"
              value={v.rad.art ?? ''}
              aria-describedby={markning(v, i, 'art')}
              oninput={(e) => satt(v, 'art', e.currentTarget.value)}
            />
          </div>
          {@render marke(v, i, 'art')}
        </td>
        <td class="stadium">
          <select
            aria-label="Livsstadium för {v.namn}"
            value={v.rad.livsstadium ?? ''}
            aria-describedby={markning(v, i, 'livsstadium')}
            onchange={(e) => satt(v, 'livsstadium', e.currentTarget.value)}
          >
            <option value="">Inget</option>
            {#if v.rad.livsstadium && !LIVSSTADIER.includes(v.rad.livsstadium)}<option value={v.rad.livsstadium}>{v.rad.livsstadium}</option>{/if}
            {#each LIVSSTADIER as l (l)}<option value={l}>{l}</option>{/each}
          </select>
          {@render marke(v, i, 'livsstadium')}
        </td>
        <td class="ar">
          <input
            type="text"
            inputmode="numeric"
            aria-label="År för {v.namn}"
            value={v.rad.ar ?? ''}
            aria-describedby={markning(v, i, 'ar')}
            oninput={(e) => satt(v, 'ar', e.currentTarget.value)}
          />
          {@render marke(v, i, 'ar')}
        </td>
        <td class="kontroll {b.typ}">
          {#if b.typ === 'vantar'}
            <span class="text">Kontrolleras …</span>
          {:else if b.typ === 'klar'}
            <svg aria-hidden="true" viewBox="0 0 24 24"><path d="m5 12 5 5 9-10" stroke="currentColor" stroke-width="2.2" fill="none" stroke-linecap="round" stroke-linejoin="round" /></svg>
            <span class="text">Klar</span>
          {:else if b.typ === 'varning'}
            <svg aria-hidden="true" viewBox="0 0 24 24"><path d="M12 4 2 20h20L12 4Z M12 10v4 M12 17v.5" stroke="currentColor" stroke-width="2" fill="none" stroke-linecap="round" stroke-linejoin="round" /></svg>
            <span class="text"
              ><span class="sr">{'Varning: '}</span>{#each b.varningar as w, j (j)}{#if j > 0}{' '}{/if}{w.text}{#if w.silhuett}{' '}<a href={lank('arter')}>Lägg till</a>{/if}{/each}</span
            >
          {:else}
            <svg aria-hidden="true" viewBox="0 0 24 24"
              ><circle cx="12" cy="12" r="9" stroke="currentColor" stroke-width="2" fill="none" /><path d="M12 7v6 M12 16.5v.5" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" /></svg
            >
            <span class="text"
              ><span class="sr">{'Att rätta: '}</span>{b.fel[0].text}{#if b.fel.length > 1}{' '}och {b.fel.length - 1} {b.fel.length === 2 ? 'sak' : 'saker'} till{/if}</span
            >
          {/if}
        </td>
      </tr>
    {/each}
  </tbody>
</table>

<style>
  table {
    width: 100%;
    border-collapse: collapse;
    font-size: 0.95rem;
  }
  thead th {
    padding: 10px 8px;
    border-bottom: 1px solid var(--linje);
    text-align: left;
    font-size: 0.875rem;
    font-weight: 500;
    color: var(--dampad);
  }
  td,
  tbody th {
    padding: 8px;
    border-bottom: 1px solid var(--sida);
    vertical-align: top;
    text-align: left;
    font-weight: 400;
  }
  tr.vald td,
  tr.vald th {
    background: var(--markering);
  }
  .bild {
    width: 84px;
  }
  .miniatyr {
    display: flex;
    align-items: center;
    justify-content: center;
    width: 74px;
    height: 56px;
    padding: 0;
    overflow: hidden;
    border: 1px solid var(--kortkant);
    border-radius: 3px;
    background: var(--sida);
    color: var(--dampad);
    font: inherit;
    font-size: 0.75rem;
    cursor: pointer;
  }
  .miniatyr:hover {
    border-color: var(--tema);
  }
  .miniatyr[aria-current='true'] {
    outline: 2px solid var(--tema);
    outline-offset: 1px;
  }
  .miniatyr img {
    display: block;
    width: 72px;
    height: 54px;
    object-fit: cover;
  }
  .titel {
    min-width: 220px;
  }
  .filrad {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 6px;
    margin-bottom: 3px;
  }
  label {
    font-size: 0.8125rem;
    color: var(--dampad);
    overflow-wrap: anywhere;
  }
  .filrad :global(.status) {
    min-height: 20px;
    font-size: 0.75rem;
  }
  input,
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
  .kont {
    display: block;
    margin-top: 3px;
    font-size: 0.8125rem;
    color: var(--dampad);
    overflow-wrap: anywhere;
  }
  .art {
    width: 190px;
  }
  .medikon {
    display: flex;
    align-items: center;
    gap: 8px;
  }
  .stadium {
    width: 130px;
  }
  .ar {
    width: 84px;
  }
  .excel {
    display: inline-flex;
    margin-top: 3px;
    padding: 0 6px;
    border: 1px solid var(--tema);
    border-radius: 3px;
    font-size: 0.75rem;
    line-height: 1.4;
    color: var(--tema-mork);
  }
  .kontroll {
    width: 230px;
    font-size: 0.875rem;
  }
  .kontroll svg {
    float: left;
    width: 18px;
    height: 18px;
    margin-right: 6px;
  }
  .kontroll .text {
    display: block;
    overflow: hidden;
  }
  .klar svg {
    color: var(--tema);
  }
  .varning svg {
    color: var(--text);
  }
  .fel {
    color: var(--fel);
  }
  .vantar {
    color: var(--dampad);
    font-style: italic;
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
