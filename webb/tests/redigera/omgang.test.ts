// Hjälpfunktionerna för en ny omgång: raderna byggs av lager (gemensamt, förslag, Excel, egna),
// kontrollen per rad, id som krockar, Excelraderna, namnen i tabellen, utfallet och kön som begränsar
// hur många anrop som körs samtidigt.
import { describe, expect, it } from 'vitest';
import type { Filfakta, Forslag, Rad } from '../../src/redigera/api';
import { tomRad } from '../../src/redigera/kartrad';
import {
  GEMENSAMMA,
  Ko,
  arKontinuerlig,
  artensUppgifter,
  bedom,
  bortvalda,
  ejPublicerade,
  gemensammaVarden,
  obenamnda,
  filnyckel,
  franForslag,
  fyllFranExcel,
  gemensammaForslag,
  idFel,
  nyRad,
  rakna,
  sammanfatta,
  sammanstall,
  slaIhop,
  slaIhopModeller,
  laggTillSomLager,
  delaUt,
  visningsnamn,
  type Bedomning,
} from '../../src/redigera/omgang';
import {
  efterKlassbyte, grupperaModeller, lagerNamnUrFil, lagerNyckel, medKlassfarg, modellensLager, startEgen, tolkaLager, typUrFakta,
} from '../../src/redigera/lager';

const rad = (delar: Partial<Rad>): Rad => ({ ...tomRad(), ...delar });
const NFD = 'NMK Trål/Gädda uppväxt.tif';

const FORSLAG: Forslag = {
  fil: 'NMK Trål/Torsk_vuxen_vastkusten_2025.tif',
  titel: 'Torsk vuxen västkusten',
  id: 'torsk-vuxen-vastkusten-2025',
  art: 'Torsk',
  artKand: true,
  livsstadium: 'Vuxen',
  omrade: 'västkusten',
  ar: 2025,
  kontinuerlig: ['rst/NMK Trål/Torsk_vuxen_vastkusten_2025.tif', 'rst2/NMK Trål/Torsk_vuxen_vastkusten_2025.tif'],
};

describe('sammanstall', () => {
  it('det inskrivna gemensamma går före förslagen ur filnamnet, Excel före båda och det man skrivit på raden före allt', () => {
    const r = { ...nyRad(FORSLAG.fil), ...franForslag(FORSLAG) };
    const gem = { projekt: 'NMK', citering: 'Florin m fl 2025', ar: '2024', sprak: 'sv' };
    const a = sammanstall(gem, r);
    expect(a.rad).toMatchObject({
      fil_klassad: FORSLAG.fil,
      projekt: 'NMK',
      citering: 'Florin m fl 2025',
      ar: '2024',
      titel: 'Torsk vuxen västkusten',
      art: 'Torsk',
      livsstadium: 'Vuxen',
      omrade: 'västkusten',
      fil_kontinuerlig: FORSLAG.kontinuerlig[0],
      id: 'torsk-vuxen-vastkusten-2024',
      visas: null,
    });
    expect(a.kalla).toMatchObject({ projekt: 'gemensam', ar: 'gemensam', titel: 'forslag', id: 'forslag' });
    expect(r.kandidater).toEqual(FORSLAG.kontinuerlig);

    // Utan inskrivet år gäller året ur filnamnet.
    const utan = sammanstall({ ...gem, ar: null }, r);
    expect(utan.rad).toMatchObject({ ar: '2025', id: 'torsk-vuxen-vastkusten-2025' });
    expect(utan.kalla.ar).toBe('forslag');

    const b = sammanstall(gem, { ...r, excel: { titel: 'Torsk (tabell)', citering: 'Tabell 2025', ar: '2023' }, egna: { art: 'Kolja', livsstadium: null } });
    expect(b.rad).toMatchObject({ titel: 'Torsk (tabell)', citering: 'Tabell 2025', ar: '2023', art: 'Kolja', livsstadium: null, id: 'torsk-tabell-2023' });
    expect(b.kalla).toMatchObject({ titel: 'excel', citering: 'excel', ar: 'excel', art: 'egen', livsstadium: 'egen', id: 'forslag' });
    const c = sammanstall(gem, { ...r, excel: { ar: '2023' }, egna: { ar: '2022' } });
    expect(c.rad.ar).toBe('2022');
    expect(c.kalla.ar).toBe('egen');
  });

  it('ett gemensamt fält som fortfarande är ett förslag från andra kartor ger vika för förslaget ur filnamnet', () => {
    const r = { ...nyRad(FORSLAG.fil), ...franForslag(FORSLAG) };
    const a = sammanstall({ ar: '2019', projekt: 'NMK' }, r, undefined, ['ar', 'projekt']);
    expect(a.rad).toMatchObject({ ar: '2025', projekt: 'NMK' });
    expect(a.kalla).toMatchObject({ ar: 'forslag', projekt: 'gemensam' });
  });

  it('id:t följer titel och år tills det skrivs, och utan titel finns inget id', () => {
    const r = nyRad('a.tif');
    expect(sammanstall({ ar: '2025' }, r).rad.id).toBeNull();
    expect(sammanstall({ ar: '2025' }, { ...r, egna: { titel: 'Gädda > 1 år' } }).rad.id).toBe('gadda-over-1-ar-2025');
    expect(sammanstall({ ar: '2025' }, { ...r, egna: { titel: 'Gädda', id: 'egen' } }).rad.id).toBe('egen');
    expect(sammanstall({}, { ...r, excel: { id: 'fran-tabellen' } }).kalla.id).toBe('excel');
    // En sparad rad behåller sitt id när titeln ändras.
    const sparad = { ...r, egna: { titel: 'Ny titel' }, grund: rad({ id: 'gadda-2025', titel: 'Gädda' }) };
    expect(sammanstall({ ar: '2025' }, sparad).rad.id).toBe('gadda-2025');
  });

  it('bara gemensamma fält tas från det gemensamma, och klasserna följer med sina ofärgade värden', () => {
    expect(GEMENSAMMA).toContain('klasser');
    expect(GEMENSAMMA).not.toContain('titel');
    const gem = { titel: 'inte gemensam', klasser: '0=Ej viktigt;5=Viktigt', ofargade_klasser: '0' };
    const a = sammanstall(gem, nyRad('a.tif'));
    expect(a.rad.titel).toBeNull();
    expect(a.rad.ofargade_klasser).toBe('0');
    // En tabell med egna klasser men utan ofärgade värden tar inte det gemensamma ofärgade värdet.
    const b = sammanstall(gem, { ...nyRad('a.tif'), excel: { klasser: '5=Viktigt;10=Mycket viktigt' } });
    expect(b.rad.klasser).toBe('5=Viktigt;10=Mycket viktigt');
    expect(b.rad.ofargade_klasser).toBeNull();
  });

  it('artens uppgifter från andra kartor över samma art', () => {
    const andra = [rad({ art: 'Torsk', vetenskapligt_namn: 'Gadus morhua', rodlista: 'VU' }), rad({ art: 'Kolja', vetenskapligt_namn: 'Melanogrammus aeglefinus' })];
    const arter = artensUppgifter(andra);
    const a = sammanstall({}, { ...nyRad('a.tif'), egna: { art: 'kolja' } }, arter);
    expect(a.rad.vetenskapligt_namn).toBe('Melanogrammus aeglefinus');
    expect(a.kalla.vetenskapligt_namn).toBe('forslag');
    const b = sammanstall({}, { ...nyRad('a.tif'), egna: { art: 'Torsk', rodlista: 'NT' } }, arter);
    expect(b.rad).toMatchObject({ vetenskapligt_namn: 'Gadus morhua', rodlista: 'NT' });
  });
});

