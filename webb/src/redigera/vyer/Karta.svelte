<script lang="ts">
  // Ny karta och ändra en karta (Red-NyKarta), i tre spalter som staplas under 1100 px:
  // - Filen: den klassade filen väljs i filbläddraren; förhandsvisningen i portalens karta och fakta och
  //   kontroll för filen (och för den kontinuerliga filen när den finns).
  // - Uppgifter: katalogens fält. Förslag ur filnamnet (POST /api/forslag) och från andra kartor fyller
  //   tomma fält och fält som bara har ett förslag; klasserna föreslås ur filens värden.
  // - Översikt: allt som det kommer att visas, det som måste rättas (POST /api/kontrollera), Spara och
  //   Publicera.
  // Spara skickar raden och raden som den lästes (`grund`, null för en ny karta) med
  // PUT /api/kartor/:id; 409 betyder att raden har ändrats i Excel (eller att id:t redan finns), och då
  // erbjuds "Läs in raden igen". Publicera sätter visas, sparar, startar POST /api/publicera, visar
  // förloppet och läser in raden igen. Id:t låses när kartan har publicerats.
  // Medan kartan sparas eller publiceras är uppgifterna låsta (inert) och filknappen avstängd. Har raden
  // ändrats ändå sedan den skickades ersätts den inte när den läses in: bara grund, status och version
  // uppdateras. Lämnar man vyn medan publiceringen pågår tar sidans jobbrad över jobbet (`overlamna`).
  import { onDestroy, onMount, tick, untrack } from 'svelte';
  import { SvelteMap } from 'svelte/reactivity';
  import { anvandSilhuetter, liknandeArt, silhuettFor, type Silhuett } from '../../lib/arter';
  import { aktuellVersion, kartfil, versionensLager, type Karta, type KartFil, type Klass, type Roll } from '../../lib/katalog';
  import {
    ApiFel,
    andra,
    hamta,
    type Forslag,
    type JobbSvar,
    type KartaSvar,
    type KartorSvar,
    type KartRad,
    type KatalogKolumn,
    type Kontroll,
    type PubliceraResultat,
    type Rad,
    type SparaSvar,
    type Status,
    type TaBortSvar,
  } from '../api';
  import { Fillage, samma } from '../fillage.svelte';
  import { arKontinuerlig } from '../omgang';
  import { Jobbkorning } from '../jobb.svelte';
  import {
    crsText,
    foreslaFranAndra,
    foreslaKlasser,
    medVarden,
    nastaVersion,
    skapaId,
    skrivKlasser,
    storlek,
    tolkaFel,
    tolkaKlasser,
    tomRad,
    type FelPost,
  } from '../kartrad';
  import Bekrafta from '../komponenter/Bekrafta.svelte';
  import Faktaruta from '../komponenter/Faktaruta.svelte';
  import Filval from '../komponenter/Filval.svelte';
  import Formular from '../komponenter/Formular.svelte';
  import Forhandsvisning from '../komponenter/Forhandsvisning.svelte';
  import Lagerlista from '../komponenter/Lagerlista.svelte';
  import { harLagerform, lagerText, medLager, radensLager, type LagerRad } from '../lager';
  import Oversikt from '../komponenter/Oversikt.svelte';
  import StatusPille from '../komponenter/Status.svelte';
  import { laddaLage, lagestate } from '../lage.svelte';
  import { byggRutt, lank } from '../rutt';

  type Props = { id: string | null; overlamna?: (jobb: string) => void };
  let { id, overlamna }: Props = $props();
  const startId = untrack(() => id);

  // ---- Raden ----------------------------------------------------------------------------------
  let rad = $state<Rad>(tomRad());
  let grund = $state<Rad | null>(null);
  let publicerad = $state<Karta | null>(null);
  let status = $state<Status | null>(null);
  let version = $state<number | null>(null);
  let visas = $state<'ja' | 'nej'>('ja');
  let klasstabell = $state<Klass[] | null>(tolkaKlasser(null, null));
  let laddat = $state(startId === null);
  let laddFel = $state<string | null>(null);
  const forslag = new SvelteMap<KatalogKolumn, string>();
  // Sant när den klassade filen har valts här (inte lästs ur katalogen): då föreslås klasser direkt.
  let valdNu = false;

  // Andra kartor (förslag, projekt) och silhuetterna.
  let andraRader = $state<Rad[]>([]);
  let silhuetter = $state(0);
  const andraKlara = (async () => {
    try {
      const [k, s] = await Promise.all([
        hamta<KartorSvar>('/api/kartor'),
        hamta<Record<string, Silhuett>>('/api/silhuetter').catch(() => null),
      ]);
      andraRader = k.kartor.map((x) => x.rad);
      if (s && typeof s === 'object' && Object.keys(s).length > 0) {
        anvandSilhuetter(s);
        silhuetter++;
      }
    } catch {
      // Utan andra kartor blir det färre förslag.
    }
  })();

  const idLast = $derived(!!publicerad);
  const utkast = $derived(!grund || grund.visas === 'utkast');
  const andraAn = $derived(andraRader.filter((r) => r.id !== (grund?.id ?? null)));

  const ogonblick = () => JSON.stringify($state.snapshot(rad));

  // Klasstabellen ur raden; med `medFil` får filens värden som saknar klass en rad utan namn, så att en
  // klass utan namn finns kvar (med sitt fel) också efter en sparning.
  function klasserFranRad(medFil = true): Klass[] | null {
    const k = tolkaKlasser(rad.klasser, rad.ofargade_klasser);
    return k && medFil ? medVarden(k, filer.klassad.fakta?.varden ?? []) : k;
  }

  // `skickad`: raden som den var när den skickades. Har den ändrats sedan dess står ändringarna kvar.
  function lasIn(k: KartRad, skickad?: string) {
    const behall = skickad !== undefined && ogonblick() !== skickad;
    grund = k.rad;
    status = k.status;
    version = k.version;
    if (behall) {
      rad.visas = k.rad.visas;
      return;
    }
    rad = { ...k.rad };
    visas = k.rad.visas === 'nej' ? 'nej' : 'ja';
    forslag.clear();
    valdNu = false;
    klasstabell = klasserFranRad();
  }

  async function laddaRad(radId: string, skickad?: string): Promise<boolean> {
    try {
      const s = await hamta<KartaSvar>(`/api/kartor/${encodeURIComponent(radId)}`);
      lasIn(s, skickad);
      publicerad = s.publicerad;
      laddat = true;
      return true;
    } catch (e) {
      laddFel = e instanceof ApiFel ? e.message : 'Kartan gick inte att läsa.';
      return false;
    }
  }

  // ---- Ta bort --------------------------------------------------------------------------------
  // En sparad karta kan tas bort. En publicerad försvinner också från webbplatsen när man skickar, och då
  // slutar länkar och citeringar till den att fungera; dialogen säger det och föreslår att dölja den.
  let fragaTaBort = $state(false);
  let tarBort = $state(false);
  let taBortFel = $state<string | null>(null);
  const kanTaBort = $derived(!!grund?.id);
  const arPublicerad = $derived(!!publicerad || version != null);

  async function taBort() {
    const radId = grund?.id;
    if (!radId || tarBort) return;
    tarBort = true;
    taBortFel = null;
    try {
      await andra<TaBortSvar>('POST', '/api/ta-bort', { ids: [radId], avenPublicerade: arPublicerad });
      void laddaLage();
      location.hash = lank('kartor');
    } catch (e) {
      taBortFel = e instanceof ApiFel ? e.message : 'Kartan gick inte att ta bort.';
    } finally {
      tarBort = false;
    }
  }
  onMount(() => {
    if (startId !== null) void laddaRad(startId);
  });

  // ---- Ändringar och förslag --------------------------------------------------------------------
  function andraFalt(f: KatalogKolumn, v: string | null) {
    rad[f] = v;
    forslag.delete(f);
    // Id:t följer titeln och året så länge det är ett förslag.
    if ((f === 'titel' || f === 'ar') && forslag.has('id') && !idLast) {
      rad.id = skapaId([rad.titel, rad.ar].filter(Boolean).join(' ')) || null;
    }
    if (f === 'klasser' || f === 'ofargade_klasser') klasstabell = klasserFranRad();
  }

  function andraKlasser(k: Klass[]) {
    klasstabell = k;
    const t = skrivKlasser(k);
    rad.klasser = t.klasser;
    rad.ofargade_klasser = t.ofargade;
    forslag.delete('klasser');
  }

  function foresla(f: KatalogKolumn, v: string | null | undefined, kalla: string) {
    if (v === null || v === undefined || v === '') return;
    if ((rad[f] && !forslag.has(f)) || (f === 'id' && idLast)) return;
    rad[f] = v;
    forslag.set(f, kalla);
  }

  // ---- Lagren (kolumnen lager) ---------------------------------------------------------------------
  // En karta med lager visar Lagerlista i stället för den klassade och den kontinuerliga filen. En karta
  // utan lager får dem med Lägg till lager: filerna den har blir de första lagren.
  const lagerform = $derived(harLagerform(rad));
  const lagerlista = $derived(lagerform ? radensLager(rad) : []);
  let laggTillDirekt = $state(false);
  function andraLager(l: LagerRad[]) {
    // En tom lista står kvar som [], så att kartan har lager (och kontrollen säger att ett lager behövs).
    rad.lager = lagerText(l) ?? '[]';
    forslag.delete('lager');
  }
  function tillLager() {
    const l = radensLager(rad);
    const fore = $state.snapshot(rad);
    rad = { ...medLager(fore, l), farg: fore.farg || 'hav', lager: lagerText(l) ?? '[]' };
    for (const f of ['fil_klassad', 'fil_kontinuerlig', 'klasser', 'ofargade_klasser', 'skala_kalla', 'enhet'] as const) forslag.delete(f);
    klasstabell = null;
    kandidater = [];
    laggTillDirekt = true;
  }
  // De publicerade lagren (aktuell version) vars källfil är densamma som i katalogen, per lagrets id.
  const publiceradeLager = $derived.by(() => {
    const ut = new Map<string, { kf: KartFil; upplosning: number; min?: number; max?: number }>();
    const v = publicerad?.versioner?.length ? aktuellVersion(publicerad) : null;
    if (!v || !grund) return ut;
    const fore = radensLager(grund);
    for (const p of versionensLager(v)) {
      const g = fore.find((x) => x.id === p.id);
      const nu = lagerlista.find((x) => x.id === p.id);
      if (!g?.fil || !nu?.fil || !samma(g.fil, nu.fil)) continue;
      const fri = p.typ === 'kontinuerlig' && p.skala === 1;
      ut.set(p.id, { kf: kartfil(p), upplosning: p.upplosning, ...(fri ? { min: p.min, max: p.max } : {}) });
    }
    return ut;
  });

  // ---- Filerna ----------------------------------------------------------------------------------
  const filer: Record<Roll, Fillage> = { klassad: new Fillage(), kontinuerlig: new Fillage() };
  const publicering = new Jobbkorning();
  onDestroy(() => {
    const pagaende = publicering.pagar ? publicering.jobb?.id : null;
    publicering.avsluta();
    filer.klassad.avsluta();
    filer.kontinuerlig.avsluta();
    if (pagaende) overlamna?.(pagaende);
  });

  // Klasser för filens värden: en fil som valts här får klasser direkt om raden saknar egna; annars
  // läggs bara de värden till som klasserna saknar.
  async function klasserUrFilen() {
    await andraKlara;
    // En kontinuerlig fil (till exempel en modells sannolikhet) har inga klasser: den blir kartans
    // kontinuerliga fil, och kartan publiceras utan klassad fil.
    if (
      arKontinuerlig(filer.klassad.fakta) &&
      rad.fil_klassad &&
      samma(filer.klassad.fil, rad.fil_klassad) &&
      (!rad.fil_kontinuerlig || forslag.has('fil_kontinuerlig'))
    ) {
      rad.fil_kontinuerlig = rad.fil_klassad;
      rad.fil_klassad = null;
      forslag.set('fil_kontinuerlig', 'eftersom filen är kontinuerlig');
      if (forslag.has('klasser')) {
        rad.klasser = null;
        rad.ofargade_klasser = null;
        forslag.delete('klasser');
        klasstabell = klasserFranRad(false);
      }
      kandidater = [];
      return;
    }
    const varden = filer.klassad.fakta?.varden;
    const nu = tolkaKlasser(rad.klasser, rad.ofargade_klasser);
    if (!varden?.length || !nu) return;
    const egna = !!rad.klasser?.trim();
    if (varden.every((v) => nu.some((k) => k.varde === v)) && (egna || !valdNu)) return;
    andraKlasser(foreslaKlasser(varden, egna ? nu : [], andraAn));
    forslag.set('klasser', 'ur filens värden');
  }
  $effect(() => {
    const fil = rad.fil_klassad;
    untrack(() => void filer.klassad.las(fil, klasserUrFilen));
  });
  $effect(() => {
    const fil = rad.fil_kontinuerlig;
    untrack(() => void filer.kontinuerlig.las(fil));
  });

  let kandidater = $state<string[]>([]);
  async function valjKlassad(fil: string) {
    if (samma(fil, rad.fil_klassad)) return;
    // Förslagen från förra filen gäller inte längre.
    if (forslag.has('klasser')) rad.ofargade_klasser = null;
    for (const f of [...forslag.keys()]) rad[f] = null;
    forslag.clear();
    klasstabell = klasserFranRad(false);
    rad.fil_klassad = fil;
    valdNu = true;
    kandidater = [];
    try {
      const svar = await andra<{ forslag: Forslag[] }>('POST', '/api/forslag', { filer: [fil] });
      await andraKlara;
      const s = svar.forslag[0];
      if (rad.fil_klassad !== fil || !s) return;
      foresla('titel', s.titel, 'ur filnamnet');
      foresla('id', s.id, 'ur filnamnet');
      foresla('art', s.art, 'ur filnamnet');
      foresla('livsstadium', s.livsstadium, 'ur filnamnet');
      foresla('ar', s.ar === null ? null : String(s.ar), 'ur filnamnet');
      kandidater = s.kontinuerlig;
      foresla('fil_kontinuerlig', s.kontinuerlig[0], 'med samma filnamn i en annan mapp');
      for (const [f, v] of Object.entries(foreslaFranAndra(andraAn, fil, rad.art))) foresla(f as KatalogKolumn, v, 'från andra kartor');
    } catch {
      // Förslag är bara förslag.
    }
  }

  let visaRoll = $state<Roll>('klassad');
  /** En kontinuerlig karta utan klassad fil. */
  const baraKontinuerlig = $derived(!rad.fil_klassad && !!rad.fil_kontinuerlig);
  const roll = $derived<Roll>(baraKontinuerlig ? 'kontinuerlig' : rad.fil_kontinuerlig ? visaRoll : 'klassad');

  let bladdrare = $state<Roll | null>(null);
  async function stangBladdrare() {
    const vilken = bladdrare;
    bladdrare = null;
    await tick();
    document.getElementById(vilken === 'kontinuerlig' ? 'falt-fil_kontinuerlig-knapp' : 'falt-fil_klassad')?.focus();
  }
  const mappAv = (fil: string | null) => (fil ?? '').split('/').slice(0, -1).join('/');

  // Kontroll som gränssnittet gör själv: finns alla filens värden bland klasserna?
  const klasskontroll = $derived.by((): Kontroll[] => {
    const varden = filer.klassad.fakta?.varden;
    if (!varden?.length || !klasstabell) return [];
    const saknas = varden.filter((v) => !klasstabell!.some((k) => k.varde === v && k.namn.trim()));
    if (!saknas.length) return [{ typ: 'ok', text: 'Alla värden finns bland klasserna' }];
    return [{ typ: 'fel', text: `${saknas.length === 1 ? 'Värdet' : 'Värdena'} ${saknas.join(', ')} saknar betydelse i klasserna` }];
  });
  // Förhandsvisningen av den klassade filen väntar på filens värden när raden inte har egna klasser.
  const redo = $derived(roll === 'kontinuerlig' || !!rad.klasser?.trim() || (filer.klassad.klar && samma(filer.klassad.fil, rad.fil_klassad)));
  const nyVersion = $derived.by(() => {
    if (!publicerad || !grund) return false;
    if (!lagerform) return !samma(rad.fil_klassad, grund.fil_klassad) || !samma(rad.fil_kontinuerlig, grund.fil_kontinuerlig);
    // Med lager: ett lager som är nytt, borttaget, har en annan fil eller en annan typ.
    const fore = radensLager(grund);
    return (
      fore.length !== lagerlista.length ||
      lagerlista.some((l) => !fore.some((g) => g.id === l.id && g.typ === l.typ && samma(g.fil, l.fil)))
    );
  });

  // De publicerade filerna (aktuell version) för de roller vars källfil är densamma som i katalogen. När
  // originalet inte finns på datorn visar förhandsvisningen dem, och fakta och storlek kommer från dem.
  type PubliceradFil = { kf: KartFil; upplosning: number; epsg: number; bytes: number };
  const publiceradeFiler = $derived.by((): Record<Roll, PubliceradFil | null> => {
    const v = publicerad?.versioner?.length ? aktuellVersion(publicerad) : null;
    const en = (r: Roll): PubliceradFil | null => {
      const f = v?.[r];
      const kolumn = r === 'klassad' ? 'fil_klassad' : 'fil_kontinuerlig';
      if (!f || !grund || !rad[kolumn] || !samma(rad[kolumn], grund[kolumn])) return null;
      return { kf: kartfil(f), upplosning: f.upplosning, epsg: f.epsg, bytes: f.bytes + (f.vy3006?.bytes ?? 0) };
    };
    return { klassad: en('klassad'), kontinuerlig: en('kontinuerlig') };
  });
  // Originalet hittas inte, men kartan är publicerad med samma fil: de publicerade filerna räcker.
  const utanOriginal = (r: Roll) => filer[r].fakta?.finns === false && !!publiceradeFiler[r];
  const saknadeOriginal = $derived((['klassad', 'kontinuerlig'] as const).filter((r) => (r === 'klassad' ? rad.fil_klassad : rad.fil_kontinuerlig) && utanOriginal(r)));
  const saknasText = $derived(
    saknadeOriginal.length > 1
      ? 'Originalfilerna hittas'
      : !rad.fil_kontinuerlig || !rad.fil_klassad
        ? 'Originalfilen hittas'
        : saknadeOriginal[0] === 'klassad'
          ? 'Den klassade originalfilen hittas'
          : 'Den kontinuerliga originalfilen hittas',
  );

  // ---- Kontrollen (POST /api/kontrollera) -------------------------------------------------------
  // Felen börjar med id:t som skickades (validera_rad), så det sparas med dem.
  let serverfel = $state<{ id: string | null; fel: string[] }>({ id: null, fel: [] });
  let kontrollerad = $state(false);
  let kontrollnr = 0;
  async function kontrollera(text: string) {
    const nr = ++kontrollnr;
    const r = JSON.parse(text) as Rad;
    try {
      const s = await andra<{ fel: string[] }>('POST', '/api/kontrollera', { rad: r });
      if (nr === kontrollnr) serverfel = { id: r.id, fel: s.fel };
    } catch (e) {
      if (nr === kontrollnr) serverfel = { id: r.id, fel: [e instanceof ApiFel ? e.message : 'Uppgifterna gick inte att kontrollera.'] };
    }
    if (nr === kontrollnr) kontrollerad = true;
  }
  $effect(() => {
    // Raden som den publiceras: med visas ja eller nej, inte utkast.
    const text = JSON.stringify({ ...rad, visas });
    if (!laddat) return;
    untrack(() => (kontrollerad = false));
    const t = setTimeout(() => void kontrollera(text), 300);
    return () => clearTimeout(t);
  });

  const allaFel = $derived.by((): FelPost[] => {
    const ut: FelPost[] = serverfel.fel.map((t) => tolkaFel(t, serverfel.id));
    for (const k of klasstabell ?? []) {
      if (!k.namn.trim()) ut.push({ falt: `klass-${k.varde}`, text: `Skriv vad värdet ${k.varde} betyder` });
    }
    return ut;
  });
  const felPerFalt = $derived.by(() => {
    const m = new Map<string, string[]>();
    for (const f of allaFel) if (f.falt) m.set(f.falt, [...(m.get(f.falt) ?? []), f.text]);
    return m;
  });

  // Fellänkarna: fäll ut "Fler uppgifter" om fältet ligger där. Klasstabellens första rad har id
  // falt-klasser (dit fel om klasserna i stort leder), de andra falt-klass-<värde>.
  function tillFalt(falt: string) {
    const el = document.getElementById(`falt-${falt}`) ?? (falt.startsWith('klass-') ? document.getElementById('falt-klasser') : null);
    const ruta = el?.closest('details');
    if (ruta && !ruta.open) ruta.open = true;
    el?.focus();
  }

  // ---- Spara och publicera ----------------------------------------------------------------------
  // Vad som pågår: medan kartan sparas eller publiceras är uppgifterna låsta.
  let arbete = $state<'sparar' | 'publicerar' | null>(null);
  const upptagen = $derived(arbete !== null);
  let meddelande = $state<{ typ: 'ok' | 'fel'; text: string } | null>(null);
  let varningar = $state<string[]>([]);
  let konflikt = $state<string | null>(null);
  let oversikt = $state<Oversikt>();

  async function spara(visasNu: string): Promise<boolean> {
    meddelande = null;
    konflikt = null;
    varningar = [];
    if (!rad.id?.trim()) {
      meddelande = { typ: 'fel', text: 'Kartan behöver ett id innan den kan sparas.' };
      return false;
    }
    const ut: Rad = { ...$state.snapshot(rad), visas: visasNu };
    const skickad = ogonblick();
    try {
      const svar = await andra<SparaSvar>('PUT', `/api/kartor/${encodeURIComponent(grund?.id ?? ut.id!)}`, {
        rad: ut,
        grund: grund ? $state.snapshot(grund) : null,
      });
      lasIn(svar, skickad);
      varningar = svar.meddelanden ?? [];
      // Adressen pekar på den sparade kartan, utan att vyn byts (replaceState ger ingen hashchange).
      if (startId !== svar.rad.id) history.replaceState(history.state, '', byggRutt({ vy: 'karta', id: svar.rad.id!, q: new URLSearchParams() }));
      void laddaLage();
      return true;
    } catch (e) {
      if (e instanceof ApiFel && e.status === 409) konflikt = e.message;
      else meddelande = { typ: 'fel', text: e instanceof ApiFel ? e.message : 'Kartan gick inte att spara.' };
      return false;
    }
  }

  async function sparaKnapp() {
    if (upptagen) return;
    arbete = 'sparar';
    const varUtkast = utkast;
    if (await spara(varUtkast ? 'utkast' : visas)) {
      const text = varUtkast ? 'Utkastet är sparat.' : 'Ändringarna är sparade. Publicera kartan för att de ska komma med när du skickar.';
      meddelande = { typ: 'ok', text };
    }
    arbete = null;
    await oversikt?.fokusera();
  }

  const UTFALL: Record<string, (v: number | null) => string> = {
    publicerad: (v) => `Kartan är publicerad (version ${v}). Den syns på webbplatsen när du har skickat ändringarna.`,
    uppdaterad: (v) => `Kartan är uppdaterad (version ${v}). Ändringarna syns på webbplatsen när du har skickat dem.`,
    oförändrad: () => 'Kartan var redan publicerad med de här uppgifterna.',
    dold: () => 'Kartan är dold. Den försvinner från webbplatsen när du har skickat ändringarna.',
  };

  async function publicera() {
    if (upptagen) return;
    arbete = 'publicerar';
    let sparad = false;
    try {
      if (!(await spara(visas))) return;
      sparad = true;
      const radId = rad.id!;
      const efterSpara = ogonblick();
      const { jobb } = await andra<JobbSvar>('POST', '/api/publicera', { ids: [radId] });
      // Lämnades vyn medan anropet väntade tar sidan över jobbet; här väntar vi inte på det.
      if (publicering.avslutad) return overlamna?.(jobb);
      lagestate.foljd = jobb;
      const slut = await publicering.starta(jobb);
      if (publicering.avslutad) return;
      if (slut?.tillstand === 'klar') {
        const res = ((slut.resultat as PubliceraResultat | null) ?? []).find((x) => x.id === radId);
        await laddaRad(radId, efterSpara);
        if (!res || res.status === 'fel') {
          meddelande = { typ: 'fel', text: `Kartan gick inte att publicera: ${res?.meddelande || 'okänt fel'}` };
        } else {
          meddelande = { typ: 'ok', text: (UTFALL[res.status] ?? (() => `Publiceringen gav status ${res.status}.`))(version) };
          if (res.meddelande) varningar = res.meddelande.split('\n');
        }
      } else if (slut?.tillstand === 'avbrutet') {
        meddelande = { typ: 'fel', text: 'Publiceringen avbröts.' };
      } else {
        meddelande = { typ: 'fel', text: `Kartan gick inte att publicera: ${slut?.meddelande || publicering.fel || 'okänt fel'}` };
      }
    } catch (e) {
      const text = e instanceof ApiFel ? e.message : 'okänt fel';
      meddelande = { typ: 'fel', text: sparad ? `Raden är sparad, men kartan publicerades inte: ${text}` : text };
    } finally {
      arbete = null;
      if (!publicering.avslutad) {
        void laddaLage();
        await oversikt?.fokusera();
      }
    }
  }

  async function lasInIgen() {
    if (grund?.id && (await laddaRad(grund.id))) {
      konflikt = null;
      meddelande = { typ: 'ok', text: 'Raden är inläst på nytt från Excel. Gör dina ändringar igen.' };
      await oversikt?.fokusera();
    }
  }

  const kanPublicera = $derived(
    kontrollerad && allaFel.length === 0 && !!(rad.fil_klassad || rad.fil_kontinuerlig || lagerlista.length) && !upptagen && laddat,
  );
  const rubrik = $derived(grund?.titel || grund?.id || 'Ny karta');
  const projekt = $derived([...new Set(andraRader.map((r) => r.projekt).filter((p): p is string => !!p))].sort((a, b) => a.localeCompare(b, 'sv')));
  const licenser = $derived([...new Set(andraRader.map((r) => r.licens).filter((p): p is string => !!p))]);
  const artinfo = $derived.by(() => {
    const art = rad.art?.trim().toLocaleLowerCase('sv');
    if (!art) return null;
    void silhuetter;
    const n = andraAn.filter((r) => r.art?.trim().toLocaleLowerCase('sv') === art).length;
    const liknande = liknandeArt(art);
    const tips = liknande ? ` Menar du ${liknande}? Den har en silhuett.` : '';
    const bild = silhuettFor(art) ? `Silhuett finns.${tips}` : liknande ? `Silhuett saknas.${tips}` : 'Silhuett saknas: lägg till den under Arter.';
    return n ? `Finns i ${n} ${n === 1 ? 'karta' : 'kartor'}. ${bild}` : `Ny art. ${bild}`;
  });
  const artforslag = $derived.by(() => {
    void silhuetter;
    return liknandeArt(rad.art);
  });
  const webbstorlek = (r: Roll) => (utanOriginal(r) ? publiceradeFiler[r]!.bytes : (filer[r].fakta?.webbBytes ?? 0));
  const webbBytes = $derived(webbstorlek('klassad') + (rad.fil_kontinuerlig ? webbstorlek('kontinuerlig') : 0) || null);
  const crs = $derived.by(() => {
    const f = filer.klassad.fakta;
    if (!f) return null;
    if (utanOriginal('klassad')) return crsText(publiceradeFiler.klassad!.epsg, '', false);
    return f.finns === false ? null : crsText(f.epsg, f.crs, false);
  });
  const filnamn = (fil: string) => fil.split('/').pop()!.normalize('NFC');
