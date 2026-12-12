<script lang="ts">
  // Ny omgång (Red-Omgang), i fyra steg: välj filer (flera, eller alla i en mapp), fyll i de gemensamma
  // uppgifterna en gång, uppgifterna per karta i en tabell och Kontrollera och publicera.
  // - Ett anrop ger förslagen ur filnamnen (POST /api/forslag), och ett jobb gör miniatyrerna
  //   (POST /api/miniatyrer); de dyker upp när jobbet har dem. Fakta om filerna (filfakta, för filens
  //   kontroll och värden) läses i en kö, högst tre åt gången, och serverns kontroll av raderna
  //   (POST /api/kontrollera) högst fyra åt gången, 300 ms efter den senaste ändringen.
  // - En karta i taget visas större, och först då görs en full förhandsvisning (som för en karta).
  // - "Fyll i från Excel" laddar upp en tabell (POST /api/excel); dess värden går före förslagen.
  // - "Publicera N kartor" sparar varje rad (PUT /api/kartor/:id) och publicerar de rader som klarar
  //   kontrollen med ett jobb (POST /api/publicera); övriga sparas som utkast. Ett fel på en rad stoppar
  //   inte de andra, och utfallet visas per karta.
  // Omgången ligger på modulnivå (omgang.svelte.ts), så den finns kvar om man går till en annan vy och
  // tillbaka. Medan kartorna sparas och publiceras är uppgifterna låsta. Raderna ersätts aldrig av det
  // servern svarar (bara grunden, statusen och versionen), så en ändring under tiden står kvar. Lämnar man
  // vyn medan publiceringen pågår tar sidans jobbrad över jobbet (`overlamna`); raderna som publiceras
  // lämnar då omgången, och de andra står kvar med sitt utfall. De gemensamma klasserna får en rad utan
  // namn för varje värde i filerna som saknar klass, och Publicera väntar tills värdet har fått ett namn.
  // Väljer man andra filer behålls raderna för filerna som är kvar; försvinner en rad med egna uppgifter
  // eller ett sparat utkast frågar verktyget först.
  import { onDestroy, tick, untrack } from 'svelte';
  import { SvelteMap } from 'svelte/reactivity';
  import { anvandSilhuetter, liknandeArt, silhuettFor, type Silhuett } from '../../lib/arter';
  import type { Klass } from '../../lib/katalog';
  import {
    ApiFel,
    andra,
    hamta,
    type Forslag,
    type Jobb,
    type JobbSvar,
    type KartorSvar,
    type KatalogKolumn,
    type MiniatyrResultat,
    type PubliceraResultat,
    type Rad,
    type SparaSvar,
  } from '../api';
  import { Fillage } from '../fillage.svelte';
  import { Jobbkorning } from '../jobb.svelte';
  import { foreslaKlasser, klasstext, mappAv, medVarden, skrivKlasser, tolkaKlasser, tomRad, uppraknat } from '../kartrad';
  import { lagerNamnUrFil, lagerNyckel, typUrFakta, type LagerInst } from '../lager';
  import Omgangslager, { type Lagernyckel } from '../komponenter/Omgangslager.svelte';
  import Bekrafta from '../komponenter/Bekrafta.svelte';
  import Filval from '../komponenter/Filval.svelte';
  import Formular from '../komponenter/Formular.svelte';
  import Jobbrad from '../komponenter/Jobbrad.svelte';
  import Omgangsfot from '../komponenter/Omgangsfot.svelte';
  import Omgangstabell from '../komponenter/Omgangstabell.svelte';
  import Omgangsvald from '../komponenter/Omgangsvald.svelte';
  import Raddialog from '../komponenter/Raddialog.svelte';
  import Steg from '../komponenter/Steg.svelte';
  import { laddaLage, lagestate } from '../lage.svelte';
  import {
    GEMENSAMMA,
    Ko,
    artensUppgifter,
    bedom,
    bortvalda,
    ejPublicerade,
    filnyckel,
    franForslag,
    fyllFranExcel,
    gemensammaForslag,
    gemensammaVarden,
    arKontinuerlig,
    idFel,
    kartor,
    nyRad,
    obenamnda,
    rakna,
    sammanstall,
    slaIhop,
    slaIhopModeller,
    friForGruppering,
    laggTillSomLager,
    delaUt,
    visningsnamn,
    type Omgangsrad,
    type Radvy,
    type Utfall,
  } from '../omgang';
  import { omgang } from '../omgang.svelte';
  import { lank } from '../rutt';
  import { PUBLICERINGSTEXT } from '../text';

  type Props = { overlamna?: (jobb: string) => void };
  let { overlamna }: Props = $props();

  const XLSX = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
  const STEG = ['Välj filer', 'Gemensamma uppgifter', 'Uppgifter per karta', 'Kontrollera och publicera'];
  let borta = false;

  // ---- Andra kartor och silhuetterna ---------------------------------------------------------------
  let andraRader = $state<Rad[]>([]);
  let silhuetter = $state(0);
  const andraKlara = (async () => {
    try {
      const [k, s] = await Promise.all([hamta<KartorSvar>('/api/kartor'), hamta<Record<string, Silhuett>>('/api/silhuetter').catch(() => null)]);
      andraRader = k.kartor.map((x) => x.rad);
      if (s && typeof s === 'object' && Object.keys(s).length > 0) {
        anvandSilhuetter(s);
        silhuetter++;
      }
    } catch {
      // Utan andra kartor blir det färre förslag.
    }
  })();
  const arter = $derived(artensUppgifter(andraRader));
  const katalogIds = $derived(new Set(andraRader.map((r) => r.id).filter((x): x is string => !!x)));
  const projekt = $derived([...new Set(andraRader.map((r) => r.projekt).filter((p): p is string => !!p))].sort((a, b) => a.localeCompare(b, 'sv')));
  const licenser = $derived([...new Set(andraRader.map((r) => r.licens).filter((p): p is string => !!p))]);

  const KONTINUERLIGA_TEXT =
    'Har du bara kontinuerliga filer (till exempel sannolikheter från en modell) väljer du dem här. Verktyget känner igen dem och publicerar dem som kontinuerliga kartor utan klasser.';
  const LAGER_TEXT =
    'Har modellen flera filer för varje art (till exempel klassade kartor, sannolikheter och osäkerhet) väljer du alla. Filer som enligt filnamnet gäller samma art (och samma livsstadium, område och år) blir en karta med ett lager per fil, och i nästa steg namnger du lagren och väljer färgskala för dem.';

  // ---- De gemensamma uppgifterna -----------------------------------------------------------------
  // Förslag från andra kartor i samma mapp fyller fält som är tomma eller fortfarande förslag.
  function foreslaGemensamt() {
    const f = gemensammaForslag(
      andraRader,
      omgang.rader.map((r) => r.fil),
    );
    for (const [k, v] of Object.entries(f) as [KatalogKolumn, string][]) {
      if (k === 'ofargade_klasser') continue;
      if (omgang.gemensamt[k] && !omgang.gemForslag.includes(k)) continue;
      omgang.gemensamt[k] = v;
      if (!omgang.gemForslag.includes(k)) omgang.gemForslag.push(k);
      if (k === 'klasser') {
        omgang.gemensamt.ofargade_klasser = f.ofargade_klasser ?? null;
        omgang.gemKlasser = tolkaKlasser(v, f.ofargade_klasser ?? null);
      }
    }
  }
  function andraGemensamt(f: KatalogKolumn, v: string | null) {
    omgang.gemensamt[f] = v;
    omgang.gemForslag = omgang.gemForslag.filter((x) => x !== f);
    if (f === 'klasser' || f === 'ofargade_klasser') omgang.gemKlasser = tolkaKlasser(omgang.gemensamt.klasser ?? null, omgang.gemensamt.ofargade_klasser ?? null);
  }
  function andraGemKlasser(k: Klass[]) {
    omgang.gemKlasser = k;
    const t = skrivKlasser(k);
    omgang.gemensamt.klasser = t.klasser;
    omgang.gemensamt.ofargade_klasser = t.ofargade;
    omgang.gemForslag = omgang.gemForslag.filter((x) => x !== 'klasser');
  }
  const gemRad = $derived({ ...tomRad(), ...omgang.gemensamt } as Rad);
  const gemForslag = $derived(new Map(omgang.gemForslag.map((f) => [f, 'från andra kartor'])));
  const gemFel = $derived(new Map((omgang.gemKlasser ?? []).filter((k) => !k.namn.trim()).map((k) => [`klass-${k.varde}`, [`Skriv vad värdet ${k.varde} betyder`]])));
  const gemKlasstext = $derived.by(() => {
    const k = tolkaKlasser(omgang.gemensamt.klasser ?? null, omgang.gemensamt.ofargade_klasser ?? null);
    return k ? klasstext(k) : (omgang.gemensamt.klasser ?? null);
  });

  // ---- Filerna -------------------------------------------------------------------------------------
  const faktako = new Ko(3);
  const fillagen = new SvelteMap<string, Fillage>();
  // Filer som redan har lästs om efter ett fel.
  const omlasta = new Set<string>();
  function lasFakta(fil: string) {
    const n = filnyckel(fil);
    if (omgang.fakta.has(n) || fillagen.has(n)) return;
    const f = new Fillage();
    fillagen.set(n, f);
    faktako.lagg(n, () =>
      f.las(fil, () => {
        if (borta) return;
        // Ett fel kan vara tillfälligt (till exempel när många jobb startar på en gång i början av en
        // omgång): filen läses en gång till innan felet visas.
        if (f.fel && !omlasta.has(n)) {
          omlasta.add(n);
          fillagen.delete(n);
          queueMicrotask(() => lasFakta(fil));
          return;
        }
        omgang.fakta.set(n, { fakta: f.fakta, fel: f.fel });
      }),
    );
  }
  // Läser en fil i omgången igen (radens fil eller ett lagers).
  function forsokFakta(n: string) {
    const fil = omgang.rader.flatMap((x) => [x.fil, ...x.lagerfiler]).find((f) => filnyckel(f) === n);
    if (!fil) return;
    omgang.fakta.delete(n);
    fillagen.get(n)?.avsluta();
    fillagen.delete(n);
    lasFakta(fil);
    faktako.forst(n);
  }

  // Miniatyrerna: ett jobb för alla filer som saknar en. Ett jobb som pågick när vyn lämnades följs igen.
  const mini = new Jobbkorning();
  let miniPagar = false;
  function laggMiniatyrer(resultat: unknown, begarda: string[]) {
    const res = (resultat && typeof resultat === 'object' ? resultat : {}) as MiniatyrResultat;
    const ny = { ...omgang.miniatyrer };
    for (const [k, v] of Object.entries(res)) ny[filnyckel(k)] = typeof v === 'string' ? v : null;
    for (const f of begarda) if (!(filnyckel(f) in ny)) ny[filnyckel(f)] = null;
    omgang.miniatyrer = ny;
  }
  async function gorMiniatyrer() {
    if (miniPagar || borta) return;
    miniPagar = true;
    try {
      for (;;) {
        let id = omgang.miniatyrjobb;
        let begarda: string[] = [];
        if (!id) {
          begarda = omgang.rader.map((r) => r.fil).filter((f) => !(filnyckel(f) in omgang.miniatyrer));
          if (!begarda.length) return;
          id = (await andra<JobbSvar>('POST', '/api/miniatyrer', { filer: begarda })).jobb;
          omgang.miniatyrjobb = id;
        }
        if (borta) return;
        omgang.miniatyrfel = null;
        const slut = await mini.starta(id);
        if (borta) return;
        omgang.miniatyrjobb = null;
        if (slut?.tillstand === 'klar') {
          laggMiniatyrer(slut.resultat, begarda);
          continue;
        }
        omgang.miniatyrfel =
          slut?.tillstand === 'avbrutet' ? 'Miniatyrerna avbröts.' : `Miniatyrerna gick inte att göra: ${slut?.meddelande || mini.fel || 'okänt fel'}`;
        laggMiniatyrer(null, omgang.rader.map((r) => r.fil));
        return;
      }
    } catch (e) {
      omgang.miniatyrjobb = null;
      omgang.miniatyrfel = `Miniatyrerna gick inte att göra: ${e instanceof ApiFel ? e.message : 'okänt fel'}`;
      laggMiniatyrer(null, omgang.rader.map((r) => r.fil));
    } finally {
      miniPagar = false;
    }
  }
  // Medan jobbet pågår visas de miniatyrer det redan har gjort, om jobbet ger dem.
  const delvis = $derived.by((): Record<string, string | null> => {
    const j = mini.jobb;
    if (j?.tillstand !== 'pagar' || !j.resultat || typeof j.resultat !== 'object') return {};
    return Object.fromEntries(Object.entries(j.resultat as MiniatyrResultat).map(([k, v]) => [filnyckel(k), v]));
  });

  // Förslagen ur filnamnen för nya rader.
  async function hamtaForslag(filer: string[]) {
    if (!filer.length) return;
    try {
      const svar = await andra<{ forslag: Forslag[] }>('POST', '/api/forslag', { filer });
      for (const s of svar.forslag) {
        const r = omgang.rader.find((x) => filnyckel(x.fil) === filnyckel(s.fil));
        if (r) Object.assign(r, franForslag(s));
      }
    } catch {
      // Förslag är bara förslag.
    }
  }

  async function valjFiler(valda: string[]) {
    const unika = valda.filter((f, i) => valda.findIndex((g) => filnyckel(g) === filnyckel(f)) === i);
    const valdaNycklar = new Set(unika.map(filnyckel));
    const gamla = new Map(omgang.rader.map((r) => [filnyckel(r.fil), r]));
    // En rad med egna uppgifter behåller sina lagerfiler (de som fortfarande är valda); de blir inga egna
    // rader. Vill användaren ha varje fil som en egen karta blir alla filer egna rader.
    const behallna = new Set<string>();
    for (const r of omgang.rader) {
      if (omgang.utanLager || friForGruppering(r) || !valdaNycklar.has(filnyckel(r.fil))) continue;
      for (const f of r.lagerfiler) if (valdaNycklar.has(filnyckel(f))) behallna.add(filnyckel(f));
    }
    const egna = unika.filter((f) => !behallna.has(filnyckel(f)));
    const nya = egna.filter((f) => !gamla.has(filnyckel(f)));
    omgang.rader = egna.map((f) => {
      const g = gamla.get(filnyckel(f));
      return g ? { ...g, lagerfiler: g.lagerfiler.filter((x) => behallna.has(filnyckel(x))) } : nyRad(f);
    });
    if (omgang.vald && !omgang.rader.some((r) => filnyckel(r.fil) === omgang.vald)) omgang.vald = null;
    if (omgang.steg === 1) omgang.steg = 2;
    for (const f of unika) lasFakta(f);
    void gorMiniatyrer();
    await hamtaForslag(nya);
    // Filer från samma modell (binary och wmean för samma art) blir en karta med ett lager per fil. En fil
    // som är en annan rads kontinuerliga fil i en annan mapp blir ingen egen karta.
    omgang.rader = slaIhop(omgang.utanLager ? omgang.rader : slaIhopModeller(omgang.rader));
    if (omgang.vald && !omgang.rader.some((r) => filnyckel(r.fil) === omgang.vald)) omgang.vald = null;
    await andraKlara;
    foreslaGemensamt();
  }

  // Filer från samma modell som en karta med lager, eller varje fil som en egen karta.
  const allaFiler = () => omgang.rader.flatMap((r) => [r.fil, ...r.lagerfiler]);
  const harLager = $derived(omgang.rader.some((r) => r.lagerfiler.length > 0));
  function bytLager(lager: boolean) {
    omgang.utanLager = !lager;
    // Bocken gäller alla kartor: också de där filerna var valda för hand grupperas om (eller delas upp).
    for (const r of omgang.rader) r.fastaLager = false;
    void valjFiler(allaFiler());
  }

  // Fortsätter där omgången var när vyn visas igen.
  for (const r of omgang.rader) for (const f of [r.fil, ...r.lagerfiler]) lasFakta(f);
  if (omgang.rader.length) void gorMiniatyrer();

  // ---- Raderna -------------------------------------------------------------------------------------
  const miniatyrFor = (n: string) => (n in omgang.miniatyrer ? omgang.miniatyrer[n] : n in delvis ? delvis[n] : undefined);
  const jsonFor = (rad: Rad) => JSON.stringify({ ...rad, visas: 'ja' });

  const vyer = $derived.by((): Radvy[] => {
    void silhuetter;
    const namn = visningsnamn(omgang.rader.map((r) => r.fil));
    const delar = omgang.rader.map((r, i) => ({
      r,
      nyckel: filnyckel(r.fil),
      namn: namn[i],
      ...sammanstall(omgang.gemensamt, r, arter, omgang.gemForslag, arKontinuerlig(omgang.fakta.get(filnyckel(r.fil))?.fakta) === true, {
        inst: omgang.lagerinst,
        fakta: (fil) => omgang.fakta.get(filnyckel(fil))?.fakta,
      }),
    }));
    const idf = idFel(
      delar.map((d) => ({ id: d.rad.id, grundId: d.r.grund?.id ?? null })),
      katalogIds,
    );
    return delar.map((d, i) => ({
      ...d,
      bedomning: bedom({
        rad: d.rad,
        server: omgang.kontroll.get(d.nyckel) ?? null,
        fakta: omgang.fakta.get(d.nyckel) ?? null,
        silhuett: !!silhuettFor(d.rad.art),
        idfel: idf[i],
        lagerfakta: (fil) => omgang.fakta.get(filnyckel(fil)) ?? null,
      }),
      miniatyr: miniatyrFor(d.nyckel),
    }));
  });
  const antal = $derived(rakna(vyer.map((v) => v.bedomning)));

  // Filernas värden för raderna som använder de gemensamma klasserna. Ett värde utan klass får en rad
  // utan namn bland de gemensamma klasserna (aldrig ett påhittat namn), och Publicera väntar tills det
  // har fått ett namn. Utan inskrivna klasser är tabellen från början standardklasserna (5 Viktigt och
  // 10 Mycket viktigt, som en tom klasstext betyder) eller förslaget från andra kartor: de som inte finns
  // i filerna tas bort. En klass som
  // inte finns i filerna går också att ta bort för hand (Formular).
  const anvandaVarden = $derived(
    gemensammaVarden(
      vyer.map((v) => ({
        // En kontinuerlig fil har inga klasser.
        varden: v.rad.fil_klassad ? (omgang.fakta.get(v.nyckel)?.fakta?.varden ?? null) : null,
        egnaKlasser: v.kalla.klasser === 'excel' || v.kalla.klasser === 'egen',
      })),
    ),
  );
  $effect(() => {
    const varden = anvandaVarden;
    // Också när klasserna byts (till exempel mot förslaget från andra kartor, som kommer efter filerna).
    const k = omgang.gemKlasser;
    untrack(() => {
      if (!k || !varden.length) return;
      // Inskrivna klasser behålls; standardklasserna och förslag från andra kartor bara för filernas värden.
      const forslaget = omgang.gemForslag.includes('klasser');
      const egna = !!omgang.gemensamt.klasser?.trim() && !forslaget;
      const bas = egna ? k : k.filter((x) => varden.includes(x.varde));
      const ny = medVarden(bas, varden);
      if (ny === k) return;
      omgang.gemKlasser = ny;
      if (forslaget && bas.length !== k.length) {
        const t = skrivKlasser(ny);
        omgang.gemensamt.klasser = t.klasser;
        omgang.gemensamt.ofargade_klasser = t.ofargade;
      }
    });
  });
  const utanNamn = $derived(obenamnda(omgang.gemKlasser, anvandaVarden));
  const vardena = (v: number[]) => `${v.length === 1 ? 'värdet' : 'värdena'} ${uppraknat(v.map(String))}`;
  const klassfel = $derived(utanNamn.length ? `Skriv vad ${vardena(utanNamn)} betyder under Gemensamt för alla innan kartorna publiceras.` : null);
  const vantande = $derived(vyer.filter((v) => omgang.kontroll.get(v.nyckel)?.text !== jsonFor(v.rad) || !omgang.fakta.has(v.nyckel)).length);

  // ---- Lagren (modeller med flera filer) -----------------------------------------------------------
  const allaLager = $derived(omgang.rader.length > 0 && omgang.rader.every((r) => r.lagerfiler.length > 0));
  const antalMedLager = $derived(omgang.rader.filter((r) => r.lagerfiler.length > 0).length);
  const lagernycklar = $derived.by((): Lagernyckel[] => {
    const m = new Map<string, { forslag: string; filer: string[] }>();
    for (const r of omgang.rader) {
      if (!r.lagerfiler.length) continue;
      const filer = [r.fil, ...r.lagerfiler];
      for (const fil of filer) {
        const k = lagerNyckel(fil, filer);
        const post = m.get(k) ?? { forslag: lagerNamnUrFil(fil, filer), filer: [] };
        post.filer.push(fil);
        m.set(k, post);
      }
    }
    return [...m.entries()].map(([nyckel, { forslag, filer }]) => {
      const fakta = filer.map((f) => omgang.fakta.get(filnyckel(f))?.fakta).filter((f) => !!f);
      const typer = fakta.map(typUrFakta).filter((t) => !!t);
      // Ett lager är klassat bara när alla dess filer är det; en fil med andra värden gör det kontinuerligt.
      const typ = !typer.length ? null : typer.some((t) => t.typ === 'kontinuerlig') ? 'kontinuerlig' : 'klassad';
      const enhet = typer.some((t) => t.enhet) ? 'värde' : null;
      const varden = typ === 'klassad' ? [...new Set(fakta.flatMap((f) => f.varden ?? []))].sort((a, b) => a - b) : [];
      return { nyckel, forslag, antal: filer.length, typ, enhet, varden };
    });
  });
  function andraLager(nyckel: string, del: LagerInst) {
    omgang.lagerinst[nyckel] = { ...omgang.lagerinst[nyckel], ...del };
  }
  // Ett klassat lager får egna klasser när filernas värden är lästa: de gemensamma klasserna och namnen
  // från andra kartor för samma värden.
  $effect(() => {
    const nycklar = lagernycklar;
    untrack(() => {
      for (const n of nycklar) {
        if (n.typ !== 'klassad' || !n.varden.length || omgang.lagerinst[n.nyckel]?.klasser !== undefined) continue;
        const gem = tolkaKlasser(omgang.gemensamt.klasser ?? null, omgang.gemensamt.ofargade_klasser ?? null) ?? [];
        const t = skrivKlasser(foreslaKlasser(n.varden, gem.filter((k) => n.varden.includes(k.varde)), andraRader));
        andraLager(n.nyckel, { klasser: t.klasser, ofargade_klasser: t.ofargade });
      }
    });
  });
  // Lagrens fält visas per lager; de gemensamma fälten för filer och klasser gäller bara kartor med en fil.
  const LAGERFALT: readonly KatalogKolumn[] = ['skala_kalla', 'enhet', 'klasser', 'ofargade_klasser', 'farg'];
  const gemensammaFalt = $derived(allaLager ? GEMENSAMMA.filter((f) => !LAGERFALT.includes(f)) : GEMENSAMMA);

  function andraRad(n: string, f: KatalogKolumn, v: string | null) {
    const r = omgang.rader.find((x) => filnyckel(x.fil) === n);
    if (r) r.egna[f] = v;
  }

  // Serverns kontroll: varje rad vars innehåll har ändrats sedan den kontrollerades, 300 ms efter den
  // senaste ändringen. En rad som redan kontrolleras med samma innehåll skickas inte igen.
  const kontrollko = new Ko(4);
  const skickat = new Map<string, string>();
  async function kontrollera(n: string) {
    const v = vyer.find((x) => x.nyckel === n);
    if (!v) return;
    const text = jsonFor(v.rad);
    if (omgang.kontroll.get(n)?.text === text || skickat.get(n) === text) return;
    skickat.set(n, text);
    try {
      const s = await andra<{ fel: string[] }>('POST', '/api/kontrollera', { rad: JSON.parse(text) });
      omgang.kontroll.set(n, { text, id: v.rad.id, fel: s.fel });
    } catch (e) {
      omgang.kontroll.set(n, { text, id: v.rad.id, fel: [e instanceof ApiFel ? e.message : 'Uppgifterna gick inte att kontrollera.'] });
    } finally {
      if (skickat.get(n) === text) skickat.delete(n);
    }
  }
  $effect(() => {
    if (omgang.steg < 3) return;
    const behov = vyer.filter((v) => omgang.kontroll.get(v.nyckel)?.text !== jsonFor(v.rad) && skickat.get(v.nyckel) !== jsonFor(v.rad)).map((v) => v.nyckel);
    if (!behov.length) return;
    const t = setTimeout(() => {
      for (const n of behov) kontrollko.lagg(n, () => kontrollera(n));
    }, 300);
    return () => clearTimeout(t);
  });

  // ---- Den valda kartan ------------------------------------------------------------------------------
  const plats = $derived(vyer.findIndex((v) => v.nyckel === omgang.vald));
  const valdVy = $derived(plats >= 0 ? vyer[plats] : null);

  // Användaren väljer själv vilka filer som hör ihop: en annan karta i omgången (inte ett sparat utkast)
  // blir lager i den valda, eller ett lager blir en egen karta.
  const andraKartor = $derived(
    valdVy
      ? vyer
          .filter((v) => v.nyckel !== valdVy.nyckel && v.r.grund === null)
          .map((v) => ({ nyckel: v.nyckel, namn: v.r.lagerfiler.length ? `${v.namn} (och ${v.r.lagerfiler.length} lager till)` : v.namn }))
      : [],
  );
  function laggTillLager(fran: string) {
    if (!valdVy) return;
    omgang.rader = laggTillSomLager(omgang.rader, valdVy.nyckel, fran);
  }
  async function delaUtLager(fil: string) {
    if (!valdVy) return;
    omgang.rader = delaUt(omgang.rader, valdVy.nyckel, fil);
    void gorMiniatyrer();
    await hamtaForslag([fil]);
  }
  function valj(n: string) {
    omgang.vald = n;
    faktako.forst(n);
  }
  let dialogOppen = $state(false);
  async function stangDialog() {
    dialogOppen = false;
    await tick();
    document.getElementById('omgang-alla')?.focus();
  }
  const artinfo = $derived.by(() => {
    const art = valdVy?.rad.art?.trim().toLocaleLowerCase('sv');
    if (!art) return null;
    void silhuetter;
    const n = andraRader.filter((r) => r.art?.trim().toLocaleLowerCase('sv') === art).length;
    const liknande = liknandeArt(art);
    const tips = liknande ? ` Menar du ${liknande}? Den har en silhuett.` : '';
    const bild = silhuettFor(art) ? `Silhuett finns.${tips}` : liknande ? `Silhuett saknas.${tips}` : 'Silhuett saknas: lägg till den under Arter.';
    return n ? `Finns i ${n} ${n === 1 ? 'karta' : 'kartor'}. ${bild}` : `Ny art. ${bild}`;
  });
  const artforslag = $derived.by(() => {
    void silhuetter;
    return liknandeArt(valdVy?.rad.art);
  });

  // ---- Stegen ----------------------------------------------------------------------------------------
  // Filvalet som är öppet: välja filerna (ersätter omgångens) eller lägga till filer. Datorns filfönster
  // väljer bara filer i en mapp i taget, så filer i andra mappar läggs till efteråt.
  let bladdrare = $state<'valj' | 'laggTill' | null>(null);
  const filfonster = $derived(!!lagestate.lage?.mappdialog);
  let valdes = false;
  // Filerna som valdes i bläddraren, när några rader med egna uppgifter skulle försvinna: verktyget frågar först.
  let fragaBort = $state<{ filer: string[]; bort: Omgangsrad[] } | null>(null);
  function begarFiler(filer: string[]) {
    const bort = bortvalda(omgang.rader, filer);
    if (bort.length) fragaBort = { filer, bort };
    else void valjFiler(filer);
  }
  async function svaraBort(taBort: boolean) {
    const fraga = fragaBort;
    fragaBort = null;
    if (taBort && fraga) await valjFiler(fraga.filer);
    await tick();
    document.getElementById(taBort ? 'h-steg2' : 'omgang-andra-filer')?.focus();
  }
  async function stangBladdrare() {
    const vilken = bladdrare;
    bladdrare = null;
    await tick();
    if (fragaBort) return;
    if (valdes) document.getElementById('h-steg2')?.focus();
    else document.getElementById(omgang.steg === 1 ? 'omgang-valj' : vilken === 'laggTill' ? 'omgang-lagg-till' : 'omgang-andra-filer')?.focus();
    valdes = false;
  }
  async function gaTill(steg: 2 | 3, fokus: string) {
    omgang.steg = steg;
    await tick();
    document.getElementById(fokus)?.focus();
  }

  // ---- Fyll i från Excel -----------------------------------------------------------------------------
  let excelInput = $state<HTMLInputElement | null>(null);
  let excelFel = $state<string | null>(null);
  let laddarExcel = $state(false);
  async function lasExcel(e: Event & { currentTarget: HTMLInputElement }) {
    const fil = e.currentTarget.files?.[0];
    e.currentTarget.value = '';
    if (!fil) return;
    excelFel = null;
    laddarExcel = true;
    try {
      const svar = await hamta<{ rader: Rad[] }>('/api/excel', { method: 'POST', body: fil, headers: { 'Content-Type': fil.type || XLSX } });
      const ut = fyllFranExcel(omgang.rader, svar.rader);
      omgang.rader = ut.rader;
      omgang.excel = { ifyllda: ut.ifyllda, okanda: ut.okanda };
    } catch (err) {
      excelFel = `Tabellen gick inte att läsa: ${err instanceof ApiFel ? err.message : 'okänt fel'}`;
    } finally {
      laddarExcel = false;
    }
  }

  // ---- Spara och publicera ---------------------------------------------------------------------------
  const publicering = new Jobbkorning();
  let varningar = $state<string[]>([]);
  let sparning = $state<{ klara: number; antal: number } | null>(null);
  let fot = $state<Omgangsfot>();
  const upptagen = $derived(omgang.arbete !== null);
  const sparjobb = $derived<Jobb | null>(
    sparning
      ? { id: 'spara', typ: 'spara', tillstand: 'pagar', andel: sparning.klara / sparning.antal, meddelande: `Sparar karta ${sparning.klara + 1} av ${sparning.antal}`, resultat: null }
      : null,
  );
  const text = (e: unknown) => (e instanceof ApiFel ? e.message : 'okänt fel');
  // Raderna (filnycklar) som har lämnats till publiceringsjobbet.
  let publiceras = new Set<string>();

  /**
   * Sidans jobbrad tar över publiceringen. Raderna som publiceras lämnar omgången (jobbraden visar hur
   * det gick för dem); övriga står kvar med sitt utfall, så att inget som inte gick att spara försvinner.
   */
  function lamnaOver(jobb: string) {
    overlamna?.(jobb);
    const kvar = ejPublicerade(omgang.rader, omgang.utfall ?? [], publiceras);
    if (!kvar.rader.length) {
      omgang.nollstall();
      return;
    }
    omgang.rader = kvar.rader;
    omgang.utfall = kvar.utfall.length ? kvar.utfall : null;
    if (omgang.vald && publiceras.has(omgang.vald)) omgang.vald = null;
    omgang.arbete = null;
  }

  async function uppdateraStatus() {
    try {
      const k = await hamta<KartorSvar>('/api/kartor');
      andraRader = k.kartor.map((x) => x.rad);
      const per = new Map(k.kartor.map((x) => [x.rad.id, x]));
      for (const r of omgang.rader) {
        const x = r.grund?.id ? per.get(r.grund.id) : undefined;
        if (x) {
          r.status = x.status;
          r.version = x.version;
        }
      }
    } catch {
      // Statusen läses in nästa gång kartlistan visas.
    }
  }

  /**
   * Sparar alla rader, en i taget: de som klarar kontrollen med visas ja när de ska publiceras, övriga
   * som utkast (en karta som redan är publicerad behåller sitt visas). Sedan publiceras de klara med ett
   * jobb. Varje rad får sitt utfall; ett fel på en rad stoppar inte de andra.
   */
  async function korAlla(publicera: boolean) {
    if (omgang.arbete || !vyer.length) return;
    omgang.arbete = publicera ? 'publicerar' : 'sparar';
    omgang.steg = 4;
    omgang.utfall = null;
    varningar = [];
    const lista = [...vyer];
    const utfall: Utfall[] = [];
    const klara: { id: string; i: number }[] = [];
    try {
      for (const [i, v] of lista.entries()) {
        sparning = { klara: i, antal: lista.length };
        const r = v.r;
        const redo = publicera && (v.bedomning.typ === 'klar' || v.bedomning.typ === 'varning');
        const visas = redo ? 'ja' : r.grund && r.grund.visas !== 'utkast' ? r.grund.visas : 'utkast';
        const ut: Rad = { ...v.rad, visas };
        const namn = ut.titel?.trim() || v.namn;
        const att = v.bedomning.fel[0] ? `. Att rätta: ${v.bedomning.fel[0].text}` : '';
        const post = (typ: Utfall['typ'], t: string) => (utfall[i] = { fil: r.fil, namn, typ, text: t });
        if (!ut.id) {
          post('inte_sparad', 'gick inte att spara: Kartan behöver ett id.');
          continue;
        }
        try {
          const svar = await andra<SparaSvar>('PUT', `/api/kartor/${encodeURIComponent(r.grund?.id ?? ut.id)}`, {
            rad: ut,
            grund: r.grund ? $state.snapshot(r.grund) : null,
          });
          r.grund = svar.rad;
          r.status = svar.status;
          r.version = svar.version;
          varningar.push(...(svar.meddelanden ?? []));
          if (redo) {
            klara.push({ id: svar.rad.id ?? ut.id, i });
            post('publiceras', 'sparad, publiceras …');
          } else if (visas === 'utkast') post('utkast', `sparad som utkast${att}`);
          else post('sparad', `sparad${att}`);
        } catch (e) {
          post('inte_sparad', `gick inte att spara: ${text(e)}`);
        }
      }
      sparning = null;
      if (klara.length) {
        const ej = (orsak: string) => {
          for (const k of klara) utfall[k.i] = { ...utfall[k.i], typ: 'inte_publicerad', text: `sparad, men inte publicerad: ${orsak}` };
        };
        // Utfallet hittills (sparade, utkast och rader som inte gick att spara) står kvar om vyn lämnas.
        publiceras = new Set(klara.map((k) => filnyckel(lista[k.i].r.fil)));
        omgang.utfall = utfall.filter(Boolean);
        try {
          const { jobb } = await andra<JobbSvar>('POST', '/api/publicera', { ids: klara.map((k) => k.id) });
          // Lämnades vyn medan anropet väntade tar sidan över jobbet.
          if (publicering.avslutad) {
            lamnaOver(jobb);
            return;
          }
          lagestate.foljd = jobb;
          const slut = await publicering.starta(jobb);
          if (publicering.avslutad) return;
          if (slut?.tillstand === 'klar') {
            const res = (slut.resultat as PubliceraResultat | null) ?? [];
            for (const k of klara) {
              const x = res.find((p) => p.id === k.id);
              if (x && x.status !== 'fel') {
                utfall[k.i] = { ...utfall[k.i], typ: 'publicerad', text: PUBLICERINGSTEXT[x.status] ?? x.status };
                if (x.meddelande) varningar.push(...x.meddelande.split('\n').map((t) => `${k.id}: ${t}`));
              } else {
                utfall[k.i] = { ...utfall[k.i], typ: 'inte_publicerad', text: `sparad, men inte publicerad: ${x?.meddelande || 'okänt fel'}` };
              }
            }
          } else {
            ej(slut?.tillstand === 'avbrutet' ? 'Publiceringen avbröts.' : slut?.meddelande || publicering.fel || 'okänt fel');
          }
        } catch (e) {
          ej(text(e));
        }
      }
      omgang.utfall = utfall.filter(Boolean);
    } finally {
      sparning = null;
      omgang.arbete = null;
    }
    if (borta) return;
    void laddaLage();
    await uppdateraStatus();
    await fot?.fokusera();
  }

  function nyOmgang() {
    omgang.nollstall();
    varningar = [];
    void tick().then(() => document.getElementById('omgang-valj')?.focus());
  }

  onDestroy(() => {
    borta = true;
    const pagaende = publicering.pagar ? publicering.jobb?.id : null;
    publicering.avsluta();
    mini.avsluta();
    faktako.tom();
    kontrollko.tom();
    for (const f of fillagen.values()) f.avsluta();
    if (pagaende) {
      lamnaOver(pagaende);
    } else if (!omgang.arbete && omgang.utfall?.length && omgang.utfall.every((u) => u.typ === 'publicerad')) {
      omgang.nollstall();
    }
  });

  const n = $derived(omgang.rader.length);
  // Alla valda filer, också de som är lager i en annan fils karta.
  const antalFiler = $derived(omgang.rader.reduce((a, r) => a + 1 + r.lagerfiler.length, 0));
  const GEMVISNING: [KatalogKolumn, string][] = [
    ['projekt', 'Projekt'],
    ['kalla', 'Källa'],
    ['citering', 'Citering'],
    ['ar', 'År'],
    ['licens', 'Licens'],
    ['kontakt', 'Kontakt'],
    ['sprak', 'Språk'],
    ['klasser', 'Klasser'],
  ];
  // Kartor med lager har klasserna per lager: sammanfattningen visar lagrens namn i stället.
  const gemVisning = $derived<[KatalogKolumn, string][]>(allaLager ? [...GEMVISNING.filter(([f]) => f !== 'klasser'), ['lager', 'Lager']] : GEMVISNING);
  const gemVarde = (f: KatalogKolumn) => {
    const v = omgang.gemensamt[f];
    if (f === 'lager') return lagernycklar.map((k) => omgang.lagerinst[k.nyckel]?.namn?.trim() || k.forslag).join(', ') || null;
    if (f === 'sprak') return v === 'sv' ? 'Svenska' : v === 'en' ? 'Engelska' : (v ?? null);
    if (f === 'klasser') return gemKlasstext;
    // Ett tomt år som varje karta har fått ur sitt filnamn.
    if (f === 'ar' && !v && vyer.length && vyer.every((x) => x.kalla.ar === 'forslag')) return 'Ur filnamnen';
    return v ?? null;
  };