describe('gemensammaForslag', () => {
  it('från kartor i samma mapp, med klasserna och deras ofärgade värden', () => {
    const andra = [
      rad({ fil_klassad: 'NMK Trål/A.tif', projekt: 'NMK', kalla: 'Trål', klasser: '0=Ej;5=Viktigt', ofargade_klasser: '0', sprak: 'sv', licens: 'CC BY 4.0', titel: 'A' }),
      rad({ fil_klassad: 'NMK Trål/B.tif', projekt: 'NMK', kalla: 'Trål', klasser: '0=Ej;5=Viktigt', ofargade_klasser: '0', sprak: 'sv', licens: 'CC BY 4.0', titel: 'B' }),
      rad({ fil_klassad: 'Annat/C.tif', projekt: 'X', klasser: '1=En', sprak: 'en' }),
    ];
    expect(gemensammaForslag(andra, ['NMK Trål/Ny.tif'])).toEqual({
      projekt: 'NMK',
      kalla: 'Trål',
      sprak: 'sv',
      licens: 'CC BY 4.0',
      klasser: '0=Ej;5=Viktigt',
      ofargade_klasser: '0',
    });
    expect(gemensammaForslag(andra, [])).toEqual({});
  });
});

const FAKTA: Filfakta = {
  epsg: 3006, crs: 'SWEREF99 TM', upplosning: 25, bredd: 10, hojd: 10, varden: [5, 10], min: 5, max: 10, nodata: 255,
  bytes: 1, webbBytes: 1, kontroll: [{ typ: 'ok', text: 'Koordinatsystemet är SWEREF99 TM' }],
};

describe('bedom', () => {
  const klar = rad({ id: 'torsk', art: 'Torsk', klasser: '5=Viktigt;10=Mycket viktigt' });
  it('klar när servern och filen inte har något att anmärka', () => {
    const b = bedom({ rad: klar, server: { id: 'torsk', fel: [] }, fakta: { fakta: FAKTA, fel: null }, silhuett: true, idfel: null });
    expect(b).toEqual({ typ: 'klar', fel: [], varningar: [] });
  });
  it('väntar tills både kontrollen och filen är lästa', () => {
    expect(bedom({ rad: klar, server: null, fakta: { fakta: FAKTA, fel: null }, silhuett: true, idfel: null }).typ).toBe('vantar');
    expect(bedom({ rad: klar, server: { id: 'torsk', fel: [] }, fakta: null, silhuett: true, idfel: null }).typ).toBe('vantar');
  });
  it('en art utan silhuett och filens varningar är varningar, inte fel', () => {
    const fakta = { ...FAKTA, kontroll: [{ typ: 'varning' as const, text: 'Upplösningen är grov' }] };
    const b = bedom({ rad: { ...klar, art: 'Blåvitling' }, server: { id: 'torsk', fel: [] }, fakta: { fakta, fel: null }, silhuett: false, idfel: null });
    expect(b.typ).toBe('varning');
    expect(b.varningar).toEqual([{ text: 'Upplösningen är grov' }, { text: 'Arten saknar silhuett.', silhuett: true }]);
  });
  it('fel från servern, filens kontroll, värden som saknas bland klasserna och id som krockar', () => {
    const fakta = { ...FAKTA, varden: [0, 3, 5], kontroll: [{ typ: 'fel' as const, text: 'Rastret saknar koordinatsystem' }] };
    const b = bedom({ rad: klar, server: { id: 'torsk', fel: ['torsk: citering saknas'] }, fakta: { fakta, fel: null }, silhuett: true, idfel: 'Id:t torsk används av en annan karta i omgången' });
    expect(b.typ).toBe('fel');
    expect(b.fel).toEqual([
      { falt: 'citering', text: 'Citering saknas' },
      { falt: 'id', text: 'Id:t torsk används av en annan karta i omgången' },
      { falt: 'fil_klassad', text: 'Rastret saknar koordinatsystem' },
      { falt: 'klasser', text: 'Värdena 0 och 3 finns inte bland klasserna' },
    ]);
    const ett = bedom({ rad: klar, server: { id: 'torsk', fel: [] }, fakta: { fakta: { ...FAKTA, varden: [3, 5] }, fel: null }, silhuett: true, idfel: null });
    expect(ett.fel).toEqual([{ falt: 'klasser', text: 'Värdet 3 finns inte bland klasserna' }]);
  });
  it('en fil som inte gick att läsa är ett fel', () => {
    const b = bedom({ rad: klar, server: { id: 'torsk', fel: [] }, fakta: { fakta: null, fel: 'Hittar inte filen' }, silhuett: true, idfel: null });
    expect(b.fel).toEqual([{ falt: 'fil_klassad', text: 'Filen gick inte att läsa: Hittar inte filen' }]);
  });
  it('räknar raderna', () => {
    const b = (typ: Bedomning['typ']): Bedomning => ({ typ, fel: [], varningar: [] });
    expect(rakna([b('klar'), b('klar'), b('varning'), b('fel'), b('vantar')])).toEqual({ klar: 2, varning: 1, fel: 1, vantar: 1 });
  });
});