</script>

<nav class="smulor" aria-label="Du är här">
  <ol>
    <li><a href={lank('kartor')}>Kartor</a></li>
    <li aria-current="page">{rubrik}</li>
  </ol>
</nav>
<div class="rubrikrad">
  <h1>{rubrik}</h1>
  {#if status}<StatusPille {status} />{/if}
  {#if version}<span class="version">v{version}</span>{/if}
  {#if kanTaBort}
    <button type="button" class="knapp tabort" disabled={upptagen || tarBort} onclick={() => (fragaTaBort = true)}>Ta bort kartan</button>
  {/if}
</div>
{#if taBortFel}
  <p class="felruta" role="alert">{taBortFel}</p>
{/if}

{#if laddFel && !laddat}
  <p class="felruta" role="alert">{laddFel}</p>
  <p><a href={lank('kartor')}>Till kartlistan</a></p>
{:else if !laddat}
  <p role="status">Hämtar kartan …</p>
{:else}
  <div role="status" class="lasnotis">
    {#if arbete}
      <p class="notis">
        Uppgifterna är låsta medan kartan {arbete === 'sparar' ? 'sparas' : 'publiceras'}.{arbete === 'publicerar'
          ? ' Det kan ta några minuter. Du kan lämna sidan; förloppet visas då överst.'
          : ''}
      </p>
    {/if}
  </div>
  <div class="spalter">
    <section class="ruta filen" aria-labelledby="h-fil">
      <h2 id="h-fil">{lagerform ? 'Lager' : 'Filen'}</h2>
      {#if lagerform}
        {#if nyVersion}
          <p class="notis">Kartan får en ny version (v{nastaVersion(publicerad, version)}) när den publiceras. Den gamla versionen finns kvar.</p>
        {/if}
        <Lagerlista
          lager={lagerlista}
          fel={felPerFalt.get('lager') ?? []}
          andra={andraAn}
          publicerade={publiceradeLager}
          last={upptagen}
          {laggTillDirekt}
          startmapp={mappAv(lagerlista.find((l) => l.fil)?.fil ?? null)}
          onandra={andraLager}
        />
      {:else}
      <div class="filkort">
        <svg aria-hidden="true" viewBox="0 0 24 24"><path d="M6 3h8l4 4v14H6z M14 3v4h4" stroke="currentColor" stroke-width="1.8" fill="none" stroke-linejoin="round" /></svg>
        <div class="filtext">
          {#if rad.fil_klassad}
            <div class="filnamn">{filnamn(rad.fil_klassad)}</div>
            <div class="filinfo">
              Klassad karta{#if filer.klassad.fakta && filer.klassad.fakta.finns !== false}, {storlek(filer.klassad.fakta.bytes)}{/if}
              <span class="sokvag">{rad.fil_klassad.normalize('NFC')}</span>
            </div>
          {:else if rad.fil_kontinuerlig}
            <div class="filnamn">{filnamn(rad.fil_kontinuerlig)}</div>
            <div class="filinfo">
              Kontinuerlig karta, utan klasser{#if filer.kontinuerlig.fakta && filer.kontinuerlig.fakta.finns !== false}, {storlek(filer.kontinuerlig.fakta.bytes)}{/if}
              <span class="sokvag">{rad.fil_kontinuerlig.normalize('NFC')}</span>
            </div>
          {:else}
            <div class="filnamn">Ingen fil är vald.</div>
            <div class="filinfo">
              {lagestate.lage?.mappdialog ? 'Välj den klassade filen, på din dator eller på servern.' : 'Välj den klassade filen på den gemensamma disken.'}
            </div>
          {/if}
        </div>
        <button
          type="button"
          id="falt-fil_klassad"
          class="knapp"
          class:primar={!rad.fil_klassad && !rad.fil_kontinuerlig}
          class:ogiltig={felPerFalt.has('fil_klassad')}
          disabled={upptagen}
          aria-describedby={felPerFalt.has('fil_klassad') ? 'falt-fil_klassad-fel' : undefined}
          onclick={() => (bladdrare = 'klassad')}>{rad.fil_klassad || rad.fil_kontinuerlig ? 'Byt fil' : 'Välj fil'}</button
        >
      </div>
      {#if felPerFalt.has('fil_klassad')}
        <p class="feltext" id="falt-fil_klassad-fel">{felPerFalt.get('fil_klassad')!.join(' ')}</p>
      {/if}
      {#if nyVersion}
        <p class="notis">Kartan får en ny version (v{nastaVersion(publicerad, version)}) när den publiceras. Den gamla versionen finns kvar.</p>
      {:else if saknadeOriginal.length}
        <p class="notis" id="original-saknas">
          {saknasText} inte på den här datorn, så förhandsvisningen visar den publicerade kartan.
          Det gör inget: webbplatsen använder de publicerade filerna, så du kan ändra uppgifterna och publicera. Ska kartan få nya klassvärden eller en ny fil
          väljer du filen med Byt fil. Har du originalen kan du välja deras mapp under <a href={lank('installningar')}>Inställningar</a>.
        </p>
      {/if}
      {#if rad.fil_kontinuerlig && rad.fil_klassad}
        <fieldset class="vaxla">
          <legend>Visa i kartan</legend>
          <label><input type="radio" name="visa-roll" value="klassad" bind:group={visaRoll} /> Klassad</label>
          <label><input type="radio" name="visa-roll" value="kontinuerlig" bind:group={visaRoll} /> Kontinuerlig</label>
        </fieldset>
      {/if}
      <Forhandsvisning
        fil={roll === 'kontinuerlig' ? rad.fil_kontinuerlig : rad.fil_klassad}
        {roll}
        klasser={rad.klasser}
        ofargadeKlasser={rad.ofargade_klasser}
        skalaKalla={rad.skala_kalla}
        klasstabell={klasstabell ?? []}
        enhet={rad.enhet}
        upplosning={filer[roll].fakta?.upplosning ?? null}
        {redo}
        publicerad={publiceradeFiler[roll]}
      />
      {#each [['klassad', rad.fil_klassad], ['kontinuerlig', rad.fil_kontinuerlig]] as const as [r, fil] (r)}
        {#if fil && !utanOriginal(r)}
          <Faktaruta
            fakta={filer[r].fakta}
            jobb={filer[r].korning.jobb}
            fel={filer[r].fel}
            namn={baraKontinuerlig || (r === 'klassad' && !rad.fil_kontinuerlig) ? 'filen' : r === 'kontinuerlig' ? 'den kontinuerliga filen' : 'den klassade filen'}
            extra={r === 'klassad' ? klasskontroll : []}
            onforsok={() => void filer[r].forsok(r === 'klassad' ? klasserUrFilen : undefined)}
          />
        {/if}
      {/each}
      {#if rad.fil_klassad || rad.fil_kontinuerlig}
        <div class="fler-lager">
          <p class="under" id="fler-lager-hjalp">
            Har modellen fler kartor, till exempel en annan klassning eller osäkerhet? Lägg till dem som lager. Varje lager får
            ett eget namn och en egen färgskala.
          </p>
          <button type="button" class="knapp" aria-describedby="fler-lager-hjalp" disabled={upptagen} onclick={tillLager}>Lägg till lager</button>
        </div>
      {/if}
      {/if}
    </section>

    <section class="ruta uppgifter" aria-labelledby="h-upp">
      <h2 id="h-upp">Uppgifter</h2>
      <p class="under">Fält med förslag är ifyllda från filnamnet och från andra kartor över samma art.</p>
      <div class="formular" inert={upptagen}>
        <Formular
          {rad}
          {visas}
          fel={felPerFalt}
          {forslag}
          {idLast}
          {projekt}
          {licenser}
          {artinfo}
          {artforslag}
          klasser={klasstabell}
          filvarden={filer.klassad.fakta?.varden ?? null}
          {kandidater}
          utanFiler={lagerform}
          onandra={andraFalt}
          onvisas={(v) => (visas = v)}
          onklasser={andraKlasser}
          onvaljKontinuerlig={() => (bladdrare = 'kontinuerlig')}
          ontaBortKontinuerlig={() => {
            andraFalt('fil_kontinuerlig', null);
            visaRoll = 'klassad';
          }}
        />
      </div>
    </section>

    <aside class="ruta" aria-labelledby="oversikt-rubrik">
      <Oversikt
        bind:this={oversikt}
        {rad}
        {visas}
        fel={allaFel}
        {kontrollerad}
        klasser={klasstabell}
        {crs}
        {webbBytes}
        {silhuetter}
        {utkast}
        {upptagen}
        {kanPublicera}
        jobb={publicering.pagar ? publicering.jobb : null}
        {meddelande}
        {varningar}
        {konflikt}
        kanLasaIn={!!grund}
        onfalt={tillFalt}
        onspara={sparaKnapp}
        onpublicera={publicera}
        onavbryt={() => publicering.avbryt()}
        onlasin={lasInIgen}
      />
    </aside>
  </div>
{/if}

{#if fragaTaBort && grund}
  <Bekrafta
    rubrik="Ta bort kartan?"
    text={arPublicerad
      ? 'Kartan är publicerad. Den tas bort från webbplatsen när du skickar, och länkar och citeringar till den slutar fungera. Vill du bara att den inte ska synas, välj Nej under Visas på webbplatsen och publicera i stället. Dina rasterfiler rörs inte. Det går inte att ångra.'
      : 'Raden tas bort ur katalogen. Dina rasterfiler rörs inte. Det går inte att ångra.'}
    lista={[grund.titel ?? grund.id!]}
    ja={arPublicerad ? 'Ta bort, även från webbplatsen' : 'Ta bort'}
    nej="Avbryt"
    onja={() => {
      fragaTaBort = false;
      void taBort();
    }}
    onnej={() => (fragaTaBort = false)}
  />
{/if}

{#if bladdrare}
  <Filval
    rubrik={bladdrare === 'klassad' ? 'Välj den klassade filen' : 'Välj den kontinuerliga filen'}
    start={mappAv(bladdrare === 'klassad' ? rad.fil_klassad : (rad.fil_kontinuerlig ?? rad.fil_klassad))}
    onvalj={([fil]) => {
      if (bladdrare === 'klassad') void valjKlassad(fil);
      else andraFalt('fil_kontinuerlig', fil);
    }}
    onstang={stangBladdrare}
  />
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
  .rubrikrad {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 12px;
    margin-bottom: 18px;
  }
  h1 {
    margin: 0;
    font-size: 2rem;
    font-weight: 400;
  }
  .version {
    color: var(--dampad);
  }
  .tabort {
    margin-left: auto;
  }
  .lasnotis .notis {
    margin-bottom: 14px;
  }
  .spalter {
    display: grid;
    grid-template-columns: minmax(300px, 400px) minmax(0, 1fr) minmax(300px, 380px);
    gap: 20px;
    align-items: start;
  }
  .ruta {
    min-width: 0;
    padding: 16px;
    border: 1px solid var(--kortkant);
    border-radius: 4px;
    background: var(--yta);
  }
  .filen {
    display: flex;
    flex-direction: column;
    gap: 14px;
  }
  .uppgifter {
    padding: 16px 20px 20px;
  }
  h2 {
    margin: 0;
    font-size: 1.1875rem;
    font-weight: 500;
  }
  .uppgifter h2 {
    margin-bottom: 4px;
  }
  .under {
    margin: 0 0 6px;
    font-size: 0.875rem;
    color: var(--dampad);
  }
  .filkort {
    display: flex;
    gap: 10px;
    align-items: center;
    padding: 10px 12px;
    border-radius: 4px;
    background: var(--sida);
    color: var(--tema-mork);
  }
  .filkort > svg {
    flex: none;
    width: 22px;
    height: 22px;
  }
  .filtext {
    flex: 1;
    min-width: 0;
  }
  .filnamn {
    font-weight: 500;
    color: var(--text);
    overflow-wrap: anywhere;
  }
  .filinfo {
    font-size: 0.8125rem;
    color: var(--dampad);
  }
  .sokvag {
    display: block;
    overflow-wrap: anywhere;
  }
  .filkort .knapp.ogiltig {
    border: 2px solid var(--fel);
  }
  .fler-lager {
    display: flex;
    flex-direction: column;
    align-items: flex-start;
    gap: 8px;
    margin-top: 14px;
    padding-top: 12px;
    border-top: 1px solid var(--kortkant);
  }
  .feltext {
    margin: 0;
    font-size: 0.875rem;
    color: var(--fel);
  }
  .vaxla {
    display: flex;
    flex-wrap: wrap;
    gap: 6px 16px;
    margin: 0;
    padding: 0;
    border: 0;
  }
  .vaxla legend {
    float: left;
    margin-right: 8px;
    padding: 0;
    color: var(--dampad);
    font-size: 0.875rem;
    line-height: 1.6rem;
  }
  .vaxla label {
    display: inline-flex;
    gap: 6px;
    align-items: center;
  }
  .vaxla input {
    width: 18px;
    height: 18px;
    margin: 0;
    accent-color: var(--tema);
  }
  @media (max-width: 1100px) {
    .spalter {
      grid-template-columns: minmax(0, 1fr);
    }
  }
</style>
