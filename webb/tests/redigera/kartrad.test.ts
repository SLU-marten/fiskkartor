// Hjälpfunktionerna för vyn Ny karta och ändra en karta: klasser, fel per fält, förslag, id och text.
import { describe, expect, it } from 'vitest';
import { KATALOG_KOLUMNER, type Rad } from '../../src/redigera/api';
import {
  crsText,
  foreslaFranAndra,
  foreslaKlasser,
  kartaFranRad,
  klasstext,
  medVarden,
  nastaVersion,
  skapaId,
  skrivKlasser,
  storlek,
  tolkaFel,
  tolkaKlasser,
  tomRad,
  uppraknat,
} from '../../src/redigera/kartrad';
import type { Karta } from '../../src/lib/katalog';

const rad = (delar: Partial<Rad>): Rad => ({ ...tomRad(), ...delar });

describe('tomRad', () => {
  it('har alla kolumner som null', () => {
    const r = tomRad();
    expect(Object.keys(r)).toEqual([...KATALOG_KOLUMNER]);
    expect(Object.values(r).every((v) => v === null)).toBe(true);
  });
});

describe('tolkaKlasser och skrivKlasser', () => {
  it('tolkar katalogens text sorterad på värde, med ofärgade klasser', () => {
    expect(tolkaKlasser('10=Mycket viktigt;0=Ej viktigt område; 5 = Viktigt', '0')).toEqual([
      { varde: 0, namn: 'Ej viktigt område', farg: false },
      { varde: 5, namn: 'Viktigt', farg: true },
      { varde: 10, namn: 'Mycket viktigt', farg: true },
    ]);
  });
  it('tom text ger standardklasserna, som i R', () => {
    expect(tolkaKlasser(null, null)).toEqual([
      { varde: 5, namn: 'Viktigt', farg: true },
      { varde: 10, namn: 'Mycket viktigt', farg: true },
    ]);
  });
  it('text som inte går att tolka ger null', () => {
    expect(tolkaKlasser('5 Viktigt', null)).toBeNull();
    expect(tolkaKlasser('5=Viktigt', '7')).toBeNull();
    expect(tolkaKlasser('300=För stort', null)).toBeNull();
  });
  it('skriver klasserna som katalogens text; klasser utan namn hoppas över', () => {
    expect(
      skrivKlasser([
        { varde: 0, namn: 'Ej viktigt område', farg: false },
        { varde: 5, namn: 'Viktigt', farg: true },
        { varde: 7, namn: '  ', farg: true },
        { varde: 10, namn: 'Mycket viktigt', farg: true },
      ]),
    ).toEqual({ klasser: '0=Ej viktigt område;5=Viktigt;10=Mycket viktigt', ofargade: '0' });
    expect(skrivKlasser([{ varde: 5, namn: 'Viktigt', farg: true }])).toEqual({ klasser: '5=Viktigt', ofargade: null });
  });
});

describe('foreslaKlasser', () => {
  const andra = [
    rad({ klasser: '0=Ej viktigt område;5=Viktigt;10=Mycket viktigt', ofargade_klasser: '0' }),
    rad({ klasser: null }),
  ];
  it('ger filens värden namn från andra kartor och standardklasserna', () => {
    expect(foreslaKlasser([0, 5, 10], [], andra)).toEqual([
      { varde: 0, namn: 'Ej viktigt område', farg: false },
      { varde: 5, namn: 'Viktigt', farg: true },
      { varde: 10, namn: 'Mycket viktigt', farg: true },
    ]);
  });
  it('ett okänt värde får inget namn (användaren måste skriva det), och befintliga klasser behålls', () => {
    expect(foreslaKlasser([3, 5], [{ varde: 5, namn: 'Eget namn', farg: false }], [])).toEqual([
      { varde: 3, namn: '', farg: true },
      { varde: 5, namn: 'Eget namn', farg: false },
    ]);
  });
});

describe('medVarden', () => {
  it('filens värden som saknar klass blir rader utan namn, i värdeordning', () => {
    const k = [
      { varde: 5, namn: 'Viktigt', farg: true },
      { varde: 10, namn: 'Mycket viktigt', farg: false },
    ];
    expect(medVarden(k, [0, 5, 10])).toEqual([{ varde: 0, namn: '', farg: true }, ...k]);
    expect(medVarden(k, [5])).toEqual(k);
    expect(medVarden(k, [])).toEqual(k);
  });
});

describe('tolkaFel', () => {
  it('kopplar R:s fel till fältet och skriver fältets namn', () => {
    expect(tolkaFel('torsk-2025: citering saknas', 'torsk-2025')).toEqual({ falt: 'citering', text: 'Citering saknas' });
    expect(tolkaFel('(rad utan id): kalla saknas', null)).toEqual({ falt: 'kalla', text: 'Källa saknas' });
    expect(tolkaFel('x: ar måste ligga mellan 1900 och 2100, inte 1800', 'x')).toEqual({
      falt: 'ar',
      text: 'År måste ligga mellan 1900 och 2100, inte 1800',
    });
    expect(tolkaFel('x: fil_klassad: hittar inte filen N:/a.tif', 'x')).toEqual({
      falt: 'fil_klassad',
      text: 'Klassad fil: hittar inte filen N:/a.tif',
    });
    expect(tolkaFel("Torsk 2: id får bara innehålla små bokstäver a–z, siffror och enkla bindestreck, inte 'Torsk 2' (förslag: torsk-2)", 'Torsk 2').falt).toBe('id');
  });
  it('klassfel hör till klasserna', () => {
    expect(tolkaFel("x: Kan inte tolka klasserna '5'. Skriv dem som 5=Viktigt;10=Mycket viktigt.", 'x').falt).toBe('klasser');
    expect(tolkaFel("x: ofargade_klasser ('7') måste vara värden som finns bland klasserna ('5=A').", 'x').falt).toBe('klasser');
  });
  it('ett okänt fel behåller sin text utan fält', () => {
    expect(tolkaFel('x: något annat', 'x')).toEqual({ falt: null, text: 'Något annat' });
  });
});