describe('kontinuerliga filer', () => {
  const KONT: Filfakta = { ...FAKTA, varden: null, min: 0.0013, max: 0.02, nodata: null };
  it('arKontinuerlig: många värden eller värden som inte kan vara klasser', () => {
    expect(arKontinuerlig(KONT)).toBe(true);
    expect(arKontinuerlig({ ...FAKTA, varden: [0.5, 1] })).toBe(true);
    expect(arKontinuerlig({ ...FAKTA, varden: [0, 300] })).toBe(true);
    expect(arKontinuerlig(FAKTA)).toBe(false);
    expect(arKontinuerlig(null)).toBe(null);
    expect(arKontinuerlig({ ...FAKTA, varden: [], min: null, max: null })).toBe(null);
  });
  it('sammanstall gör filen till kartans kontinuerliga fil, utan klassad fil, parad fil eller klasser', () => {
    const r = { ...nyRad(FORSLAG.fil), ...franForslag(FORSLAG) };
    const a = sammanstall({ klasser: '5=Viktigt;10=Mycket viktigt', ofargade_klasser: null }, r, undefined, [], true);
    expect(a.rad).toMatchObject({ fil_klassad: null, fil_kontinuerlig: FORSLAG.fil, klasser: null, ofargade_klasser: null });
    expect(a.kalla.fil_kontinuerlig).toBeUndefined();
    expect(a.kalla.klasser).toBeUndefined();
  });
  it('bedom kontrollerar inte klasserna för en kontinuerlig fil och lägger filens fel på den kontinuerliga filen', () => {
    const kont = rad({ id: 'torsk', art: 'Torsk', fil_kontinuerlig: 'a.tif', klasser: '5=Viktigt' });
    const fakta = { ...KONT, varden: [0.5, 1], kontroll: [{ typ: 'fel' as const, text: 'Rastret saknar koordinatsystem' }] };
    const b = bedom({ rad: kont, server: { id: 'torsk', fel: [] }, fakta: { fakta, fel: null }, silhuett: true, idfel: null });
    expect(b.fel).toEqual([{ falt: 'fil_kontinuerlig', text: 'Rastret saknar koordinatsystem' }]);
    const ok = bedom({ rad: kont, server: { id: 'torsk', fel: [] }, fakta: { fakta: KONT, fel: null }, silhuett: true, idfel: null });
    expect(ok.typ).toBe('klar');
  });
  it('fyllFranExcel parar en rad utan klassad fil på den kontinuerliga filen', () => {
    const res = fyllFranExcel([nyRad('a/sannolikhet.tif')], [rad({ fil_kontinuerlig: 'a/sannolikhet.tif', titel: 'Abborre' })]);
    expect(res.ifyllda).toBe(1);
    expect(res.rader[0].excel.titel).toBe('Abborre');
  });
});

describe('slaIhop', () => {
  it('en fil som en annan rad har som kontinuerlig fil blir ingen egen rad, utom när den har egna uppgifter', () => {
    const bin = { ...nyRad('R/abborre_binary.tif'), forslag: { fil_kontinuerlig: 'R/abborre_wmean.tif' } };
    const wmean = nyRad('R/abborre_wmean.tif');
    const gadda = nyRad('R/gadda_binary.tif');
    expect(slaIhop([bin, wmean, gadda]).map((r) => r.fil)).toEqual(['R/abborre_binary.tif', 'R/gadda_binary.tif']);
    const skriven = { ...wmean, egna: { titel: 'Abborre' } };
    expect(slaIhop([bin, skriven]).map((r) => r.fil)).toEqual(['R/abborre_binary.tif', 'R/abborre_wmean.tif']);
  });
});

