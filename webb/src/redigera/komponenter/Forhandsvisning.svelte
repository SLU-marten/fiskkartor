<script lang="ts">
  // Förhandsvisningen: servern gör en tillfällig COG med skriv_cog() i ett bakgrundsjobb
  // (POST /api/forhandsvisning), och den visas i portalens kartkomponent med teckenförklaring.
  // Resultatet pekar alltid på en fil i SWEREF 99 TM (visning_3006.tif när källan har ett annat
  // koordinatsystem). Kartan läser filen med Range från /forhandsvisning/<nyckel>/.
  //
  // - Kartan skapas på nytt för varje ny förhandsvisning ({#key} på adressen), så att den anpassar vyn
  //   efter filen. Är det samma källfil som förut behålls vyn (Kartas `start`).
  // - Bakgrunden är OpenStreetMap i grått: CARTO ger rutor med "API key required" utan nyckel, och
  //   portalens nyckel gäller bara portalens adresser.
  // - Kartan är liten, så teckenförklaringen och värdet under pekaren är mindre än i portalen.
  // - Klassernas färger ritas i webbläsaren, så att kryssa i "Utan färg" syns direkt. En ny COG görs när
  //   filen, rollen, klassernas värden eller skalan ändras (efter en stund, så att inte varje ändring
  //   startar ett jobb). Gjorda förhandsvisningar sparas, så att växla mellan filerna går fort.
  // - Finns källfilen inte på datorn (404) och kartan är publicerad med samma fil visas den publicerade
  //   COG:en ur dataträdet (/data/) i stället, utan jobb.
  // - Ett kontinuerligt lager med en annan enhet än sannolikhet görs med rollen varde (källans värden,
  //   float32) och färgas mellan filens min och max, som i portalen. Färgskalan (palett) ritas i webbläsaren.
  import { onDestroy, untrack } from 'svelte';
  import Karta from '../../komponenter/Karta.svelte';
  import Legend from '../../komponenter/Legend.svelte';
  import { palett as tillPalett } from '../../karta/stil';
  import type { KartFil, Klass, Lager, Roll } from '../../lib/katalog';
  import { ApiFel, andra, type ForhandsvisningResultat, type JobbSvar } from '../api';
  import { Jobbkorning } from '../jobb.svelte';
  import Jobbrad from './Jobbrad.svelte';

  type Props = {
    /** Källfilen, relativ till filrot, eller null. */
    fil: string | null;
    roll: Roll;
    /** Katalogens text för klasser, ofärgade klasser och skala, som de skickas till servern. */
    klasser: string | null;
    ofargadeKlasser: string | null;
    skalaKalla: string | null;
    /** Klasserna som de ritas och står i teckenförklaringen. */
    klasstabell: Klass[];
    enhet: string | null;
    upplosning: number | null;
    /** Falskt medan något annat måste bli klart först (till exempel klasserna ur filens värden). */
    redo?: boolean;
    /**
     * Den publicerade filen för samma källfil, som visas när källfilen inte finns på datorn (min och max
     * för ett lager med andra värden än sannolikheter).
     */
    publicerad?: { kf: KartFil; upplosning: number; min?: number; max?: number } | null;
    /** Färgskalan (id i PALETTER), standard Hav. */
    palett?: string | null;
  };
  let {
    fil, roll, klasser, ofargadeKlasser, skalaKalla, klasstabell, enhet, upplosning, redo = true, publicerad = null, palett = null,
  }: Props = $props();

  /** Hur servern gör filen: klassad, kontinuerlig (sannolikhet) eller varde (andra värden). */
  type Serverroll = Roll | 'varde';
  type Vy = { x: number; y: number; upp: number };
  type Visning = { resultat: ForhandsvisningResultat; roll: Serverroll; kalla: string; start: Vy | undefined; upplosning?: number };
  const enheten = $derived(enhet?.trim() || 'sannolikhet');
  const serverroll = $derived<Serverroll>(roll === 'kontinuerlig' && enheten !== 'sannolikhet' ? 'varde' : roll);

  const korning = new Jobbkorning();
  onDestroy(() => korning.avsluta());
  const gjorda = new Map<string, ForhandsvisningResultat>();
  // Källfiler (roll|fil i NFC) som servern inte hittade: de frågas inte efter igen.
  const saknas = new Set<string>();
  let visning = $state<Visning | null>(null);
  let fel = $state<string | null>(null);
  let omgang = 0;
  // Den senaste vyn och källan den gäller, så att en ny förhandsvisning av samma fil behåller den.
  let vy: Vy | undefined;
  let vyFor = '';

  // Klassernas värden avgör vad COG:en får innehålla; utan klasser använder servern filens egna värden.
  const varden = $derived(klasser?.trim() ? klasstabell.map((k) => k.varde).join(',') : 'filens');
  // Sökvägen i NFC, så att samma fil i NFD (vald i bläddraren) och NFC (sparad i katalogen) är samma.
  const nyckel = $derived(
    redo && fil ? JSON.stringify([fil.normalize('NFC'), serverroll, serverroll === 'klassad' ? varden : serverroll === 'kontinuerlig' ? skalaKalla ?? '' : '']) : '',
  );

  function visa(resultat: ForhandsvisningResultat, r: Serverroll, kalla: string, upp?: number) {
    const kallnyckel = `${r}|${kalla}`;
    visning = { resultat, roll: r, kalla, start: vyFor === kallnyckel ? vy : undefined, upplosning: upp };
    if (vyFor !== kallnyckel) vy = undefined;
    vyFor = kallnyckel;
  }

  // Den publicerade kartan ur dataträdet, som servern serverar under /data/.
  function visaPublicerad(r: Serverroll, kalla: string): boolean {
    if (!publicerad) return false;
    const { kf, upplosning: upp, min, max } = publicerad;
    visa({ url: '/data/', fil: kf.fil, epsg: kf.epsg, hash: kf.hash, min, max }, r, kalla, upp);
    return true;
  }

  async function starta(n: string) {
    const nr = ++omgang;
    const begart = { fil: fil!, roll: serverroll };
    fel = null;
    try {
      const { jobb } = await andra<JobbSvar>('POST', '/api/forhandsvisning', {
        fil: begart.fil,
        roll: begart.roll,
        klasser,
        ofargadeKlasser,
        skalaKalla,
      });
      if (nr !== omgang || korning.avslutad) return;
      const slut = await korning.starta(jobb);
      if (nr !== omgang) return;
      if (slut?.tillstand === 'klar') {
        const resultat = slut.resultat as ForhandsvisningResultat;
        gjorda.set(n, resultat);
        visa(resultat, begart.roll, begart.fil.normalize('NFC'));
      } else if (slut?.tillstand === 'avbrutet') {
        fel = 'Förhandsvisningen avbröts.';
      } else {
        fel = `Förhandsvisningen gick inte att göra: ${slut?.meddelande || korning.fel || 'okänt fel'}`;
      }
    } catch (e) {
      if (nr !== omgang) return;
      const kalla = begart.fil.normalize('NFC');
      if (e instanceof ApiFel && e.status === 404) {
        saknas.add(`${begart.roll}|${kalla}`);
        if (visaPublicerad(begart.roll, kalla)) return;
      }
      fel = `Förhandsvisningen gick inte att göra: ${e instanceof ApiFel ? e.message : 'okänt fel'}`;
    }
  }

  $effect(() => {
    const n = nyckel;
    const [f, r] = n ? (JSON.parse(n) as [string, Serverroll]) : [null, serverroll];
    return untrack(() => {
      omgang++;
      korning.stoppa();
      korning.jobb = null;
      fel = null;
      if (!n || !f) {
        visning = null;
        return;
      }
      const gjord = gjorda.get(n);
      if (gjord) {
        visa(gjord, r, f);
        return;
      }
      if (saknas.has(`${r}|${f}`) && visaPublicerad(r, f)) return;
      // Ny fil eller roll: kartan för den gamla filen tas bort och den nya görs direkt.
      const sammaFil = visning?.kalla === f && visning.roll === r;
      if (!sammaFil) visning = null;
      const t = setTimeout(() => void starta(n), sammaFil ? 600 : 0);
      return () => clearTimeout(t);
    });
  });

  const adress = $derived(visning ? visning.resultat.url.replace(/\/?$/, '/') : '');

  // Teckenförklaringen tar ett lager ur katalogen; här byggs ett av formulärets klasser, enhet och färgskala.
  const kartroll = $derived<Roll>(visning?.roll === 'klassad' ? 'klassad' : 'kontinuerlig');
  const legend = $derived.by<Lager>(() => {
    const fil = { fil: '', sha256: '', kallaSha256: '', bytes: 0, epsg: 3006 as const, upplosning: 0 };
    const text = { id: 'forhandsvisning', namn: '', namn_en: '', palett: palett ?? undefined };
    if (kartroll === 'klassad') return { ...fil, ...text, typ: 'klassad', klasser: klasstabell };
    const fri = visning?.roll === 'varde';
    const min = fri ? visning?.resultat.min ?? 0 : 0;
    const max = fri ? visning?.resultat.max ?? 1 : 1;
    return { ...fil, ...text, typ: 'kontinuerlig', skala: fri ? 1 : 1000, enhet: enheten, min, max, p2: min, p98: max };
  });
  const utseende = $derived({
    palett: tillPalett(palett),
    skala: visning?.roll === 'varde' ? 1 : 1000,
    min: visning?.roll === 'varde' ? visning.resultat.min ?? 0 : 0,
    max: visning?.roll === 'varde' ? visning.resultat.max ?? 1 : 1,
  });