</script>

<nav class="smulor" aria-label="Du är här">
  <ol>
    <li><a href={lank('kartor')}>Kartor</a></li>
    <li aria-current="page">Ny omgång</li>
  </ol>
</nav>
<h1>{antalFiler ? `Ny omgång: ${antalFiler} ${antalFiler === 1 ? 'fil' : 'filer'}` : 'Ny omgång'}</h1>
<Steg steg={STEG} nu={omgang.steg} />

{#if omgang.steg === 1}
  <section class="ruta borja" aria-labelledby="h-steg1">
    <h2 id="h-steg1">Välj filer</h2>
    {#if filfonster}
      <p>
        Välj de klassade filerna för omgången, på din dator eller på servern. Du kan välja flera filer i samma mapp. Filer i andra mappar lägger du till i nästa
        steg.
      </p>
      <p>{KONTINUERLIGA_TEXT}</p>
      <p>{LAGER_TEXT}</p>
    {:else}
      <p>Välj de klassade filerna för omgången på den gemensamma disken. Du kan välja flera filer, också i olika mappar, eller alla filer i en mapp.</p>
      <p>{KONTINUERLIGA_TEXT}</p>
      <p>{LAGER_TEXT}</p>
    {/if}
    <div><button type="button" class="knapp primar" id="omgang-valj" onclick={() => (bladdrare = 'valj')}>Välj filer</button></div>
  </section>
{:else if omgang.steg === 2}
  <section class="ruta gemform" aria-labelledby="h-steg2">
    <h2 id="h-steg2" tabindex="-1">Gemensamt för alla {kartor(n)}</h2>
    <p class="under">
      Det du fyller i här gäller alla kartor i omgången och går före förslagen ur filnamnen, till exempel året. Titel, art och livsstadium fyller du i för
      varje karta i nästa steg, där en Exceltabell och det du skriver för en karta går före det gemensamma.
    </p>
    <Formular
      rad={gemRad}
      visas="ja"
      fel={gemFel}
      forslag={gemForslag}
      {projekt}
      {licenser}
      klasser={omgang.gemKlasser}
      filvarden={anvandaVarden}
      filord="filerna"
      endast={gemensammaFalt}
      prefix="gem"
      klasshjalp={lagernycklar.length
        ? `Klasserna gäller ${kartor(n - antalMedLager)} utan lager. Kartorna med lager har klasser för varje lager under Lager.`
        : 'Klasserna gäller alla kartor i omgången. Skriv vad varje värde betyder.'}
      onandra={andraGemensamt}
      onvisas={() => undefined}
      onklasser={andraGemKlasser}
    />
    {#if lagernycklar.length}
      <Omgangslager
        nycklar={lagernycklar}
        inst={omgang.lagerinst}
        gemensamma={{ klasser: omgang.gemensamt.klasser ?? null, ofargade: omgang.gemensamt.ofargade_klasser ?? null }}
        onandra={andraLager}
      />
    {/if}
    <div class="knappar">
      {#if filfonster}
        <button type="button" class="knapp" id="omgang-lagg-till" onclick={() => (bladdrare = 'laggTill')}>Lägg till filer</button>
      {/if}
      <button type="button" class="knapp" id="omgang-andra-filer" onclick={() => (bladdrare = 'valj')}>Välj andra filer</button>
      <button type="button" class="knapp primar" onclick={() => gaTill(3, 'h-per')}>Fortsätt</button>
    </div>
  </section>
{:else}
  <section class="ruta gem" aria-labelledby="h-gem">
    <div class="gemtext">
      <h2 id="h-gem">Gemensamt för alla {kartor(n)}</h2>
      <dl>
        {#each gemVisning as [f, etikett] (f)}
          {@const v = gemVarde(f)}
          <div>
            <dt>{etikett}</dt>
            <dd class:tom={!v}>
              {v ?? 'Inte ifyllt'}{#if f === 'klasser' && utanNamn.length}<span class="saknar">{vardena(utanNamn).replace(/^v/, 'V')} saknar namn.</span>{/if}
            </dd>
          </div>
        {/each}
      </dl>
    </div>
    <button type="button" class="knapp" disabled={upptagen} onclick={() => gaTill(2, 'h-steg2')}>Ändra</button>
  </section>

  <div class="notis excelrad">
    <span>Titel, art och livsstadium är förslag från filnamnen. Kontrollera dem, eller hämta uppgifterna från en tabell.</span>
    <button type="button" class="knapp" disabled={upptagen || laddarExcel} onclick={() => excelInput?.click()}>Fyll i från Excel</button>
    <input type="file" accept=".xlsx,{XLSX}" hidden bind:this={excelInput} onchange={lasExcel} />
  </div>
  <div role="status" class="meddelande">
    {#if laddarExcel}
      <p>Läser tabellen …</p>
    {:else if omgang.excel}
      <div class="notis">
        <p>
          {omgang.excel.ifyllda
            ? `Tabellen fyllde i uppgifter för ${kartor(omgang.excel.ifyllda)}.`
            : 'Tabellen hade inga rader för filerna i omgången. Raderna paras på kolumnen fil_klassad.'}
        </p>
        {#if omgang.excel.okanda.length}
          <p>
            {omgang.excel.okanda.length === 1
              ? '1 rad i tabellen gäller en fil som inte finns i omgången:'
              : `${omgang.excel.okanda.length} rader i tabellen gäller filer som inte finns i omgången:`}
          </p>
          <ul>
            {#each omgang.excel.okanda as f (f)}<li>{f}</li>{/each}
          </ul>
        {/if}
      </div>
    {/if}
  </div>
  {#if excelFel}<p class="felruta" role="alert">{excelFel}</p>{/if}
  <div role="status" class="meddelande">
    {#if omgang.arbete}
      <p class="notis">
        Uppgifterna är låsta medan kartorna {omgang.arbete === 'sparar' ? 'sparas' : 'publiceras'}.{omgang.arbete === 'publicerar'
          ? ' Det kan ta några minuter. Du kan lämna sidan; förloppet visas då överst, och kartorna som inte publiceras finns kvar här.'
          : ''}
      </p>
    {/if}
  </div>

  <div class="spalter">
    <section class="ruta tabellruta" aria-labelledby="h-per">
      <h2 id="h-per" tabindex="-1">Uppgifter per karta</h2>
      {#if harLager || omgang.utanLager}
        <label class="lagerbyte">
          <input type="checkbox" checked={!omgang.utanLager} disabled={upptagen} onchange={(e) => bytLager(e.currentTarget.checked)} />
          <span>Filer från samma modell blir en karta med flera lager (utan bock blir varje fil en egen karta)</span>
        </label>
      {/if}
      {#if mini.jobb && mini.pagar}
        <div class="minijobb"><Jobbrad jobb={mini.jobb} etikett="Gör miniatyrerna" onavbryt={() => mini.avbryt()} /></div>
      {/if}
      {#if omgang.miniatyrfel}<p class="notis minijobb">{omgang.miniatyrfel}</p>{/if}
      <div class="tabell" inert={upptagen}>
        <Omgangstabell {vyer} vald={omgang.vald} {silhuetter} onvalj={valj} onandra={andraRad} />
      </div>
    </section>
    <aside class="ruta" aria-labelledby="omgang-vald">
      <Omgangsvald
        vy={valdVy}
        {plats}
        antal={vyer.length}
        fakta={valdVy ? (omgang.fakta.get(valdVy.nyckel) ?? null) : null}
        faktajobb={valdVy ? (fillagen.get(valdVy.nyckel)?.korning.jobb ?? null) : null}
        {upptagen}
        onforeg={() => valj(vyer[plats - 1].nyckel)}
        onnast={() => valj(vyer[plats + 1].nyckel)}
        onoppna={() => (dialogOppen = true)}
        onforsok={(fil) => valdVy && forsokFakta(fil ? filnyckel(fil) : valdVy.nyckel)}
        faktaFor={(fil) => omgang.fakta.get(filnyckel(fil)) ?? null}
        andraKartor={andraKartor}
        onlaggTill={laggTillLager}
        ondelaUt={(fil) => void delaUtLager(fil)}
      />
    </aside>
  </div>

  <Omgangsfot
    bind:this={fot}
    {antal}
    {vantande}
    {upptagen}
    {sparjobb}
    publjobb={publicering.pagar ? publicering.jobb : null}
    {klassfel}
    utfall={omgang.utfall}
    {varningar}
    onspara={() => korAlla(false)}
    onpublicera={() => korAlla(true)}
    onavbryt={() => publicering.avbryt()}
    onny={nyOmgang}
  />
{/if}

{#if bladdrare}
  <Filval
    rubrik={bladdrare === 'laggTill' ? 'Lägg till klassade filer' : 'Välj de klassade filerna'}
    flera
    laggTill={bladdrare === 'laggTill'}
    forval={allaFiler()}
    start={omgang.rader.length ? mappAv(omgang.rader[0].fil) : ''}
    onvalj={(f) => {
      valdes = true;
      begarFiler(f);
    }}
    onstang={stangBladdrare}
  />
{/if}

{#if fragaBort}
  {@const n = fragaBort.bort.length}
  <Bekrafta
    rubrik="Ta bort {kartor(n)} ur omgången?"
    text="Det du har fyllt i för {n === 1 ? 'kartan' : 'kartorna'} försvinner ur omgången. Ett sparat utkast finns kvar i kartlistan."
    lista={visningsnamn(fragaBort.bort.map((r) => r.fil))}
    ja="Ta bort ur omgången"
    nej="Behåll omgången som den är"
    onja={() => svaraBort(true)}
    onnej={() => svaraBort(false)}
  />
{/if}

{#if dialogOppen && valdVy}
  <Raddialog
    vy={valdVy}
    varden={omgang.fakta.get(valdVy.nyckel)?.fakta?.varden ?? []}
    {projekt}
    {licenser}
    {artinfo}
    {artforslag}
    onandra={(f, v) => andraRad(valdVy.nyckel, f, v)}
    onstang={stangDialog}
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
  h1 {
    margin: 0 0 16px;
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
  .ruta {
    min-width: 0;
    padding: 14px 16px;
    border: 1px solid var(--kortkant);
    border-radius: 4px;
    background: var(--yta);
  }
  .borja,
  .gemform {
    display: flex;
    flex-direction: column;
    gap: 12px;
    max-width: 56rem;
  }
  .borja p {
    margin: 0;
  }
  .under {
    margin: 0;
    font-size: 0.875rem;
    color: var(--dampad);
  }
  .knappar {
    display: flex;
    flex-wrap: wrap;
    justify-content: flex-end;
    gap: 10px;
  }
  .gem {
    display: flex;
    gap: 16px;
    align-items: flex-start;
    margin-bottom: 12px;
  }
  .gemtext {
    flex: 1;
    min-width: 0;
  }
  .gem h2 {
    margin-bottom: 8px;
  }
  .gem dl {
    display: grid;
    grid-template-columns: repeat(4, minmax(0, 1fr));
    gap: 8px 20px;
    margin: 0;
    font-size: 0.95rem;
  }
  .gem dt {
    font-size: 0.8125rem;
    color: var(--dampad);
  }
  .gem dd {
    margin: 0;
    overflow-wrap: anywhere;
  }
  .gem dd.tom {
    color: var(--dampad);
  }
  .saknar {
    display: block;
    color: var(--fel);
  }
  .excelrad {
    display: flex;
    flex-wrap: wrap;
    gap: 12px;
    align-items: center;
    margin-bottom: 12px;
  }
  .excelrad span {
    flex: 1 1 20rem;
  }
  .meddelande:not(:empty) {
    margin-bottom: 12px;
  }
  .meddelande p,
  .meddelande ul {
    margin: 0;
  }
  .meddelande ul {
    padding-left: 1.2rem;
    overflow-wrap: anywhere;
  }
  .meddelande .notis {
    display: flex;
    flex-direction: column;
    gap: 4px;
  }
  .spalter {
    display: grid;
    grid-template-columns: minmax(0, 1fr) 400px;
    gap: 20px;
    align-items: start;
  }
  .tabellruta {
    padding: 0;
    overflow: hidden;
  }
  .tabellruta h2 {
    padding: 14px 16px 4px;
  }
  .minijobb {
    margin: 8px 16px;
  }
  .lagerbyte {
    display: flex;
    align-items: flex-start;
    gap: 8px;
    margin: 4px 16px 8px;
    font-size: 0.875rem;
  }
  .lagerbyte input {
    margin: 2px 0 0;
    accent-color: var(--tema);
  }
  .tabell {
    overflow-x: auto;
  }
  aside {
    padding: 16px;
  }
  @media (max-width: 1100px) {
    .spalter {
      grid-template-columns: minmax(0, 1fr);
    }
    .gem dl {
      grid-template-columns: repeat(2, minmax(0, 1fr));
    }
  }
</style>