describe('lager i en omgång', () => {
  const f = (fil: string, karta: string | null) => ({ fil, karta });
  const KONT: Filfakta = { ...FAKTA, varden: null, min: 0, max: 0.98, nodata: null };
  const SD: Filfakta = { ...FAKTA, varden: null, min: -5, max: 2500, nodata: null };

  it('grupperaModeller: filer för samma art blir en karta, utan bestämda ord', () => {
    const filer = [
      f('R/Abborre_ensemble_binary_d0-6m.tif', 'Abborre'),
      f('R/Abborre_ensemble_wmean_d0-6m.tif', 'Abborre'),
      f('R/Abborre_ensemble_sd_d0-6m.tif', 'Abborre'),
      f('R/Gadda_ensemble_binary_d0-6m.tif', 'Gädda'),
      f('R/Gadda_ensemble_wmean_d0-6m.tif', 'Gädda'),
      f('R/Gadda_ensemble_sd_d0-6m.tif', 'Gädda'),
      f('R/Torsk_vuxen.tif', 'Torsk'),
    ];
    expect(grupperaModeller(filer)).toEqual([
      ['R/Abborre_ensemble_binary_d0-6m.tif', 'R/Abborre_ensemble_wmean_d0-6m.tif', 'R/Abborre_ensemble_sd_d0-6m.tif'],
      ['R/Gadda_ensemble_binary_d0-6m.tif', 'R/Gadda_ensemble_wmean_d0-6m.tif', 'R/Gadda_ensemble_sd_d0-6m.tif'],
      ['R/Torsk_vuxen.tif'],
    ]);
    // Helt andra ord i nästa modellering fungerar likadant.
    expect(grupperaModeller([f('X/torsk-prob-2030.tif', 'Torsk'), f('X/torsk-klass3-2030.tif', 'Torsk'), f('X/torsk-klass5-2030.tif', 'Torsk')])).toEqual([
      ['X/torsk-prob-2030.tif', 'X/torsk-klass3-2030.tif', 'X/torsk-klass5-2030.tif'],
    ]);
  });
  it('grupperaModeller: filer för samma karta blir lager hur namnen än ser ut, också i olika mappar', () => {
    // Ett tredje lager med ett helt annat namn, i en annan mapp.
    expect(
      grupperaModeller([
        f('R/abborre_ensemble_binary_d0-6m.tif', 'Abborre'),
        f('R/abborre_ensemble_wmean_d0-6m.tif', 'Abborre'),
        f('Egna/abborre_tre_klasser.tif', 'Abborre'),
        f('R/gadda_ensemble_binary_d0-6m.tif', 'Gädda'),
        f('Egna/gadda_tre_klasser.tif', 'Gädda'),
      ]),
    ).toEqual([
      ['R/abborre_ensemble_binary_d0-6m.tif', 'R/abborre_ensemble_wmean_d0-6m.tif', 'Egna/abborre_tre_klasser.tif'],
      ['R/gadda_ensemble_binary_d0-6m.tif', 'Egna/gadda_tre_klasser.tif'],
    ]);
  });
  it('grupperaModeller: olika arter, samma filnamn i olika mappar och filer utan förslag blir olika kartor', () => {
    expect(grupperaModeller([f('R/Abborre_binary.tif', 'Abborre'), f('R/Gadda_binary.tif', 'Gädda'), f('R/Torsk_binary.tif', 'Torsk')])).toEqual([
      ['R/Abborre_binary.tif'],
      ['R/Gadda_binary.tif'],
      ['R/Torsk_binary.tif'],
    ]);
    // Samma karta i två projekt: varje mapp blir en egen karta, med sina lager.
    expect(
      grupperaModeller([f('Trål/Torsk_a.tif', 'Torsk'), f('Ryssja/Torsk_a.tif', 'Torsk'), f('Trål/Torsk_b.tif', 'Torsk'), f('Ryssja/Torsk_b.tif', 'Torsk')]),
    ).toEqual([
      ['Trål/Torsk_a.tif', 'Trål/Torsk_b.tif'],
      ['Ryssja/Torsk_a.tif', 'Ryssja/Torsk_b.tif'],
    ]);
    expect(grupperaModeller([f('A/x.tif', null), f('A/y.tif', null)])).toEqual([['A/x.tif'], ['A/y.tif']]);
  });
  it('slaIhopModeller: olika livsstadium, område, år eller titel i förslaget ur filnamnet är olika kartor', () => {
    const r = (fil: string, forslag: Record<string, string>) => ({ ...nyRad(fil), forslag });
    const rader = [
      r('R/Torsk_lek.tif', { titel: 'Torsk lek', art: 'Torsk', livsstadium: 'Lek' }),
      r('R/Torsk_vuxen.tif', { titel: 'Torsk vuxen', art: 'Torsk', livsstadium: 'Vuxen' }),
      r('R/Torsk_2020.tif', { titel: 'Torsk', art: 'Torsk', ar: '2020' }),
      r('R/Torsk_2021.tif', { titel: 'Torsk', art: 'Torsk', ar: '2021' }),
    ];
    expect(slaIhopModeller(rader).every((x) => !x.lagerfiler.length)).toBe(true);
    expect(slaIhopModeller(rader)).toHaveLength(4);
  });
  it('lagrets namn med tre filer: delarna som de flesta andra filerna har hör till modellen', () => {
    const filer = ['R/abborre_ensemble_binary_d0-6m.tif', 'R/abborre_ensemble_wmean_d0-6m.tif', 'Egna/abborre_tre_klasser.tif'];
    expect(filer.map((x) => lagerNamnUrFil(x, filer))).toEqual(['Binary', 'Wmean', 'Tre klasser']);
    expect(filer.map((x) => lagerNyckel(x, filer))).toEqual(['binary', 'wmean', 'tre-klasser']);
    // Samma nycklar för nästa art, så att lagren namnges en gång.
    const gadda = filer.map((x) => x.replace('abborre', 'gadda'));
    expect(gadda.map((x) => lagerNyckel(x, gadda))).toEqual(['binary', 'wmean', 'tre-klasser']);
  });
  it('användaren väljer själv: en annan karta blir lager, ett lager blir en egen karta, och valen grupperas inte om', () => {
    const r = (fil: string, art: string, lagerfiler: string[] = []) => ({ ...nyRad(fil), forslag: { art }, lagerfiler });
    const rader = [r('R/abborre_binary.tif', 'Abborre', ['R/abborre_wmean.tif']), r('X/helt_annat_namn.tif', 'Okänd'), r('R/gadda_binary.tif', 'Gädda')];
    const ihop = laggTillSomLager(rader, 'R/abborre_binary.tif', 'X/helt_annat_namn.tif');
    expect(ihop.map((x) => [x.fil, x.lagerfiler, !!x.fastaLager])).toEqual([
      ['R/abborre_binary.tif', ['R/abborre_wmean.tif', 'X/helt_annat_namn.tif'], true],
      ['R/gadda_binary.tif', [], false],
    ]);
    // Förslaget ändrar inte det användaren har valt.
    expect(slaIhopModeller(ihop)).toEqual(ihop);
    const ut = delaUt(ihop, 'R/abborre_binary.tif', 'R/abborre_wmean.tif');
    expect(ut.map((x) => [x.fil, x.lagerfiler, !!x.fastaLager])).toEqual([
      ['R/abborre_binary.tif', ['X/helt_annat_namn.tif'], true],
      ['R/abborre_wmean.tif', [], true],
      ['R/gadda_binary.tif', [], false],
    ]);
    // Den utdelade filen förblir en egen karta, och den förra kartan får ingen föreslagen kontinuerlig fil.
    const utMedForslag = ut.map((x) => (x.fil === 'R/abborre_binary.tif' ? { ...x, forslag: { ...x.forslag, fil_kontinuerlig: 'R/abborre_wmean.tif' } } : { ...x, forslag: { art: 'Abborre' } }));
    expect(slaIhopModeller(utMedForslag).map((x) => x.fil)).toEqual(['R/abborre_binary.tif', 'R/abborre_wmean.tif', 'R/gadda_binary.tif']);
    expect(slaIhop(utMedForslag).map((x) => x.fil)).toEqual(['R/abborre_binary.tif', 'R/abborre_wmean.tif', 'R/gadda_binary.tif']);
    expect(sammanstall({}, { ...utMedForslag[0], lagerfiler: [] }).rad.fil_kontinuerlig).toBeNull();
    // Okända rader eller filer ändrar ingenting.
    expect(laggTillSomLager(rader, 'R/finns_inte.tif', 'R/gadda_binary.tif')).toBe(rader);
    expect(delaUt(rader, 'R/abborre_binary.tif', 'R/gadda_binary.tif')).toBe(rader);
  });
  it('lagrets namn och nyckel ur det som skiljer filen från modellens andra filer', () => {
    const filer = ['R/Abborre_ensemble_binary_d0-6m.tif', 'R/Abborre_ensemble_wmean_d0-6m.tif'];
    expect(lagerNamnUrFil(filer[0], filer)).toBe('Binary');
    expect(lagerNyckel(filer[1], filer)).toBe('wmean');
    expect(lagerNyckel('R/Gadda_ensemble_wmean_d0-6m.tif', ['R/Gadda_ensemble_binary_d0-6m.tif', 'R/Gadda_ensemble_wmean_d0-6m.tif'])).toBe('wmean');
  });
  it('typUrFakta: klasser, sannolikheter och andra värden', () => {
    expect(typUrFakta(FAKTA)).toEqual({ typ: 'klassad', enhet: null });
    expect(typUrFakta(KONT)).toEqual({ typ: 'kontinuerlig', enhet: null });
    expect(typUrFakta(SD)).toEqual({ typ: 'kontinuerlig', enhet: 'värde' });
    expect(typUrFakta(null)).toBeNull();
  });
  it('slaIhopModeller: modellens filer blir en rad med lagerfiler, utom rader med egna uppgifter', () => {
    const r = (fil: string, art: string) => ({ ...nyRad(fil), forslag: { art } });
    const rader = [r('R/Abborre_binary.tif', 'Abborre'), r('R/Abborre_wmean.tif', 'Abborre'), r('R/Abborre_sd.tif', 'Abborre'), r('R/Gadda_binary.tif', 'Gädda')];
    const ut = slaIhopModeller(rader);
    expect(ut.map((x) => [x.fil, x.lagerfiler])).toEqual([
      ['R/Abborre_binary.tif', ['R/Abborre_wmean.tif', 'R/Abborre_sd.tif']],
      ['R/Gadda_binary.tif', []],
    ]);
    const skriven = { ...rader[1], egna: { titel: 'Abborre sannolikhet' } };
    expect(slaIhopModeller([rader[0], skriven, rader[2]]).map((x) => [x.fil, x.lagerfiler])).toEqual([
      ['R/Abborre_binary.tif', ['R/Abborre_sd.tif']],
      ['R/Abborre_wmean.tif', []],
    ]);
  });
  it('sammanstall ger en modell med lagerfiler kolumnen lager, med omgångens namn och färgskalor, och tomma äldre kolumner', () => {
    const r = { ...nyRad('R/Abborre_wmean.tif'), forslag: { art: 'Abborre' }, lagerfiler: ['R/Abborre_binary.tif', 'R/Abborre_sd.tif'] };
    const fakta = (fil: string) => (fil.includes('binary') ? FAKTA : fil.includes('sd') ? SD : KONT);
    const inst = { wmean: { namn: 'Sannolikhet', palett: 'skog' as const }, sd: { namn: 'Osäkerhet', palett: 'lila' as const } };
    const a = sammanstall({ klasser: '5=Viktigt;10=Mycket viktigt', ofargade_klasser: '5' }, r, undefined, [], false, { inst, fakta });
    expect(a.rad).toMatchObject({ fil_klassad: null, fil_kontinuerlig: null, klasser: null, ofargade_klasser: null, enhet: null, farg: 'hav' });
    const lager = tolkaLager(a.rad.lager)!;
    expect(lager.map((l) => [l.id, l.namn, l.typ, l.fil, l.palett, l.enhet])).toEqual([
      ['binary', 'Binary', 'klassad', 'R/Abborre_binary.tif', null, null],
      ['wmean', 'Sannolikhet', 'kontinuerlig', 'R/Abborre_wmean.tif', 'skog', null],
      ['sd', 'Osäkerhet', 'kontinuerlig', 'R/Abborre_sd.tif', 'lila', 'värde'],
    ]);
    // Det klassade lagret får de gemensamma klasserna.
    expect(lager[0]).toMatchObject({ klasser: '5=Viktigt;10=Mycket viktigt', ofargade_klasser: '5' });
    // Egna klasser för lagret går före de gemensamma.
    const egna = modellensLager(['R/a_binary.tif', 'R/a_wmean.tif'], { binary: { klasser: '1=Ja', ofargade_klasser: null } }, fakta, { klasser: '5=X', ofargade: null });
    expect(egna[0]).toMatchObject({ id: 'binary', klasser: '1=Ja', ofargade_klasser: null });
  });
  it('bedom kontrollerar varje lagers fil och ett klassat lagers värden mot dess klasser', () => {
    const lager = JSON.stringify([
      { id: 'binary', namn: 'Binär', typ: 'klassad', fil: 'R/a_binary.tif', klasser: '5=Viktigt' },
      { id: 'sd', namn: 'Osäkerhet', typ: 'kontinuerlig', fil: 'R/a_sd.tif', enhet: 'värde' },
    ]);
    const lr = rad({ id: 'a', art: 'Abborre', lager });
    const varning = { ...SD, kontroll: [{ typ: 'varning' as const, text: 'Upplösningen är grov' }] };
    const fakta = (fil: string) => ({ fakta: fil.includes('binary') ? FAKTA : varning, fel: null });
    const b = bedom({ rad: lr, server: { id: 'a', fel: [] }, fakta: null, silhuett: true, idfel: null, lagerfakta: fakta });
    expect(b.typ).toBe('fel');
    expect(b.fel).toEqual([{ falt: 'lager', text: 'Lagret Binär: skriv vad värdet 10 betyder under Lager i Gemensamt för alla.' }]);
    expect(b.varningar).toEqual([{ text: 'Lagret Osäkerhet: Upplösningen är grov' }]);
    const vantar = bedom({ rad: lr, server: { id: 'a', fel: [] }, fakta: null, silhuett: true, idfel: null, lagerfakta: (fil) => (fil.includes('sd') ? null : fakta(fil)) });
    expect(vantar.fel).toHaveLength(1);
    const ok = bedom({
      rad: rad({ id: 'a', art: 'Abborre', lager: lager.replace('5=Viktigt', '5=Viktigt;10=Mycket viktigt') }),
      server: { id: 'a', fel: [] },
      fakta: null,
      silhuett: true,
      idfel: null,
      lagerfakta: (fil) => ({ fakta: fil.includes('binary') ? FAKTA : SD, fel: null }),
    });
    expect(ok).toEqual({ typ: 'klar', fel: [], varningar: [] });
    const lases = bedom({ rad: lr, server: { id: 'a', fel: [] }, fakta: null, silhuett: true, idfel: null, lagerfakta: () => null });
    expect(lases.typ).toBe('vantar');
  });
  it('ett lager utan typ visar vad som är fel med filen, inte att typen saknas', () => {
    const lager = JSON.stringify([
      { id: 'habitat', namn: 'Habitat', typ: 'klassad', fil: 'R/a_habitat.tif', klasser: '5=Viktigt;10=Mycket viktigt' },
      { id: 'wmean', namn: 'Sannolikhet', fil: 'R/a_wmean.tif' },
    ]);
    const lr = rad({ id: 'a', art: 'Abborre', lager });
    const server = { id: 'a', fel: ["a: lagret Sannolikhet: typ saknas: lagret ska vara klassat eller kontinuerligt", 'a: citering saknas'] };
    const tom = { ...FAKTA, varden: [], min: null, max: null, kontroll: [{ typ: 'fel' as const, text: 'Rastret innehåller inga giltiga värden (bara nodata)' }] };
    const b = bedom({ rad: lr, server, fakta: null, silhuett: true, idfel: null, lagerfakta: (fil) => ({ fakta: fil.includes('wmean') ? tom : FAKTA, fel: null }) });
    expect(b.fel).toEqual([
      { falt: 'lager', text: 'Lagret Sannolikhet: Rastret innehåller inga giltiga värden (bara nodata)' },
      { falt: 'citering', text: 'Citering saknas' },
    ]);
    // En fil som inte gick att läsa.
    const last = bedom({ rad: lr, server, fakta: null, silhuett: true, idfel: null, lagerfakta: (fil) => (fil.includes('wmean') ? { fakta: null, fel: 'Tidsgränsen gick ut' } : { fakta: FAKTA, fel: null }) });
    expect(last.fel[0]).toEqual({ falt: 'lager', text: 'Lagret Sannolikhet: filen gick inte att läsa: Tidsgränsen gick ut' });
    expect(last.fel.map((f) => f.text).join(' ')).not.toContain('typ');
    // Medan filen läses väntar raden, i stället för att visa att typen saknas.
    const lases = bedom({ rad: lr, server: { id: 'a', fel: [server.fel[0]] }, fakta: null, silhuett: true, idfel: null, lagerfakta: (fil) => (fil.includes('wmean') ? null : { fakta: FAKTA, fel: null }) });
    expect(lases).toEqual({ typ: 'vantar', fel: [], varningar: [] });
  });
});