</script>

<div class="kartyta">
  {#if visning}
    {#key adress + visning.resultat.fil}
      <Karta
        kf={{ fil: visning.resultat.fil, epsg: visning.resultat.epsg, hash: visning.resultat.hash }}
        roll={kartroll}
        klasser={klasstabell}
        {utseende}
        upplosning={visning.upplosning ?? upplosning ?? 0}
        opacitet={1}
        bakgrund="carto"
        bakgrundskalla="osm"
        cartoNyckel=""
        dataUrl={adress}
        lang="sv"
        start={visning.start}
        onflytt={(l) => (vy = l)}
      />
    {/key}
    <Legend lager={legend} lang="sv" />
  {:else if !fel && !korning.jobb}
    <p class="tom">{fil ? 'Förhandsvisningen väntar på att filen har lästs …' : 'Kartan visas här när du har valt en fil.'}</p>
  {/if}
  {#if korning.jobb && korning.pagar}
    <div class="ruta">
      <Jobbrad jobb={korning.jobb} etikett="Gör förhandsvisningen" onavbryt={() => korning.avbryt()} />
    </div>
  {/if}
  {#if fel}
    <div class="ruta">
      <p class="felruta" role="alert">{fel}</p>
      {#if nyckel}<button type="button" class="knapp" onclick={() => void starta(nyckel)}>Försök igen</button>{/if}
    </div>
  {/if}
</div>

<style>
  .kartyta {
    position: relative;
    height: 320px;
    overflow: hidden;
    border: 1px solid var(--kortkant);
    border-radius: 4px;
    background: var(--sida);
    container: kartyta / size;
  }
  /* OpenStreetMaps färger tonas ner, så att kartans klasser syns tydligt (som CARTO i portalen). */
  .kartyta :global(.bakgrund) {
    filter: grayscale(1) contrast(0.75) brightness(1.12);
  }
  /* Teckenförklaringen: liten, uppe till höger, utan rubrik (den finns kvar för skärmläsare). */
  .kartyta :global(.legend) {
    top: 0.5rem;
    right: 0.5rem;
    bottom: auto;
    left: auto;
    min-width: 0;
    max-width: 55%;
    padding: 0.3rem 0.5rem 0.2rem;
    font-size: 0.8125rem;
    line-height: 1.25;
  }
  .kartyta :global(.legend .rubrik) {
    position: absolute;
    width: 1px;
    height: 1px;
    overflow: hidden;
    clip-path: inset(50%);
    white-space: nowrap;
  }
  .kartyta :global(.legend li) {
    gap: 0.35rem;
    margin-bottom: 0.15rem;
  }
  .kartyta :global(.legend .ruta) {
    flex: none;
    width: 0.8rem;
    height: 0.8rem;
  }
  .kartyta :global(.legend .enhet) {
    margin-bottom: 0.15rem;
  }
  .kartyta :global(.legend .skala) {
    width: 7rem;
    height: 0.5rem;
  }
  .kartyta :global(.legend .steg) {
    font-size: 0.75rem;
  }
  /* Värdet under pekaren: en rad med värdet och SWEREF-koordinaten, nere till vänster ovanför skalan. */
  .kartyta :global(.pekare) {
    left: 0.5rem;
    bottom: 2rem;
    max-width: calc(100% - 1rem);
    padding: 0.2rem 0.45rem;
  }
  .kartyta :global(.pekare output) {
    font-size: 0.875rem;
  }
  .kartyta :global(.pekare .tips),
  .kartyta :global(.pekare .koord + .koord) {
    display: none;
  }
  .kartyta :global(.pekare .koord) {
    font-size: 0.75rem;
  }
  .tom {
    margin: 0;
    padding: 1rem;
    color: var(--dampad);
  }
  .ruta {
    position: absolute;
    z-index: 4;
    left: 0.75rem;
    right: 0.75rem;
    bottom: 0.75rem;
    display: flex;
    flex-direction: column;
    align-items: flex-start;
    gap: 0.5rem;
    padding: 0.75rem;
    border: 1px solid var(--kortkant);
    border-radius: 4px;
    background: var(--yta);
  }
  .ruta :global(.jobbrad) {
    align-self: stretch;
  }
  .felruta {
    overflow-wrap: anywhere;
  }
</style>