describe('skapaId', () => {
  it('som skapa_id i R', () => {
    expect(skapaId('Torsk uppväxt ostkusten 2025')).toBe('torsk-uppvaxt-ostkusten-2025');
    expect(skapaId('Gädda  lek / Öland')).toBe('gadda-lek-oland');
    expect(skapaId('Torsk <20 cm')).toBe('torsk-under-20-cm');
    expect(skapaId('Ga\u0308dda')).toBe('gadda');
  });
});

describe('text', () => {
  it('koordinatsystemet med namn och kod', () => {
    expect(crsText(3006, 'SWEREF99 TM')).toBe('SWEREF 99 TM (EPSG:3006)');
    expect(crsText(3035, 'ETRS89-extended / LAEA Europe')).toBe('ETRS89-extended / LAEA Europe (EPSG:3035)');
    expect(crsText(32633, 'WGS 84 / UTM zone 33N')).toBe('WGS 84 / UTM zone 33N (EPSG:32633)');
    expect(crsText(null, 'Något eget')).toBe('Något eget');
    expect(crsText(null, '')).toBe('Okänt');
  });
  it('storlek i byte', () => {
    expect(storlek(38_000_000)).toBe('38 MB');
    expect(storlek(1_234_567_890)).toBe('1,2 GB');
    expect(storlek(1535)).toBe('2 kB');
    expect(storlek(0)).toBe('0 kB');
  });
  it('uppräkning', () => {
    expect(uppraknat(['0', '5', '10'])).toBe('0, 5 och 10');
    expect(uppraknat(['5'])).toBe('5');
    expect(uppraknat([])).toBe('');
  });
  it('klasserna i översikten', () => {
    expect(
      klasstext([
        { varde: 0, namn: 'Ej viktigt område', farg: false },
        { varde: 5, namn: 'Viktigt', farg: true },
        { varde: 10, namn: 'Mycket viktigt', farg: true },
      ]),
    ).toBe('Viktigt (5), Mycket viktigt (10). Värdet 0 utan färg.');
    expect(klasstext([{ varde: 5, namn: 'Viktigt', farg: true }])).toBe('Viktigt (5)');
  });
});

describe('foreslaFranAndra', () => {
  const andra = [
    rad({ id: 'a', fil_klassad: 'NMK Yngel/Abborre.tif', projekt: 'NMK', kalla: 'Nationell marin kartering (Yngel)', art: 'Abborre', licens: 'CC BY 4.0', kontakt: 'k@slu.se', sprak: 'sv', farg: 'YlGnBu' }),
    rad({ id: 'b', fil_klassad: 'NMK Trål/Torsk.tif', projekt: 'NMK', kalla: 'Nationell marin kartering (Trål)', art: 'Torsk', vetenskapligt_namn: 'Gadus morhua', rodlista: 'VU', simblasa: 'Ja', livsmiljo: 'Demersal', licens: 'CC BY 4.0', kontakt: 'k@slu.se', sprak: 'sv', farg: 'YlGnBu' }),
    rad({ id: 'c', fil_klassad: 'PBS/Torsk.tif', projekt: 'PanBalticScope', kalla: 'PanBalticScope', art: 'torsk', sprak: 'en', licens: 'CC BY 4.0', kontakt: 'k@slu.se', farg: 'YlGnBu' }),
  ];
  it('källa och projekt från kartor i samma mapp, artens uppgifter från kartor över samma art', () => {
    expect(foreslaFranAndra(andra, 'NMK Yngel/Torsk_uppvaxt.tif', 'Torsk')).toEqual({
      projekt: 'NMK',
      kalla: 'Nationell marin kartering (Yngel)',
      licens: 'CC BY 4.0',
      kontakt: 'k@slu.se',
      sprak: 'sv',
      farg: 'YlGnBu',
      vetenskapligt_namn: 'Gadus morhua',
      rodlista: 'VU',
      simblasa: 'Ja',
      livsmiljo: 'Demersal',
    });
  });
  it('utan kartor i mappen gäller det vanligaste', () => {
    const f = foreslaFranAndra(andra, 'Ny mapp/X.tif', null);
    expect(f).toEqual({ licens: 'CC BY 4.0', kontakt: 'k@slu.se', sprak: 'sv', farg: 'YlGnBu' });
  });
});

describe('nastaVersion och kartaFranRad', () => {
  it('nästa version är den högsta plus ett', () => {
    const k = { aktuellVersion: 1, versioner: [{ version: 1 }, { version: 3 }] } as unknown as Karta;
    expect(nastaVersion(k, 1)).toBe(4);
    expect(nastaVersion(null, 2)).toBe(3);
    expect(nastaVersion(null, null)).toBe(1);
  });
  it('en karta för artkortet', () => {
    const k = kartaFranRad(rad({ id: 'torsk', titel: 'Torsk uppväxt', art: 'Torsk', vetenskapligt_namn: 'Gadus morhua', ar: '2025', sprak: 'sv' }));
    expect(k.id).toBe('torsk');
    expect(k.ar).toBe(2025);
    expect(k.falt.art).toBe('Torsk');
    expect(k.falt.vetenskapligt_namn).toBe('Gadus morhua');
  });
});