describe('idFel', () => {
  it('id som finns två gånger i omgången, eller redan i katalogen för en ny rad', () => {
    const katalog = new Set(['torsk-2024', 'sparad']);
    expect(
      idFel(
        [
          { id: 'kolja', grundId: null },
          { id: 'kolja', grundId: null },
          { id: 'torsk-2024', grundId: null },
          { id: 'sparad', grundId: 'sparad' },
          { id: null, grundId: null },
        ],
        katalog,
      ),
    ).toEqual([
      'Id:t kolja används av en annan karta i omgången',
      'Id:t kolja används av en annan karta i omgången',
      'Det finns redan en karta med id:t torsk-2024',
      null,
      null,
    ]);
  });
});

describe('fyllFranExcel', () => {
  it('raderna paras på fil_klassad i NFC, tabellens värden skriver över förslag och egna värden', () => {
    const rader = [
      { ...nyRad(NFD), forslag: { titel: 'Gädda uppväxt' }, egna: { titel: 'min titel', art: 'Gädda' } },
      { ...nyRad('NMK Trål/Torsk.tif'), forslag: { titel: 'Torsk' } },
    ];
    const tabell = [
      rad({ fil_klassad: NFD.normalize('NFC'), titel: 'Gädda (tabell)', citering: 'Tabell 2025', visas: 'ja' }),
      rad({ fil_klassad: 'NMK Trål\\Torsk.tif ', livsstadium: 'Vuxen', titel: null }),
      rad({ fil_klassad: 'NMK Trål/Finns inte.tif', titel: 'X' }),
      rad({ fil_klassad: null, titel: 'Utan fil' }),
    ];
    const ut = fyllFranExcel(rader, tabell);
    expect(ut.ifyllda).toBe(2);
    expect(ut.okanda).toEqual(['NMK Trål/Finns inte.tif']);
    expect(ut.rader[0].fil).toBe(NFD);
    expect(ut.rader[0].excel).toEqual({ titel: 'Gädda (tabell)', citering: 'Tabell 2025' });
    expect(ut.rader[0].egna).toEqual({ art: 'Gädda' });
    expect(ut.rader[1].excel).toEqual({ livsstadium: 'Vuxen' });
    expect(sammanstall({}, ut.rader[0]).rad.titel).toBe('Gädda (tabell)');
    // Raderna i omgången är oförändrade.
    expect(rader[0].egna).toEqual({ titel: 'min titel', art: 'Gädda' });
  });
  it('filnyckel jämför i NFC med snedstreck', () => {
    expect(filnyckel(' a\\b.tif ')).toBe('a/b.tif');
    expect(filnyckel(NFD)).toBe(filnyckel(NFD.normalize('NFC')));
  });
});

