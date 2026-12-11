<script lang="ts">
  // Alla uppgifter för en karta i en ny omgång, i en modal <dialog> med formuläret från Ny karta. Det
  // man ändrar här gäller bara den kartan (radens egna värden går före de gemensamma, förslagen och
  // Exceltabellen). Klasstabellen har en rad utan namn för varje värde i filen som saknar klass, så att
  // kartans egna klasser går att fylla i. Den kontinuerliga filen väljs bland filerna med samma namn
  // eller i filbläddraren. Escape och "Klar" stänger, och fokus går tillbaka till knappen som öppnade.
  import { onMount, tick, untrack } from 'svelte';
  import type { Klass } from '../../lib/katalog';
  import { KATALOG_KOLUMNER, type KatalogKolumn } from '../api';
  import { mappAv, medVarden, skrivKlasser, tolkaKlasser } from '../kartrad';
  import type { Radvy } from '../omgang';
  import Filval from './Filval.svelte';
  import Formular from './Formular.svelte';

  type Props = {
    vy: Radvy;
    /** Filens värden (filfakta), för klasserna. */
    varden: number[];
    projekt: string[];
    licenser: string[];
    artinfo: string | null;
    /** En art med silhuett som Art bara skiljer sig från med å, ä, ö. */
    artforslag?: string | null;
    onandra: (falt: KatalogKolumn, varde: string | null) => void;
    onstang: () => void;
  };
  let { vy, varden, projekt, licenser, artinfo, artforslag = null, onandra, onstang }: Props = $props();

  let dialog: HTMLDialogElement;
  let rubrikEl: HTMLHeadingElement;
  const id = $props.id();
  onMount(() => {
    dialog.showModal();
    rubrikEl.focus();
  });

  const ENDAST = KATALOG_KOLUMNER.filter((k) => k !== 'visas' && k !== 'fil_klassad' && k !== 'lager');
  const titel = untrack(() => vy.rad.titel?.trim() || vy.namn);

  // Klasstabellen hålls här, så att en klass utan namn står kvar medan man skriver.
  const franRaden = () => {
    const k = tolkaKlasser(vy.rad.klasser, vy.rad.ofargade_klasser);
    return k ? medVarden(k, varden) : null;
  };
  let klasser = $state<Klass[] | null>(untrack(franRaden));
  function andraKlasser(k: Klass[]) {
    klasser = k;
    const t = skrivKlasser(k);
    onandra('klasser', t.klasser);
    onandra('ofargade_klasser', t.ofargade);
  }
  function andra(f: KatalogKolumn, v: string | null) {
    onandra(f, v);
    if (f === 'klasser' || f === 'ofargade_klasser') queueMicrotask(() => (klasser = franRaden()));
  }

  const fel = $derived.by(() => {
    const m = new Map<string, string[]>();
    for (const f of vy.bedomning.fel) if (f.falt) m.set(f.falt, [...(m.get(f.falt) ?? []), f.text]);
    for (const k of klasser ?? []) if (!k.namn.trim()) m.set(`klass-${k.varde}`, [`Skriv vad värdet ${k.varde} betyder`]);
    return m;
  });
  const forslag = $derived(
    new Map(
      (Object.entries(vy.kalla) as [KatalogKolumn, string][])
        .filter(([, k]) => k === 'forslag')
        .map(([f]) => [f, ['vetenskapligt_namn', 'rodlista', 'simblasa', 'livsmiljo'].includes(f) ? 'från andra kartor' : 'ur filnamnet']),
    ),
  );
  const excel = $derived(new Set((Object.entries(vy.kalla) as [KatalogKolumn, string][]).filter(([, k]) => k === 'excel').map(([f]) => f)));

  let bladdrare = $state(false);
  async function stangBladdrare() {
    bladdrare = false;
    await tick();
    document.getElementById('rad-fil_kontinuerlig-knapp')?.focus();
  }
</script>

<dialog bind:this={dialog} class="raddialog" aria-labelledby="{id}-rubrik" onclose={onstang}>
  <h2 id="{id}-rubrik" tabindex="-1" bind:this={rubrikEl}>Alla uppgifter: {titel}</h2>
  <p class="hjalp">Det du ändrar här gäller bara den här kartan. De gemensamma uppgifterna ändrar du under "Gemensamt för alla".</p>
  <Formular
    rad={vy.rad}
    visas="ja"
    {fel}
    {forslag}
    {excel}
    idLast={!!vy.r.version}
    {projekt}
    {licenser}
    {artinfo}
    {artforslag}
    {klasser}
    kandidater={vy.r.kandidater}
    endast={ENDAST}
    prefix="rad"
    onandra={andra}
    onvisas={() => undefined}
    onklasser={andraKlasser}
    onvaljKontinuerlig={() => (bladdrare = true)}
    ontaBortKontinuerlig={() => onandra('fil_kontinuerlig', null)}
  />
  <div class="knappar">
    <button type="button" class="knapp primar" onclick={() => dialog.close()}>Klar</button>
  </div>
</dialog>

{#if bladdrare}
  <Filval
    rubrik="Välj den kontinuerliga filen"
    start={mappAv(vy.rad.fil_kontinuerlig ?? vy.rad.fil_klassad)}
    onvalj={([fil]) => onandra('fil_kontinuerlig', fil)}
    onstang={stangBladdrare}
  />
{/if}

<style>
  dialog {
    width: min(56rem, calc(100vw - 2rem));
    max-height: calc(100vh - 4rem);
    box-sizing: border-box;
    padding: 1.5rem;
    border: 1px solid var(--kortkant);
    border-radius: 4px;
    background: var(--yta);
    color: var(--text);
    overflow: auto;
  }
  dialog::backdrop {
    background: rgb(34 34 34 / 55%);
  }
  h2 {
    margin: 0 0 4px;
    font-size: 1.5rem;
    font-weight: 500;
    overflow-wrap: anywhere;
  }
  h2:focus {
    outline: none;
  }
  .hjalp {
    margin: 0 0 8px;
    color: var(--dampad);
    font-size: 0.95rem;
  }
  .knappar {
    display: flex;
    justify-content: flex-end;
    margin-top: 16px;
  }
</style>