describe('visningsnamn', () => {
  it('filens namn i NFC, eller hela sökvägen när två filer har samma namn', () => {
    expect(visningsnamn([NFD, 'A/x.tif', 'B/x.tif'])).toEqual(['Gädda uppväxt.tif', 'A/x.tif', 'B/x.tif']);
  });
});

describe('sammanfatta', () => {
  it('räknar utfallen i ord', () => {
    const u = (typ: 'publicerad' | 'utkast' | 'sparad' | 'inte_publicerad' | 'inte_sparad') => ({ fil: 'a', namn: 'a', typ, text: '' });
    expect(sammanfatta([u('publicerad'), u('publicerad'), u('utkast'), u('inte_sparad')])).toBe(
      '2 kartor är publicerade. 1 karta är sparad som utkast. 1 karta gick inte att spara.',
    );
    expect(sammanfatta([u('publicerad'), u('sparad'), u('sparad'), u('inte_publicerad')])).toBe(
      '1 karta är publicerad. 2 kartor är sparade. 1 karta är sparad men inte publicerad.',
    );
  });
});

describe('sammanfatta medan publiceringen pågår', () => {
  it('kartor som publiceras räknas för sig', () => {
    const u = (typ: 'publiceras' | 'inte_sparad') => ({ fil: 'a', namn: 'a', typ, text: '' });
    expect(sammanfatta([u('publiceras'), u('publiceras'), u('inte_sparad')])).toBe('2 kartor publiceras. 1 karta gick inte att spara.');
  });
});

describe('ejPublicerade', () => {
  it('tar bort raderna som lämnades till publiceringen och behåller de andra med sitt utfall', () => {
    const rader = [nyRad('a.tif'), { ...nyRad(NFD), egna: { titel: 'Gädda' } }, nyRad('c.tif')];
    const utfall = [
      { fil: 'a.tif', namn: 'A', typ: 'publiceras' as const, text: 'publiceras' },
      { fil: NFD, namn: 'Gädda', typ: 'inte_sparad' as const, text: 'gick inte att spara: upptaget' },
      { fil: 'c.tif', namn: 'C', typ: 'utkast' as const, text: 'sparad som utkast' },
    ];
    const ut = ejPublicerade(rader, utfall, new Set(['a.tif']));
    expect(ut.rader.map((r) => r.fil)).toEqual([NFD, 'c.tif']);
    expect(ut.rader[0].egna).toEqual({ titel: 'Gädda' });
    expect(ut.utfall.map((x) => x.typ)).toEqual(['inte_sparad', 'utkast']);
  });
});

describe('bortvalda', () => {
  it('rader som försvinner ur omgången och har egna uppgifter, en tabell eller ett sparat utkast', () => {
    const rader = [
      { ...nyRad('a.tif'), egna: { titel: 'Egen' } },
      { ...nyRad('b.tif'), forslag: { titel: 'Bara förslag' } },
      { ...nyRad('c.tif'), grund: rad({ id: 'c' }) },
      { ...nyRad('d.tif'), excel: { citering: 'X' } },
      { ...nyRad(NFD), egna: { art: 'Gädda' } },
    ];
    expect(bortvalda(rader, [NFD.normalize('NFC')]).map((r) => r.fil)).toEqual(['a.tif', 'c.tif', 'd.tif']);
    expect(bortvalda(rader, ['a.tif', 'c.tif', 'd.tif', NFD])).toEqual([]);
  });
});

describe('gemensammaVarden och obenamnda', () => {
  it('filernas värden för rader med de gemensamma klasserna, och de värden som saknar namn', () => {
    expect(
      gemensammaVarden([
        { varden: [5, 10, 0], egnaKlasser: false },
        { varden: [3], egnaKlasser: true },
        { varden: null, egnaKlasser: false },
        { varden: [1, 5], egnaKlasser: false },
      ]),
    ).toEqual([0, 1, 5, 10]);
    const klasser = [
      { varde: 0, namn: '', farg: true },
      { varde: 1, namn: ' ', farg: true },
      { varde: 5, namn: 'Viktigt', farg: true },
      { varde: 7, namn: '', farg: true },
    ];
    expect(obenamnda(klasser, [0, 1, 5, 10])).toEqual([0, 1, 10]);
    expect(obenamnda(null, [0])).toEqual([]);
  });
});

describe('Ko', () => {
  const vantan = () => {
    let klar!: () => void;
    const p = new Promise<void>((ok) => (klar = ok));
    return { p, klar };
  };
  const tick = () => new Promise((ok) => setTimeout(ok, 0));

  it('kör högst max samtidigt, i tur och ordning', async () => {
    const ko = new Ko(2);
    const startade: string[] = [];
    const v = { a: vantan(), b: vantan(), c: vantan() };
    for (const k of ['a', 'b', 'c'] as const) {
      ko.lagg(k, () => {
        startade.push(k);
        return v[k].p;
      });
    }
    await tick();
    expect(startade).toEqual(['a', 'b']);
    expect(ko.antal).toBe(3);
    v.a.klar();
    await tick();
    expect(startade).toEqual(['a', 'b', 'c']);
    v.b.klar();
    v.c.klar();
    await tick();
    expect(ko.antal).toBe(0);
  });

  it('samma nyckel i kön byts ut, forst() flyttar fram och tom() rensar kön', async () => {
    const ko = new Ko(1);
    const startade: string[] = [];
    const forsta = vantan();
    ko.lagg('a', () => {
      startade.push('a');
      return forsta.p;
    });
    ko.lagg('b', async () => void startade.push('b1'));
    ko.lagg('c', async () => void startade.push('c'));
    ko.lagg('b', async () => void startade.push('b2'));
    ko.forst('c');
    await tick();
    expect(startade).toEqual(['a']);
    forsta.klar();
    await tick();
    await tick();
    expect(startade).toEqual(['a', 'c', 'b2']);

    const andra = vantan();
    ko.lagg('d', () => andra.p);
    ko.lagg('e', async () => void startade.push('e'));
    ko.tom();
    andra.klar();
    await tick();
    expect(startade).not.toContain('e');
  });

  it('ett fel i ett anrop stoppar inte kön', async () => {
    const ko = new Ko(1);
    const startade: string[] = [];
    ko.lagg('a', async () => {
      throw new Error('fel');
    });
    ko.lagg('b', async () => void startade.push('b'));
    await tick();
    await tick();
    expect(startade).toEqual(['b']);
  });
});

describe('egen färgskala i redigeringsverktyget', () => {
  const k = (varde: number, farg = true) => ({ varde, namn: String(varde), farg });
  it('börjar med klassernas färger som de är, eller med skalans steg', () => {
    expect(startEgen('hav', [k(0, false), k(5), k(10)])).toBe('#00b0b9,#004851');
    expect(startEgen('hav', null)).toBe('#6ad1e3,#00b0b9,#007681,#004851');
    expect(startEgen('#ff0000,#00ff00', null)).toBe('#ff0000,#00ff00');
  });
  it('en färg vid en klass gör skalan egen med de andra klassernas färger kvar', () => {
    expect(medKlassfarg([k(0, false), k(5), k(10)], 'hav', 10, '#FF0000')).toBe('#00b0b9,#ff0000');
    expect(medKlassfarg([k(5), k(10)], '#111111,#222222', 5, '#333333')).toBe('#333333,#222222');
  });
  it('klasserna behåller sina färger när en klass tappar eller får färg', () => {
    const fore = [k(0, false), k(5), k(10)];
    expect(efterKlassbyte(fore, [k(0, false), k(5, false), k(10)], '#111111,#222222')).toBe('#222222');
    const tre = efterKlassbyte(fore, [k(0), k(5), k(10)], '#111111,#222222');
    expect(tre.split(',').slice(1)).toEqual(['#111111', '#222222']);
    expect(efterKlassbyte(fore, [k(0), k(5), k(10)], 'skog')).toBe('skog');
    expect(efterKlassbyte(fore, [k(0), k(5), k(10)], null)).toBeNull();
  });
});
