# Redigeringsverktyget – plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Mål:** Ett lokalt webbverktyg där Mårten och kollegorna lägger in, ändrar och publicerar kartor och
arter, med samma regler som R-paketet har i dag.

**Arkitektur:**
- **R-paketet `publicering/`** (paketnamn `fiskkartor`) får en lokal httpuv-server (`redigera()`), ett
  JSON-API och bakgrundsjobb i egna R-processer. Kontroller, konvertering, publicering och Git görs av
  paketets funktioner.
- **Gränssnittet** är en Svelte-app i `webb/src/redigera/` med egen ingång `webb/redigera.html`. Den
  byggs till `publicering/inst/redigera/`, som checkas in, och återanvänder portalens komponenter.

**Teknik:**
- R med terra, httpuv (ny i Imports), jsonlite, readxl, writexl, digest och stringi; testthat 3.
- Svelte 5.59, Vite 8, TypeScript 5.9 och OpenLayers 10.11; Vitest och Playwright med axe.

**Spec:** `docs/superpowers/specs/2026-11-26-redigering-design.md`. Skisser:
<https://claude.ai/artifact/BWiPXGL554ThdkNHj5vpuG> (ritytorna Red-Kartor, Red-NyKarta, Red-Omgang,
Red-AndraFlera och Red-NyArt).

## Globala villkor

- **Beroenden:** R får bara httpuv som nytt beroende (i `Imports`). Webben får inga nya npm-paket.
- **Text:** all synlig text är på svenska. Identifierare skrivs på svenska, som i resten av repot, och
  kommentarer likaså. Commits avslutas med repots trailers.
- **Färger och typsnitt:** portalens variabler i `webb/src/stil.css` (`--tema` #007681, `--tema-mork`
  #004851, `--sida` #eef4f6, `--markering` #dce9ee, `--kortkant` #d5e5ea, `--kant` #8c8c8c, `--fel`
  #a80833, `--fel-yta` #fbd7c9, `--notis` #fdf6c4, `--notis-kant` #ffb81c) och Roboto Condensed.
- **Tillgänglighet:** WCAG 2.1 AA. Riktiga `<button>`, `<a>`, `<label>` och `<input>`; axe utan
  anmärkningar i varje vy.
- **Säkerhet (exakt):**
  - servern binder `127.0.0.1` och en ledig port;
  - `GET /?nyckel=<n>` med rätt nyckel sätter kakan `fiskkartor=<n>; HttpOnly; SameSite=Strict; Path=/`
    och svarar 302 till `/`;
  - alla andra anrop kräver kakan och `Host` = `127.0.0.1:<port>` eller `localhost:<port>`, annars 403;
  - alla anrop utom GET och HEAD kräver huvudet `X-Fiskkartor: 1`, annars 403;
  - alla svar har `Referrer-Policy: no-referrer`; gränssnittets filer har `Cache-Control: no-store`;
  - sökvägar från gränssnittet är relativa till `filrot`; `..`, absoluta sökvägar och symlänkar ut ur
    `filrot` ger 400. Kontrollen (`.inom_filrot(filrot, rel)`) jämför `normalizePath(winslash = "/")`
    med ett avslutande `/` på roten (så att `C:/filrot2` inte godtas mot `C:/filrot`), utan hänsyn
    till skiftläge på Windows;
  - `/forhandsvisning/<hash>/<fil>` godtar bara `<hash>` som 16 hexadecimala tecken och `<fil>` som
    `visning.tif`, `visning_3006.tif`, `radata.tif` eller `radata_3006.tif`; `/miniatyr/<hash>.png`
    bara 16 hexadecimala tecken. Samma 16 tecken används som mappnamn på disk;
  - `/data/<rel>` serverar bara publicerade kartfiler i dataträdet: `kartor/.../v<n>/` med filnamnen
    `visning.tif`, `visning_3006.tif`, `radata.tif` eller `radata_3006.tif`, inom `data` (annars 404).
- **Inställningar:** `tools::R_user_dir("fiskkartor", "config")/installningar.json` med `repo`,
  `filrot` och `data`. Cache i `tools::R_user_dir("fiskkartor", "cache")`.
- **Utkast:** `visas` = `utkast` i `katalog.xlsx`.
- **Publicerat skrivs aldrig om:** `publicera()` och `skicka_data()` behåller sina regler.
- **Bygget:** `publicering/inst/redigera/` har fasta filnamn (`assets/[name].js`, `assets/[name].css`),
  inga `.map`-filer, och `publicering/inst/redigera/** -text` i `.gitattributes`. Startsidan heter
  `redigera.html` (Vite behåller ingångens namn), och servern serverar den för `/`.
- **Kartan i verktyget:** portalens `Karta.svelte` med `cartoNyckel: ""` (portalens CARTO-nyckel är
  begränsad till portalens adresser och skulle ge 403 från `127.0.0.1`), inuti `{#key kf.fil}` så
  att kartan anpassar sig efter varje ny fil, och med en `dataUrl` som slutar på `/`.
- **Testmiljöer** får egna inställningar och egen cache: `redigera()` tar `installningsfil` och
  `cachemapp`, så att ett test aldrig läser eller skriver användarens riktiga filer.

### API:et (avtalet mellan Task 12 och Task 13–18)

Alla svar är JSON. Fel ger `{ "fel": "<svensk text>" }` med 400, 403, 404, 409 eller 500. Nycklarna i
JSON följer typerna nedan (camelCase); API-lagret i R döper om från R:s namn (till exempel
`art_kand` → `artKand`, `skala_kalla` → `skalaKalla`). Uppladdade filer sparas med rätt ändelse,
tagen ur `Content-Type` eller ur filens första byte (PNG `89 50 4E 47` → `.png`, JPEG `FF D8` →
`.jpg`, ZIP `50 4B` → `.xlsx`), eftersom readxl och GDAL avgör formatet på ändelsen.

| Anrop | Svar |
|---|---|
| `GET /api/lage` | `Lage` |
| `GET /api/adress` | `{ adress: string }` (adressen med nyckeln, som knappen Öppna i en annan webbläsare kopierar) |
| `PUT /api/installningar` `{repo, filrot, data}` | `Lage` (valdes en mapp inuti källfilernas gemensamma mapp, till exempel `.../Vindkraft lst/Data not in app`, sparas mappen ovanför) |
| `GET /api/kallfiler` | `{ antal, hittas, mapp }`: källfiler som katalogen anger relativt till `filrot` (äldre kartor), hur många som finns där och den första mappen de ligger i (`"Data not in app"`, eller `""`) |
| `POST /api/valj-mapp` `{falt, start, repo}` | `{ sokvag: string \| null }` (öppnar datorns mappdialog; null om man avbryter; 400 där det inte finns någon) |
| `POST /api/valj-filer` `{flera, start, rubrik}` | `{ filer: string[], ovriga: string[] }` (öppnar datorns filfönster för `.tif`/`.tiff`; hela sökvägar, nätverksenheter som `//server/resurs`; `ovriga` är namnen på andra filer som valdes; 400 där det inte finns något) |
| `GET /api/kartor` | `{ kartor: KartRad[] }` |
| `GET /api/kartor/:id` | `KartRad & { publicerad: Karta \| null }` |
| `PUT /api/kartor/:id` `{ rad: Rad, grund: Rad \| null }` | `KartRad` (409 om raden har ändrats i Excel sedan `grund`) |
| `POST /api/kontrollera` `{ rad: Rad }` | `{ fel: string[] }` |
| `GET /api/filer?mapp=<rel>` | `{ mappar: string[], filer: { namn, bytes }[] }` (bara `.tif`/`.tiff`) |
| `POST /api/filfakta` `{ fil }` | `{ jobb }`; resultatet är `Filfakta` |
| `POST /api/forhandsvisning` `{ fil, roll, klasser, ofargadeKlasser, skalaKalla }` | `{ jobb }`; resultatet är `{ url, fil, epsg, hash }`, där `url` slutar på `/` |
| `GET /forhandsvisning/:nyckel/:fil` | filen, med Range-stöd |
| `GET /data/kartor/.../v<n>/<fil>` | en publicerad kartfil ur dataträdet, med Range-stöd (förhandsvisningen när originalet saknas: `POST /api/forhandsvisning` ger 404 och kartan är publicerad med samma källfil) |
| `POST /api/miniatyrer` `{ filer }` | `{ jobb }`; resultatet är `{ [fil]: url }`, PNG under `/miniatyr/` |
| `POST /api/forslag` `{ filer }` | `{ forslag: Forslag[] }` |
| `POST /api/excel` (kropp: .xlsx) | `{ rader: Rad[] }` |
| `POST /api/flera/sammanfatta` `{ ids }` | `{ falt: Record<string, { varde: string \| null, antal: number }[]> }` |
| `POST /api/flera/forhandsvisa` `{ ids, andringar }` | `{ andringar: Andring[] }` |
| `POST /api/flera/spara` `{ ids, andringar }` | `{ andringar: Andring[] }` |
| `POST /api/dolj` `{ ids }` | `{ kartor: KartRad[] }` (sparar `visas` = nej och publicerar raderna direkt; det går fort, eftersom en dold karta inte behöver sina filer) |
| `POST /api/publicera` `{ ids }` | `{ jobb }`; resultatet är `{ id, status, meddelande }[]` |
| `GET /api/skicka` | `Skickas` |
| `POST /api/skicka` | `{ jobb }` |
| `POST /api/borja-om` | `{ fil }` (Excelfilen med de egna ändringarna) |
| `GET /api/jobb/:id` | `Jobb` |
| `POST /api/jobb/:id/avbryt` | `Jobb` |
| `GET /api/arter` | `{ arter: { namn, latin, antal, silhuett: boolean }[] }` |
| `GET /api/silhuetter` | innehållet i `silhuetter.json` |
| `POST /api/silhuett?art=<namn>` (kropp: bild) | `{ w, h, d, kontroll: Kontroll[] }` |
| `PUT /api/silhuett?art=<namn>` (kropp: bild) | `{ w, h, d }` |

Typerna (i `webb/src/redigera/api.ts`, och lika i R):

```ts
type Rad = Record<KatalogKolumn, string | null>;            // KATALOG_KOLUMNER; visas: 'ja' | 'nej' | 'utkast'
type Status = 'utkast' | 'andrad' | 'inte_skickad' | 'publicerad' | 'dold' | 'fel' | 'kontrolleras';
type KartRad = { rad: Rad; status: Status; fel: string[] };
type Lage = { installningar: { repo: string; filrot: string; data: string } | null;
              meddelanden: string[]; kanSkicka: boolean; ejSkickade: number; jobb: string | null;
              mappdialog: boolean; startrepo: string | null };
type Kontroll = { typ: 'ok' | 'varning' | 'fel'; text: string };
type Filfakta = { epsg: number | null; crs: string; upplosning: number; bredd: number; hojd: number;
                  varden: number[] | null; min: number; max: number; nodata: number | null;
                  bytes: number; webbBytes: number; kontroll: Kontroll[] };
type Forslag = { fil: string; titel: string | null; id: string | null; art: string | null;
                 artKand: boolean; livsstadium: string | null; omrade: string | null; ar: number | null;
                 kontinuerlig: string[] };
type Andring = { id: string; falt: string; fore: string | null; efter: string | null };
type Skickas = { kartor: { id: string; titel: string }[]; katalog: boolean; silhuetter: string[];
                 hinder: string[]; inloggning: 'saknas' | 'nekad' | null };
type Jobb = { id: string; typ: string; tillstand: 'pagar' | 'klar' | 'fel' | 'avbrutet';
              andel: number | null; meddelande: string; resultat: unknown };
```

## Review Focus

1. **Svenska tecken och blanksteg i sökvägar** ("Data not in app/data/rst/NMK Trål/Gädda uppväxt.tif",
   med NFD-namn från macOS) hela vägen från filbläddraren till Range-filen. Rätt fil ska visas.
   (Task 11 och Task 12.)
2. **Den gemensamma disken saknas när verktyget startar.** Verktyget ska starta, säga att `filrot`
   inte nås och visa kartlistan med status `kontrolleras`, inte krascha. (Task 12.)
3. **Publicera eller Skicka trycks två gånger, eller i två flikar.** Det andra jobbet ska få 409 med
   texten "Ett jobb pågår redan", och inget ska köras två gånger. (Task 10.)
4. **Någon ändrar en rad i Excel medan verktyget är öppet.** Spara ska läsa filen på nytt, ändra bara
   den egna raden och ge 409 om just den raden har ändrats i Excel. Andra rader rörs inte. (Task 1.)
5. **En rasterfil utan giltiga värden eller med fel koordinatsystem** väljs. Faktarutan ska visa
   kontrollens fel, inte ett serverfel. (Task 12.)

---

### Task 1: Utkast och säker skrivning av katalogen

**Files:**
- Modify: `publicering/R/katalog.R` (`.tolka_visas`, `las_katalog`, `skriv_katalog`, `exportera_csv`)
- Modify: `publicering/R/validera.R` (`validera_rad`), `publicering/R/publicera.R` (`publicera`, `publicera_alla`)
- Test: `publicering/tests/testthat/test-katalog.R`, `test-publicera.R`

**Interfaces:**
- Produces:
  - `las_katalog(sokvag)` ger kolumnen `utkast` (logical) bredvid `visas`; för ett utkast är `visas`
    NA, `utkast` TRUE och `cellfel` NA.
  - `skriv_katalog(df, sokvag)` skriver `utkast` när `utkast` är TRUE, annars `ja`/`nej`; stoppar
    med "visas saknas för <id>" om `visas` är NA och raden inte är ett utkast. Kolumnen `utkast` är
    frivillig (saknas den räknas den som FALSE), så att `migrera_metadata()` och äldre kod fungerar.
  - `spara_rader(sokvag, rader, grunder)`: `rader` är en data.frame med katalogens kolumner och
    `utkast`, `grunder` en lista med samma längd (rad som den lästes, eller NULL för en ny rad).
    Läser filen på nytt. En rad med grund ersätter raden med grundens id (så att ett utkast vars id
    har ändrats inte lämnar en kopia kvar); en rad utan grund läggs till. Stoppar med klass
    `fiskkartor_konflikt` om raden i filen skiljer sig från sin grund, och med klass
    `fiskkartor_dubblett` ("Id <id> finns redan") om det nya id:t redan finns på en annan rad, i
    filen eller bland `rader`. Skriver sedan `katalog.xlsx` och kör alltid `exportera_csv()`, så att
    `katalog.csv` aldrig hamnar ur takt. Returnerar `invisible(sokvag)`.
  - `.skriv_atomiskt(skriv, sokvag)`: kör `skriv(tmp)` och byter namn till `sokvag`. Misslyckas
    namnbytet stoppar den med "Kunde inte spara <fil>. Är filen öppen i Excel? Stäng den och försök
    igen." och lämnar originalet orört.

- [ ] **Step 1: Skriv de fallerande testerna:**
  - `las_katalog läser utkast utan cellfel`: en rad med `visas` = "utkast" ger `utkast` TRUE, `visas`
    NA och `cellfel` NA; "Utkast" (versal) godtas också.
  - `skriv_katalog skriver utkast och stoppar för visas NA`: rundtur `las_katalog(skriv_katalog(df))`
    behåller `utkast`; en rad med NA i `visas` utan utkast ger felet "visas saknas för x".
  - `skriv_katalog lämnar originalet orört när filen inte kan bytas ut`: med en målmapp utan skrivrätt
    (`skip_on_os("windows")`, `Sys.chmod`) är felet texten ovan och den gamla filen är oförändrad.
  - `spara_rader ändrar bara sin rad och ser ändringar i Excel`: katalog med a och b; läs; ändra b
    "för hand" i filen; `spara_rader` för a lyckas och b har kvar handändringen; `spara_rader` för b
    med gammal grund ger klassen `fiskkartor_konflikt`.
  - `spara_rader byter id på ett utkast utan att lämna en kopia`: utkastet x sparas som y med grunden
    x → katalogen har y men inte x; att spara z med id a (finns redan) ger `fiskkartor_dubblett`, och
    två nya rader med samma id i samma anrop likaså.
  - `spara_rader håller katalog.csv i takt`: efter sparningen har `katalog.csv` den nya raden.
  - `skriv_katalog utan kolumnen utkast` fungerar som förut.
  - `publicera_alla hoppar över utkast`: status "utkast" för utkastet, inget i `katalog.json`.
  - `publicera stoppar för ett utkast`: felet innehåller "är ett utkast".
  - `validera_rad rapporterar ett utkasts fel`: ett utkast utan citering ger "citering saknas".
- [ ] **Step 2:** Kör `LANG=C.UTF-8 Rscript -e 'testthat::test_local("publicering", filter = "katalog|publicera")'`.
  Expected: de nya testerna FAIL.
- [ ] **Step 3: Implementera.** `exportera_csv` skriver också `utkast`. `skriv_katalog` och
  `exportera_csv` går via `.skriv_atomiskt`.
- [ ] **Step 4:** Kör hela R-sviten. Expected: godkänt.
- [ ] **Step 5: Commit** `feat(publicering): utkast och säker skrivning av katalogen`.

### Task 2: Dataträdets grund och skicka utan bygge

**Files:**
- Modify: `publicering/R/skicka.R`
- Test: `publicering/tests/testthat/test-skicka.R`

**Interfaces:**
- Produces:
  - `hamta_data(remote, mapp, gren = "data")` skriver `<mapp>/.fiskkartor-grund` med den hämtade
    commitens sha (tom fil om grenen inte finns).
  - `.las_grund(mapp) -> character(1) | NULL` (NULL om filen saknas).
  - `skicka_data(mapp, remote, gren = "data", meddelande, tillat_borttag = FALSE, starta_pages = TRUE)`:
    - finns grunden och grenens sha skiljer sig från den, stoppar den med "Någon annan har skickat
      till grenen data sedan dataträdet hämtades." utan att skicka;
    - `.fiskkartor-grund` skickas aldrig och räknas inte i `kontrollera_storlek`;
    - efter en lyckad push skrivs den nya sha:n till grunden;
    - `.starta_pages()` anropas bara när `starta_pages` är TRUE;
    - är det lokala trädet (`git write-tree`) identiskt med grenens (`FETCH_HEAD^{tree}`) görs ingen
      commit och ingen push. Funktionen returnerar som i dag sha:n osynligt, med attributet
      `skickat` (TRUE eller FALSE), så att den går att anropa igen utan skada.

- [ ] **Step 1: Skriv de fallerande testerna** (med `bar_repo()` och `datatrad()` i testfilen):
  - `en kollegas textändring skrivs inte över`: hämta till A och B; B ändrar `katalog/katalog.json`
    och skickar; A ändrar en annan fil och skickar → felet ovan, och grenen har B:s innehåll.
  - `grunden följer med egna sändningar`: A skickar två gånger i rad utan att hämta igen → båda går.
  - `grunden skickas inte`: efter en sändning finns ingen `.fiskkartor-grund` på grenen.
  - `utan ändringar skickas ingenting`: två sändningar i rad utan ändring; den andra har
    `attr(, "skickat")` FALSE och grenen har fortfarande en enda commit med samma sha.
  - `starta_pages = FALSE startar inget bygge`: `local_mocked_bindings(.starta_pages = function(...) stop("anropad"))`
    och `skicka_data(..., starta_pages = FALSE)` går igenom.
  - `ett dataträd utan grund fungerar som förut`: befintliga tester är oförändrade och gröna.
- [ ] **Step 2:** Kör `... filter = "skicka"`. Expected: de nya testerna FAIL.
- [ ] **Step 3: Implementera.** `.filer_i` utesluter `.fiskkartor-grund`; `git add` får
  `:(exclude).fiskkartor-grund`.
- [ ] **Step 4:** Kör hela R-sviten. Expected: godkänt.
- [ ] **Step 5: Commit** `fix(publicering): skicka_data skriver aldrig över en kollegas ändringar`.

### Task 3: Hashcache för källfilerna

**Files:**
- Create: `publicering/R/kallhash.R`
- Test: `publicering/tests/testthat/test-kallhash.R`

**Interfaces:**
- Produces:
  - `kallhash(filer, cache = .cachefil(), bara_cache = FALSE)`: `filer` är absoluta sökvägar. Ger en
    namngiven character-vektor med sha256 (NA för en fil som saknas). Cachen är en JSON-fil
    `{ "<normaliserad sökväg>": { "bytes", "mtime", "sha256" } }` och räknas om bara när `bytes`
    eller `mtime` skiljer sig. Med `bara_cache = TRUE` räknas ingenting: en fil utan giltig post ger
    NA (för kartlistan, som sedan startar jobbet `hasha`).
  - `.sha256_fil(fil)`: `digest::digest(file = fil, algo = "sha256")`, egen funktion så att den kan
    mockas.
  - `.cachefil()`: `file.path(tools::R_user_dir("fiskkartor", "cache"), "kallhash.json")`.

- [ ] **Step 1: Skriv de fallerande testerna:**
  - `kallhash räknar en gång och använder cachen sedan`: två anrop; `local_mocked_bindings` räknar
    anropen till `.sha256_fil`: 1 per fil totalt.
  - `kallhash räknar om när filen ändras`: skriv om filen med annan storlek → ny hash.
  - `kallhash ger NA för en fil som saknas` och skriver ingen post för den.
  - `kallhash med bara_cache räknar ingenting`: 0 anrop till `.sha256_fil` och NA för en ny fil.
- [ ] **Step 2:** Kör `... filter = "kallhash"`. Expected: FAIL.
- [ ] **Step 3: Implementera** med `file.info()` för storlek och ändringstid, och skriv cachen via
  `.skriv_atomiskt`.
- [ ] **Step 4:** Kör testerna. Expected: PASS.
- [ ] **Step 5: Commit** `feat(publicering): cache för källfilernas sha256`.

### Task 4: Status per karta

**Files:**
- Create: `publicering/R/status.R`
- Test: `publicering/tests/testthat/test-status.R`

**Interfaces:**
- Consumes: `las_katalog` (Task 1), `validera_rad`, `.karta_post` och `.las_kartor`.
- Produces: `karta_status(df, lokalt, webb, hashar, filrot) -> data.frame(id, status, fel)` där `fel`
  är en list-kolumn med texter. `lokalt` och `webb` är listor av kartor nycklade på id (dataträdets och
  grenens `katalog.json`), `hashar` från `kallhash`. Regler, i den här ordningen:
  1. `utkast` om raden är ett utkast (`fel` = `validera_rad`);
  2. `fel` om `validera_rad` ger fel;
  3. `dold` om `visas` är FALSE och kartan aldrig har publicerats (id saknas i `lokalt`). Det gäller
     de 16 dolda raderna från 2025 i dag, som saknar filer och aldrig hamnar i `katalog.json`;
  4. `kontrolleras` om en källfils hash är NA för att filen inte nås (`filrot` saknas) eller inte är
     beräknad än;
  5. `andrad` om id saknas i `lokalt`, om radens text (`.karta_post` utan `versioner`, `metadata` och
     `aktuellVersion`) skiljer sig, om `visas` skiljer sig, eller om källans sha256 skiljer sig från
     `kallaSha256` i den aktuella versionen;
  6. `inte_skickad` om kartan i `lokalt` skiljer sig från den i `webb` eller saknas där;
  7. `dold` om `visas` är FALSE;
  8. annars `publicerad`.

- [ ] **Step 1: Skriv de fallerande testerna**, ett per regel, med `testrad()` och
  `testfilrot()` från `helper-raster.R`: `status utkast`, `status fel`, `status dold för en dold rad
  utan filer som aldrig publicerats`, `status kontrolleras när filrot saknas`, `status andrad för ny
  text`, `status andrad för ny källfil`, `status inte_skickad`, `status dold`, `status publicerad`.
- [ ] **Step 2:** Kör `... filter = "status"`. Expected: FAIL.
- [ ] **Step 3: Implementera** `karta_status`.
- [ ] **Step 4:** Kör testerna. Expected: PASS.
- [ ] **Step 5: Commit** `feat(publicering): status per karta för redigeringsverktyget`.

### Task 5: Förslag ur filnamn och parning av den kontinuerliga filen

**Files:**
- Create: `publicering/R/forslag.R`
- Test: `publicering/tests/testthat/test-forslag.R`

**Interfaces:**
- Produces:
  - `forslag_ur_filnamn(fil, arter) -> list(titel, id, art, art_kand, livsstadium, omrade, ar)`.
    `arter` är kända artnamn (katalogen och `silhuetter.json`). Filnamnet utan ändelse delas på `_`,
    `-` och blanksteg; delar jämförs utan skiftläge och med å, ä, ö → a, a, o (`stringi::stri_trans_general(x, "Latin-ASCII")`).
    Artnamn med flera ord matchas på flera delar i följd. Livsstadier: Lek, Uppväxt, Vuxen. Områden:
    "ostkust"/"ostkusten" → "ostkusten", "vastkust"/"vastkusten" → "västkusten". Årtal: fyra siffror
    1900–2100, det sista. Okänd första del blir `art` med versal och `art_kand` FALSE. Titeln är
    art, livsstadium (gemener) och område; id:t är `skapa_id(paste(titel, ar))`.
  - `para_kontinuerlig(fil_klassad, alla_filer, upptagna) -> character()`: filer i `alla_filer`
    (relativa sökvägar under `filrot`) med samma filnamn (utan skiftläge, NFC) men annan sökväg, och
    som inte finns i `upptagna` (katalogens `fil_klassad`).
  - `lista_tif(filrot) -> character()`: alla `.tif`/`.tiff` under `filrot`, relativa, med `/`.

- [ ] **Step 1: Skriv de fallerande testerna** med de här exakta fallen:

```r
expect_equal(forslag_ur_filnamn("Grasej_vuxen_vastkusten_2025.tif", arter)[c("art", "livsstadium", "omrade", "ar", "titel", "id")],
             list(art = "Gråsej", livsstadium = "Vuxen", omrade = "västkusten", ar = 2025L,
                  titel = "Gråsej vuxen västkusten", id = "grasej-vuxen-vastkusten-2025"))
expect_equal(forslag_ur_filnamn("Svart smörbult_uppväxt_västkust_2021.tif", arter)$art, "Svart smörbult")
f <- forslag_ur_filnamn("Blavitling_vuxen_vastkusten_2025.tif", arter)
expect_equal(f$art, "Blavitling"); expect_false(f$art_kand)
expect_null(forslag_ur_filnamn("karta.tif", arter)$livsstadium)
alla <- c("data/data/rst/NMK Ryssja/Berggylta_uppväxt_västkust_2021.tif",
          "data/rst/NMK Ryssja/Berggylta_uppväxt_västkust_2021.tif",
          "data/rst/NMK Trål/r/proj_Marulk.tif", "data/data/rst/NMK Trål/proj_Marulk.tif")
expect_equal(para_kontinuerlig(alla[1], alla, upptagna = alla[c(1, 4)]), alla[2])
expect_equal(para_kontinuerlig(alla[4], alla, upptagna = alla[c(1, 4)]), alla[3])
```

  Med `arter <- c("Gråsej", "Svart smörbult", "Torsk", "Berggylta")`.
- [ ] **Step 2:** Kör `... filter = "forslag"`. Expected: FAIL.
- [ ] **Step 3: Implementera** de tre funktionerna.
- [ ] **Step 4:** Kör testerna. Expected: PASS.
- [ ] **Step 5: Commit** `feat(publicering): förslag ur filnamn och parning av kontinuerliga filer`.

### Task 6: Ändra fält i flera kartor

**Files:**
- Create: `publicering/R/flera.R`
- Test: `publicering/tests/testthat/test-flera.R`

**Interfaces:**
- Produces:
  - `FLERA_SPARRADE <- c("id", "titel", "fil_klassad", "fil_kontinuerlig")`.
  - `sammanfatta_falt(df, ids) -> list`: för varje kolumn i `KATALOG_KOLUMNER` utom de spärrade en
    data.frame `(varde, antal)`, sorterad på antal (fallande) och sedan värde; NA räknas som eget värde.
  - `andra_flera(df, ids, andringar) -> list(df, andringar)`: `andringar` är en namngiven lista
    kolumn → nytt värde; NULL eller "" betyder "behåll". Spärrade kolumner ger fel "Fältet <namn> kan
    bara ändras en karta i taget". Ger den nya data.frame:n och en data.frame `(id, falt, fore, efter)`
    med bara verkliga ändringar.

- [ ] **Step 1: Skriv de fallerande testerna:**
  - `sammanfatta_falt räknar värden`: tre kartor med livsmiljö "Demersal (bottennära)" ×2 och NA ×1
    ger två rader, den vanligaste först.
  - `andra_flera ändrar bara angivna fält och listar ändringarna`: citering för två av tre id; tomt
    värde för kontakt ändrar inget; `andringar` har 2 rader (en per id), och värden som redan var lika
    ger ingen rad.
  - `andra_flera vägrar titel och filer`: `andringar = list(titel = "x")` ger felet ovan.
- [ ] **Step 2:** Kör `... filter = "flera"`. Expected: FAIL.
- [ ] **Step 3: Implementera.**
- [ ] **Step 4:** Kör testerna. Expected: PASS.
- [ ] **Step 5: Commit** `feat(publicering): ändra fält i flera kartor`.

### Task 7: Silhuett för en ny art

**Files:**
- Modify: `publicering/R/silhuetter.R`, `publicering/inst/skript/silhuetter.R`
- Test: `publicering/tests/testthat/test-silhuetter.R`

**Interfaces:**
- Consumes: `silhuett`, `monster_sidhuvud`, `monster_meny` och `testbild()` i testfilen.
- Produces:
  - `MONSTERARTER` flyttas från skriptet till `R/silhuetter.R` (skriptet använder paketets).
  - `granska_silhuett(fil) -> list(silhuett, kontroll)`: `silhuett(fil)` plus kontrollen
    `[{typ:"ok", text:"Bakgrunden är vit|svart|genomskinlig och skildes från fisken"},
    {typ:"ok"|"varning", text:"En sammanhängande form"|"<n> delar"}]`, och `{typ:"fel"}` om
    silhuetten täcker hela bilden ("Bakgrunden gick inte att skilja från fisken").
  - `spara_silhuett(fil, art, assets) -> list(w, h, d)`: lägger till eller ersätter `art` i
    `<assets>/silhuetter.json` (nycklar sorterade i svensk ordning) och skriver om båda mönstren med
    `MONSTERARTER`. Allt via `.skriv_atomiskt`.

- [ ] **Step 1: Skriv de fallerande testerna:**
  - `spara_silhuett lägger till arten under katalogens namn`: en tom `silhuetter.json` och en
    testbild ger nyckeln "Hälleflundra" och mönsterfiler som finns.
  - `granska_silhuett varnar för flera delar och felar för en hel bild`: en bild utan bakgrund
    (allt i samma färg) ger `typ` "fel".
  - `skriptet och paketet ger samma mönster`: `monster_meny(s, MONSTERARTER)` är identisk före och
    efter flytten (jämför med en sparad sha256 av `webb/src/assets/arter/monster-meny.svg` när
    `silhuetter.json` läses in).
- [ ] **Step 2:** Kör `... filter = "silhuetter"`. Expected: FAIL.
- [ ] **Step 3: Implementera.**
- [ ] **Step 4:** Kör testerna. Expected: PASS.
- [ ] **Step 5: Commit** `feat(publicering): spara silhuetten för en ny art`.

### Task 8: Inställningar och Git på main

**Files:**
- Create: `publicering/R/installningar.R`, `publicering/R/gitmain.R`
- Test: `publicering/tests/testthat/test-installningar.R`, `test-gitmain.R`

**Interfaces:**
- Produces:
  - `las_installningar(fil = .installningsfil()) -> list(repo, filrot, data) | NULL` och
    `spara_installningar(repo, filrot, data, fil = .installningsfil())`. `spara_installningar`
    kontrollerar att `repo` har `katalog/katalog.xlsx` och att `filrot` finns; `data` får saknas.
    Sökvägarna sparas normaliserade med `/`.
  - `git_lage(repo) -> list(gren, ren, andrade, fore, efter, kan_pusha)`:
    - `gren` är aktuell gren;
    - `andrade` är ändrade eller köade filer utöver `KATALOG_FILER` och `SILHUETT_FILER`;
    - `fore`/`efter` är antal commits före och efter `origin/main` efter `git fetch`;
    - `kan_pusha` från `git push --dry-run`, tolkad av `.tolka_push(utskrift, ok)`: TRUE om pushen
      gick eller avvisades för att `main` ligger före ("non-fast-forward", "fetch first",
      "rejected"); FALSE bara för behörighetsfel ("403", "Permission", "denied", "not allowed",
      "Authentication failed"); NA annars (till exempel inget nätverk), med utskriften som meddelande.
  - `KATALOG_FILER <- c("katalog/katalog.xlsx", "katalog/katalog.csv")` och
    `SILHUETT_FILER <- file.path("webb/src/assets/arter", c("silhuetter.json", "monster-sidhuvud.svg", "monster-meny.svg"))`.
  - `hamta_main(repo) -> character(1)`: `git pull --ff-only` på `main`. Ger "" om det gick, annars en
    svensk förklaring (repot står inte på main, egna ändringar krockar, osv.).
  - `skicka_main(repo, meddelande) -> list(skickat, sha)`: stoppar om `git_lage` visar annan gren än
    main, `andrade` ej tom, eller `efter > 0`. Köar bara `KATALOG_FILER` och `SILHUETT_FILER` som har
    ändrats (`git add -- <fil>`), committar och pushar. Ingen ändring ger `skickat = FALSE`.

- [ ] **Step 1: Skriv de fallerande testerna** mot ett lokalt bart repo (som `bar_repo()` i
  test-skicka.R, flyttad till `helper-git.R`):
  - `installningar sparas och läses` (i en `withr::local_tempdir()`), och fel för ett repo utan katalog.
  - `skicka_main skickar bara katalogen och silhuetterna`: en ändrad `README.md` gör att den stoppar
    med texten "Andra filer är ändrade: README.md"; när bara katalogen är ändrad hamnar exakt den i
    commiten (`git show --name-only`).
  - `skicka_main stoppar när main ligger före`: en annan klon pushar först → stoppar med "Någon annan
    har skickat till main".
  - `skicka_main stoppar på en annan gren`.
  - `hamta_main förklarar en krock`.
  - `kan_pusha är TRUE när main bara ligger före`: en annan klon har pushat; `git_lage` ger
    `efter` 1 och `kan_pusha` TRUE.
  - `.tolka_push skiljer behörighet från krock`: exempeltexter från GitHub ("remote: Permission to
    SLU-marten/fiskkartor.git denied", "The requested URL returned error: 403") ger FALSE,
    "! [rejected] main -> main (fetch first)" ger TRUE och "Could not resolve host" ger NA.
- [ ] **Step 2:** Kör `... filter = "installningar|gitmain"`. Expected: FAIL.
- [ ] **Step 3: Implementera** med paketets `.git()`.
- [ ] **Step 4:** Kör hela R-sviten. Expected: godkänt.
- [ ] **Step 5: Commit** `feat(publicering): inställningar och säker Git på main`.

### Task 9: Skicka allt och börja om

**Files:**
- Create: `publicering/R/skicka_allt.R`
- Test: `publicering/tests/testthat/test-skicka_allt.R`

**Interfaces:**
- Consumes: `skicka_data` (Task 2), `git_lage`, `skicka_main`, `hamta_main` (Task 8), `karta_status`
  (Task 4).
- Produces:
  - `vad_skickas(inst) -> Skickas` (se API-typen): kartor med status `inte_skickad`, om katalogen eller
    silhuetterna har ändrats, och `hinder` (texter) från förkontrollerna.
  - `skicka_allt(inst, framsteg = function(andel, text) NULL) -> list(data, main, bygge)` i ordningen:
    1. förkontroll: grenen `data` mot grunden och `git_lage(repo)`; ett hinder stoppar innan något
       skickas;
    2. `skicka_data(inst$data, remote, starta_pages = FALSE)`;
    3. `skicka_main(inst$repo, meddelande)`;
    4. om `skicka_main` inte skickade något: `.starta_pages(remote)`.

    Misslyckas steg 3 stoppar den med "Dataträdet är skickat men inte katalogen. Webbplatsen har inte
    ändrats. Försök igen." Ett nytt försök kör alla steg igen: `skicka_data` skickar ingenting när
    dataträdet redan är skickat (Task 2), så bara `main` skickas.
  - `borja_om(inst) -> character(1)`: sparar raderna med status `utkast`, `andrad` och `fel` i
    `<dirname(inst$data)>/mina-andringar/mina-andringar-<ÅÅÅÅ-MM-DD-HHMM>.xlsx`, återställer
    `KATALOG_FILER` och `SILHUETT_FILER` till `origin/main` (`git checkout origin/main -- <filer>`),
    kör `hamta_main`, döper om `inst$data` till `<data>-gammal-<tid>` och kör `hamta_data` på nytt.
    Ger sökvägen till Excelfilen.
  - `remote` hämtas med `git -C <repo> remote get-url origin`.

- [ ] **Step 1: Skriv de fallerande testerna** med två kloner och ett bart repo som både `main` och
  `data` (helpers i `helper-git.R`):
  - `skicka_allt skickar data före main och startar inget eget bygge när main skickas`:
    `local_mocked_bindings(.starta_pages = ...)` räknar 0 anrop; båda grenarna har de nya filerna.
  - `skicka_allt startar ett bygge när main inte har något nytt`: 1 anrop.
  - `skicka_allt skickar ingenting när någon annan har skickat`: B skickar först; A:s anrop stoppar
    och grenen `data` har B:s innehåll.
  - `ett misslyckat main går att försöka igen`: mocka `skicka_main` att stoppa första gången; andra
    anropet skickar bara main (grenen `data` har fortfarande en enda commit, med samma sha).
  - `nya kartor skickas även när grunden är lika med grenen`: publicera en ny karta lokalt utan att
    något annat har hänt; `skicka_allt` skickar den.
  - `borja_om sparar de egna raderna och hämtar på nytt`: Excelfilen finns och har utkastet; den gamla
    datamappen finns kvar under nytt namn.
- [ ] **Step 2:** Kör `... filter = "skicka_allt"`. Expected: FAIL.
- [ ] **Step 3: Implementera.**
- [ ] **Step 4:** Kör hela R-sviten. Expected: godkänt.
- [ ] **Step 5: Commit** `feat(publicering): skicka allt i rätt ordning, och börja om`.

### Task 10: Bakgrundsjobb

**Files:**
- Create: `publicering/R/jobb.R`
- Test: `publicering/tests/testthat/test-jobb.R`

**Interfaces:**
- Produces:
  - `starta_jobb(typ, arg, mapp = .jobbmapp(), andrar = typ %in% c("publicera", "skicka", "borja_om", "hamta_data"))`
    → jobbets id. Skriver `<mapp>/<id>/arg.json` och `startad` (tidpunkt), och startar
    `system2(.rscript(), c("-e", .jobbuttryck(fil)), wait = FALSE, stdout = "<id>/stdout.log", stderr = "<id>/stderr.log")`
    (två filer: samma fil för båda ger låsningsfel på Windows). Pågår redan ett jobb med `andrar`
    TRUE och det nya har `andrar` TRUE stoppar den med klass `fiskkartor_upptagen` och texten "Ett
    jobb pågår redan". "Pågår" avgörs med `jobb_lage()`, så att ett dött jobb inte låser.
  - `.jobbuttryck(fil)`: `library(fiskkartor)` och `fiskkartor:::kor_jobb(fil)` när paketet är
    installerat, annars `pkgload::load_all("<paketets källmapp>")` först (för utvecklare).
  - `kor_jobb(fil)`: skriver först `Sys.getpid()` till `<id>/pid` (`system2` med `wait = FALSE` ger
    ingen pid), läser `arg.json`, kör `JOBBTYPER[[typ]](arg, framsteg)` och skriver `status.json`
    (`Jobb`) via `.skriv_atomiskt` före, under (`framsteg(andel, text)`) och efter. Fel ger
    `tillstand` "fel" med felets text. `framsteg` stoppar med "avbrutet" när filen
    `<mapp>/<id>/avbryt` finns.
  - `.lever(pid) -> logical`: `tools::pskill(pid, 0L)` på macOS och Linux; på Windows
    `system2("tasklist", c("/FI", sprintf("PID eq %d", pid), "/NH"), stdout = TRUE)` och sant om pid:en
    står i utskriften.
  - `jobb_lage(id, mapp) -> Jobb`: är `tillstand` "pagar" men processen lever inte (eller saknas
    `pid` 60 s efter `startad`), blir jobbet "fel" med de sista 20 raderna ur `stderr.log`, till exempel
    när R kraschar eller ett paket saknas innan `tryCatch` hinner fånga något.
  - `avbryt_jobb(id, mapp)`: skriver `avbryt`; finns ingen statusändring inom 5 s dödas processen
    (`tools::pskill(pid)`) och statusen blir "avbrutet".
  - `JOBBTYPER`: en lista `typ → function(arg, framsteg)` som Task 12 fyller:
    `filfakta`, `forhandsvisning`, `miniatyrer`, `publicera`, `skicka`, `borja_om`, `hasha` och
    `hamta_data`. `hamta_data` räknas också som ändrande.

- [ ] **Step 1: Skriv de fallerande testerna** (jobben körs i testprocessen med `kor_jobb()` där det
  går, och i en riktig process i ett test):
  - `kor_jobb skriver förlopp och resultat` med en testtyp som anropar `framsteg(0.5, "halvvägs")`.
  - `kor_jobb fångar fel`: `tillstand` "fel" och felets text.
  - `ett andrande jobb i taget`: två `starta_jobb("publicera", ...)` → det andra ger
    `fiskkartor_upptagen`.
  - `avbryt stoppar ett jobb`: testtyp som loopar med `framsteg` → "avbrutet".
  - `ett jobb vars process har dött blir fel och låser inte`: `status.json` "pagar", en `pid` och
    `local_mocked_bindings(.lever = function(pid) FALSE)`; `jobb_lage` ger "fel" med slutet av
    `stderr.log`, och ett nytt ändrande jobb går att starta.
  - `ett jobb utan pid efter 60 s blir fel` (med `startad` satt 61 s bakåt).
  - `ett jobb körs i en egen process` (skip om `Rscript` saknas): `starta_jobb` för en testtyp som
    skriver en fil; vänta högst 30 s på "klar".
- [ ] **Step 2:** Kör `... filter = "jobb"`. Expected: FAIL.
- [ ] **Step 3: Implementera.** `.rscript()` är `file.path(R.home("bin"), "Rscript")` (`.exe` på Windows).
- [ ] **Step 4:** Kör testerna. Expected: PASS.
- [ ] **Step 5: Commit** `feat(publicering): bakgrundsjobb i egna R-processer`.

### Task 11: Servern: nyckel, kaka, filer och Range

**Files:**
- Create: `publicering/R/server.R`
- Modify: `publicering/DESCRIPTION` (httpuv i Imports), `publicering/NAMESPACE` (export `redigera`)
- Test: `publicering/tests/testthat/test-server.R`

**Interfaces:**
- Produces:
  - `serva_fil(sokvag, range = NULL, typ = NULL) -> list(status, headers, body)`:
    - utan `range`: 200 med hela filen;
    - `bytes=a-b`, `bytes=a-` och `bytes=-n`: 206 med `Content-Range: bytes a-b/total` och exakt de
      byten, lästa med `seek()` och `readBin()`;
    - utanför filen eller trasigt: 416 med `Content-Range: bytes */total`;
    - alltid `Accept-Ranges: bytes`.
  - `skapa_app(lage) -> list(call = function(req))`: `lage` är en miljö med `nyckel`, `port`,
    `rutter` (Task 12) och `webbmapp` (`system.file("redigera", package = "fiskkartor")`). Ordning:
    `Host`-kontroll → `/?nyckel=` (kaka och 302) → kakan → `X-Fiskkartor` för andra metoder än GET
    och HEAD → rutterna → gränssnittets filer med `Cache-Control: no-store` (`/` och okända sökvägar
    utanför `/api/` ger `redigera.html`, som bygget i Task 13 heter). Alla svar får
    `Referrer-Policy: no-referrer`.
  - `.inom_filrot(filrot, rel) -> character(1)`: den absoluta sökvägen, eller fel (400) enligt
    Globala villkor.
  - `redigera(port = NULL, oppna = interactive(), installningsfil = .installningsfil(), cachemapp = .cachemapp())`:
    skapar `lage` (med `installningsfil` och `cachemapp`, som alla rutter och jobb använder), startar
    `httpuv::startServer("127.0.0.1", port, app)`, skriver adressen i konsolen och öppnar
    webbläsaren. Den kör `httpuv::service()` tills man trycker Esc/Ctrl+C, och stänger servern i
    `on.exit`.

- [ ] **Step 1: Skriv de fallerande testerna** med falska `req`-miljöer (`HTTP_HOST`,
  `REQUEST_METHOD`, `PATH_INFO`, `QUERY_STRING`, `HTTP_COOKIE`, `HTTP_X_FISKKARTOR`, `HTTP_RANGE`):
  - `serva_fil svarar 206 med rätt byte`: en fil med 5000 slumpbyte; `bytes=100-199` ger 206,
    `Content-Range` "bytes 100-199/5000" och de 100 byten; `bytes=4900-` och `bytes=-100` ger
    samma 100 sista byte; `bytes=6000-` ger 416.
  - `nyckeln blir en kaka`: `/?nyckel=rätt` ger 302 till `/` och `Set-Cookie` med `HttpOnly` och
    `SameSite=Strict`; `/?nyckel=fel` ger 403.
  - `utan kaka eller med fel Host blir det 403`: `HTTP_HOST` "evil.example:1234" ger 403 även med kaka.
  - `ändrande anrop kräver X-Fiskkartor`: POST utan huvudet ger 403.
  - `alla svar har Referrer-Policy` och gränssnittets filer `Cache-Control: no-store`.
  - `/ ger redigera.html`, liksom `/kartor`, men `/api/okand` ger 404.
  - `.inom_filrot vägrar en grannmapp med samma början`: rötterna `<tmp>/rot` och `<tmp>/rot2`;
    `../rot2/x.tif` ger fel, liksom en absolut sökväg; på Windows godtas annat skiftläge i roten.
  - `forhandsvisning och miniatyr godtar bara vitlistade namn`: `/forhandsvisning/xyz/visning.tif` och
    `/forhandsvisning/<16 hex>/annat.tif` ger 404.
  - `sökvägar med svenska tecken och blanksteg`: `serva_fil` på "Gädda uppväxt ö.tif" (NFD-namn på
    disk) via den URL-avkodade sökvägen ger 206.
  - `en riktig server svarar` (skip om `curl` saknas): starta på en ledig port, `curl -r 0-9` med
    kakan ger 206 och 10 byte.
- [ ] **Step 2:** Kör `... filter = "server"`. Expected: FAIL.
- [ ] **Step 3: Implementera.**
- [ ] **Step 4:** Kör hela R-sviten. Expected: godkänt.
- [ ] **Step 5: Commit** `feat(publicering): lokal server med kaka och Range-stöd`.

### Task 12: API:et

**Files:**
- Create: `publicering/R/api.R` (rutterna), `publicering/R/jobbtyper.R` (`JOBBTYPER`), `publicering/R/filfakta.R`
- Test: `publicering/tests/testthat/test-api.R`, `test-filfakta.R`

**Interfaces:**
- Consumes: allt från Task 1–11.
- Produces: rutterna i tabellen "API:et", som `rutter` i `lage`. Varje rutt är
  `function(req, lage) -> svar` och returnerar en lista som blir JSON (`auto_unbox = TRUE`,
  `null = "null"`, `na = "null"`).
  - `filfakta(fil) -> Filfakta`: koordinatsystem (`epsg_kod`, `terra::crs(describe = TRUE)$name`),
    upplösning, bredd, höjd, min och max, unika värden om de är högst 50 (annars NULL), nodata, storlek,
    `webbBytes` (uppskattning: storleken på en tillfällig COG gjord med `skriv_cog` i
    förhandsvisningen, eller 0,2 × storleken tills den finns), och `kontroll` från `validera_raster`
    (inga fel ger `ok`-rader för koordinatsystem, nodata och värden). Ett fel i läsningen ger en
    `fel`-rad, inte ett serverfel.
  - Jobbtypen `forhandsvisning` får `fil`, `roll`, `klasser`, `ofargadeKlasser` och `skalaKalla`, och
    anropar `skriv_cog()` med dem (utan klasser stoppar `skriv_cog()` på till exempel värdet 0 i
    PanBalticScope, och utan `skala_kalla` på en tvetydig kontinuerlig fil):
    - har en klassad karta inga klasser än, blir filens egna värden preliminära klasser (namnet är
      värdet); har den fler än 50 värden blir det felet "Filen har för många olika värden för en
      klassad karta. Är det en kontinuerlig fil?";
    - nyckeln är de 16 första tecknen i sha256 av källfilens sha256, roll, klasser, ofärgade klasser
      och skala, så att klassad och kontinuerlig förhandsvisning av samma fil inte krockar;
    - COG:en skrivs till `<cache>/forhandsvisning/<nyckel>/visning.tif` (eller `radata.tif` för en
      kontinuerlig), och `_3006`-kopian som i publiceringen när källan har ett annat
      koordinatsystem. En befintlig återanvänds;
    - resultatet är `{ url: "/forhandsvisning/<nyckel>/", fil, epsg, hash: <nyckel> }`.
  - Jobbtypen `miniatyrer` gör en PNG på högst 160 px bredd per fil med terra (`aggregate` till rätt
    storlek, klassade färger ur havsskalan, nodata genomskinligt) till
    `<cache>/miniatyrer/<16 första tecknen i källans sha256>.png`.
  - `POST /api/dolj` sparar `visas` = nej med `spara_rader` och kör `publicera()` för raderna i
    serverprocessen (en dold karta läser inga filer).
  - `GET /api/lage` fungerar också när `filrot` inte nås: `meddelanden` säger "Den gemensamma disken
    (<filrot>) går inte att nå." och kartorna får status `kontrolleras`.
  - **Vid start** (i `redigera()`, och efter `PUT /api/installningar`): `hamta_main(repo)`; ett fel
    blir ett meddelande i `Lage`. Saknas dataträdet, eller är mappen tom, startas jobbet `hamta_data`.
    `kanSkicka` kommer från `git_lage(repo)$kan_pusha`; är den FALSE säger `meddelanden` "Du kan ändra
    och publicera här, men inte skicka till webbplatsen. Be Mårten lägga till dig som medarbetare på
    GitHub-repot SLU-marten/fiskkartor."
  - `GET /api/kartor` använder `kallhash(..., bara_cache = TRUE)`. Saknas någon hash startar den
    jobbet `hasha` (om det inte redan pågår), och gränssnittet läser listan igen när jobbet är klart.

- [ ] **Step 1: Skriv de fallerande testerna** mot en testmiljö (`helper-redigera.R`: tillfälligt
  repo med katalog, filrot med `testraster()`, dataträd, bart repo som `origin`):
  - `GET /api/kartor ger rader och status`.
  - `PUT /api/kartor sparar ett utkast` och `409 när raden har ändrats i Excel`.
  - `POST /api/kontrollera ger svenska fel`.
  - `GET /api/filer visar bara tif under filrot och vägrar ..`: `mapp=../` ger 400, och en mapp som
    heter "NMK Trål" med filen "Gädda uppväxt.tif" (NFD-namn på disk) listas och går att välja.
  - `vid start: kanSkicka FALSE ger meddelandet om skrivrätt`, och `ett saknat dataträd startar
    hamta_data` (mocka `git_lage` och `hamta_data`).
  - `filfakta för en bra fil, en fil utan värden och en fil med fel koordinatsystem`: kontrollen har
    `ok` respektive `fel`, och ingen 500.
  - `forhandsvisning ger en COG som serveras med Range` (kör jobbet med `kor_jobb`).
  - `forhandsvisning av en fil med värdet 0 och klasserna 0, 5 och 10` går igenom, och `utan klasser
    används filens värden`.
  - `klassad och kontinuerlig förhandsvisning av samma fil får olika nycklar`.
  - `uppladdningar får rätt ändelse`: en PNG skickad som `application/octet-stream` sparas som
    `.png`, en Excelfil som `.xlsx`.
  - `POST /api/dolj döljer och publicerar`: kartan har `visas` FALSE i dataträdets `katalog.json`.
  - `JSON-nycklarna följer typerna`: `POST /api/forslag` ger `artKand` och `omrade`.
  - `POST /api/forslag`, `POST /api/flera/forhandsvisa` och `POST /api/flera/spara`.
  - `POST /api/publicera ger 409 medan ett andrande jobb pågår`.
  - `GET /api/lage när filrot saknas`.
  - `POST /api/excel läser en tabell med fil_klassad`.
  - `GET /api/arter` och `POST /api/silhuett?art=...` med en testbild.
- [ ] **Step 2:** Kör `... filter = "api|filfakta"`. Expected: FAIL.
- [ ] **Step 3: Implementera.** Uppladdade filer (Excel, bilder) läses från `req$rook.input` till en
  tillfällig fil, högst 20 MB (annars 400).
- [ ] **Step 4:** Kör hela R-sviten. Expected: godkänt.
- [ ] **Step 5: Commit** `feat(publicering): API för redigeringsverktyget`.

### Task 13: Gränssnittets grund

**Files:**
- Create: `webb/redigera.html`, `webb/vite.redigera.config.ts`, `webb/src/redigera/main.ts`,
  `webb/src/redigera/App.svelte`, `webb/src/redigera/api.ts`, `webb/src/redigera/rutt.ts`,
  `webb/src/redigera/text.ts`, `webb/src/redigera/komponenter/Huvud.svelte`,
  `webb/src/redigera/komponenter/Skicka.svelte`, `webb/src/redigera/komponenter/Jobbrad.svelte`,
  `webb/src/redigera/vyer/Installningar.svelte`, `webb/tests/redigera/hjalp.ts`,
  `webb/tests/redigera/grund.spec.ts`, `.gitattributes`
- Modify: `webb/package.json` (skript `build:redigera`), `webb/src/lib/arter.ts`,
  `webb/playwright.config.ts` (`testMatch` även `redigera/*.spec.ts`), `.github/workflows/test.yml`

**Interfaces:**
- Produces:
  - `api.ts`: `hamta<T>(sokvag, init?) : Promise<T>` (lägger till `X-Fiskkartor: 1` på allt utom GET,
    kastar `ApiFel` med svarets `fel`), typerna i "API:et", och `vantaJobb(id, (j: Jobb) => void): Promise<Jobb>`
    (frågar var 500 ms).
  - `rutt.ts`: vyerna `kartor | ny | karta/:id | omgang | flera | arter | installningar` i hashen.
  - `arter.ts`: `anvandSilhuetter(s: Record<string, Silhuett>)` byter de inbyggda silhuetterna;
    portalens beteende är oförändrat.
  - `Huvud.svelte`: bandet som i skissen, länkarna Kartor och Arter, "<n> ändringar är inte
    skickade" och knappen "Skicka till webbplatsen".
  - `Skicka.svelte`: en dialog (`<dialog>` med fokus på rubriken) som visar `Skickas`, hindren och
    förloppet, och vid "Någon annan har skickat" knappen "Börja om från deras version".
  - `Jobbrad.svelte`: förlopp (`<progress>` med etikett) och "Avbryt".
  - `Installningar.svelte`: tre textfält (repo, källfiler, dataträd) med förklaringar, visas när
    `Lage.installningar` är null.
  - `tests/redigera/hjalp.ts`: `startaRedigering(page, svar)` som serverar det byggda gränssnittet med
    `startaRangeServer` och besvarar `/api/**` med `page.route` ur ett låtsas-API (`svar`).

- [ ] **Step 1: Skriv de fallerande testerna** i `grund.spec.ts`:
  - `inställningarna visas första gången` och sparas med `PUT /api/installningar`.
  - `sidhuvudet visar antalet ändringar som inte är skickade` ("3 ändringar är inte skickade").
  - `Skicka visar vad som skickas och förloppet`, och vid ett hinder knappen "Börja om från deras
    version".
  - `ändrande anrop har X-Fiskkartor` (kontrolleras i låtsas-API:et).
  - `axe utan anmärkningar` på inställningarna och med Skicka-dialogen öppen.
  - Vitest `tests/redigera/api.test.ts`: `hamta` kastar `ApiFel` med svarets text.
- [ ] **Step 2:** Kör `npm run build:redigera && npx playwright test tests/redigera/grund.spec.ts`.
  Expected: FAIL.
- [ ] **Step 3: Implementera.**
  - `vite.redigera.config.ts`: `root` webb, `base: './'`, ingång `redigera.html`,
    `outDir: '../publicering/inst/redigera'`, `emptyOutDir: true`, `sourcemap: false`,
    `entryFileNames`/`assetFileNames` utan hash.
  - `.gitattributes`: `publicering/inst/redigera/** -text`.
  - `test.yml`, jobbet `webb`: efter `npm run build` även `npm run build:redigera` och
    `git diff --exit-code -- ../publicering/inst/redigera` ("bygget i publicering/inst/redigera är
    inte uppdaterat: kör npm run build:redigera").
- [ ] **Step 4:** Kör testerna, `npm run check` och `npx vitest run`. Expected: godkänt.
- [ ] **Step 5: Commit** `feat(redigera): gränssnittets grund, sidhuvud och skicka`, med bygget.

### Task 14: Kartlistan

**Files:**
- Create: `webb/src/redigera/vyer/Kartor.svelte`, `webb/src/redigera/komponenter/Status.svelte`
- Test: `webb/tests/redigera/kartor.spec.ts`

**Interfaces:**
- Consumes: `hamta`, `KartRad`, `Status` (Task 13).
- Produces: `Status.svelte` med etiketterna Utkast, Ändrad, Inte skickad, Publicerad, Dold, Fel i
  raden och Kontrolleras (färger som i skissen: Ändrad och Inte skickad på `--notis` med kant
  `--notis-kant`, Fel på `--fel-yta` med text `--fel`, Utkast med kant `--tema`).

- [ ] **Step 1: Skriv de fallerande testerna:**
  - `kartlistan visar rader med status, art och version` (sökning på titel, id och projekt filtrerar).
  - `filter på projekt och status, och visa dolda`.
  - `markera tre kartor visar Ändra fält och Dölj markerade`; "Ändra fält" leder till
    `#/flera?ids=a,b,c`; "Dölj markerade" anropar `POST /api/dolj`, och raderna får status Inte
    skickad med texten "Dolda. De försvinner från webbplatsen när du skickar."
  - `Ny karta och Ny omgång leder rätt`.
  - `axe utan anmärkningar` och `tabellen har caption och kolumnrubriker`.
- [ ] **Step 2:** Kör `npm run build:redigera && npx playwright test tests/redigera/kartor.spec.ts`.
  Expected: FAIL.
- [ ] **Step 3: Implementera** efter skissen Red-Kartor. Högst 50 rader åt gången med "Visa fler".
- [ ] **Step 4:** Kör testerna. Expected: PASS.
- [ ] **Step 5: Commit** `feat(redigera): kartlistan`, med bygget.

### Task 15: Ny karta och ändra en karta

**Files:**
- Create: `webb/src/redigera/vyer/Karta.svelte`, `webb/src/redigera/komponenter/Filbladdrare.svelte`,
  `webb/src/redigera/komponenter/Forhandsvisning.svelte`, `webb/src/redigera/komponenter/Faktaruta.svelte`,
  `webb/src/redigera/komponenter/Formular.svelte`, `webb/src/redigera/komponenter/Oversikt.svelte`
- Test: `webb/tests/redigera/karta.spec.ts`

**Interfaces:**
- Consumes: `hamta`, `vantaJobb`, `Jobbrad` (Task 13); portalens `Karta.svelte`
  (`kf = { fil, epsg, hash }`, `dataUrl` = forhandsvisningens url-mapp, `bakgrund` 'carto'),
  `Artikon.svelte`, `Artkort.svelte` (en `ArtGrupp` byggd av raden) och `klassfarger`.
- Produces:
  - `Formular.svelte`: grupperna Kartan, Art, Källa och licens, Filer och värden (den kontinuerliga
    filen, `skala_kalla`, `enhet`), Klasser och en hopfälld "Fler uppgifter". Fel visas vid fälten med
    `aria-invalid` och `aria-describedby`.
  - `Filbladdrare.svelte`: en `<dialog>` som listar mappar och `.tif` under `filrot` via
    `GET /api/filer`, med "Upp en nivå" och valbar flerval (`flera`-prop för Task 16).

- [ ] **Step 1: Skriv de fallerande testerna:**
  - `välj en fil visar förhandsvisning, fakta och kontroll`: låtsas-API:t svarar på `filfakta` och
    `forhandsvisning`; kartan får `kf.fil` "visning.tif"; faktarutan visar "SWEREF 99 TM (EPSG:3006)".
    Anropet till `forhandsvisning` har formulärets klasser och skala, och CARTO-anropen har ingen
    nyckel.
  - `byte av fil visar den nya filen`: efter en andra fil hämtas den nya förhandsvisningens adress, och
    kartan har skapats på nytt (testkroken `window.__karta` är ett nytt objekt).
  - `förslag fylls i från filnamnet och märks som förslag`.
  - `den kontinuerliga filen föreslås`, och förhandsvisningen växlar till den.
  - `översikten visar alla uppgifter och det som saknas i rött`; "Publicera" är `disabled` tills
    `POST /api/kontrollera` ger tomt.
  - `id låses för en publicerad karta`, och byte av fil visar "Kartan får en ny version (v2)".
  - `Spara utkast sparar med visas utkast`; `Publicera` sätter `visas` ja, sparar och startar
    `POST /api/publicera`, och förloppet visas.
  - `409 när raden har ändrats i Excel` visar ett meddelande med "Läs in raden igen".
  - `axe utan anmärkningar` med fel i formuläret.
- [ ] **Step 2:** Kör `npm run build:redigera && npx playwright test tests/redigera/karta.spec.ts`.
  Expected: FAIL.
- [ ] **Step 3: Implementera** efter skissen Red-NyKarta, med de tre spalterna under 1100 px staplade.
- [ ] **Step 4:** Kör testerna. Expected: PASS.
- [ ] **Step 5: Commit** `feat(redigera): ny karta och ändra en karta`, med bygget.

### Task 16: Ny omgång

**Files:**
- Create: `webb/src/redigera/vyer/Omgang.svelte`
- Test: `webb/tests/redigera/omgang.spec.ts`

**Interfaces:**
- Consumes: `Filbladdrare` med `flera`, `Formular` (de gemensamma fälten), `Faktaruta`,
  `Forhandsvisning` (Task 15), `POST /api/forslag`, `/api/miniatyrer`, `/api/excel`, `/api/publicera`.

- [ ] **Step 1: Skriv de fallerande testerna:**
  - `stegen visar var man är` (`aria-current="step"`).
  - `de gemensamma uppgifterna gäller alla rader`.
  - `en rad per karta med miniatyr, förslag och kontroll` (miniatyrerna dyker upp när jobbet är klart).
  - `Fyll i från Excel skriver över förslagen`.
  - `vald rad visas större med alla uppgifter` och "Föregående"/"Nästa" byter rad.
  - `Publicera N kartor publicerar bara de klara` och sparar resten som utkast; sammanfattningen visar
    antal klara, med varning och att rätta.
  - `axe utan anmärkningar`.
- [ ] **Step 2:** Kör `npm run build:redigera && npx playwright test tests/redigera/omgang.spec.ts`.
  Expected: FAIL.
- [ ] **Step 3: Implementera** efter skissen Red-Omgang.
- [ ] **Step 4:** Kör testerna. Expected: PASS.
- [ ] **Step 5: Commit** `feat(redigera): ny omgång`, med bygget.

### Task 17: Ändra fält i flera kartor

**Files:**
- Create: `webb/src/redigera/vyer/Flera.svelte`
- Test: `webb/tests/redigera/flera.spec.ts`

**Interfaces:**
- Consumes: `/api/flera/sammanfatta`, `/api/flera/forhandsvisa`, `/api/flera/spara` och `Andring`.

- [ ] **Step 1: Skriv de fallerande testerna:**
  - `fälten visar nuvarande värden` ("NMK (alla 12)" och "3 olika värden", som går att fälla ut).
  - `tomt fält ändras inte, och förhandsvisningen listar före och efter`.
  - `titel, id och filer finns inte bland fälten`.
  - `Spara ändringar i N kartor sparar och leder tillbaka till kartlistan`.
  - `axe utan anmärkningar`.
- [ ] **Step 2:** Kör `npm run build:redigera && npx playwright test tests/redigera/flera.spec.ts`.
  Expected: FAIL.
- [ ] **Step 3: Implementera** efter skissen Red-AndraFlera.
- [ ] **Step 4:** Kör testerna. Expected: PASS.
- [ ] **Step 5: Commit** `feat(redigera): ändra fält i flera kartor`, med bygget.

### Task 18: Arter och nya silhuetter

**Files:**
- Create: `webb/src/redigera/vyer/Arter.svelte`
- Test: `webb/tests/redigera/arter.spec.ts`

**Interfaces:**
- Consumes: `/api/arter`, `/api/silhuetter`, `POST`/`PUT /api/silhuett`, `anvandSilhuetter` (Task 13),
  `Artikon`, `Artkort`.

- [ ] **Step 1: Skriv de fallerande testerna:**
  - `arterna visas med silhuett eller Saknar silhuett`.
  - `en uppladdad bild visar silhuetten, kontrollen och ikonerna` (liten, stor och artkortet).
  - `Spara silhuetten sparar under katalogens namn` och listan uppdateras utan omladdning.
  - `en bild där bakgrunden inte går att skilja visar felet och inaktiverar Spara`.
  - `axe utan anmärkningar`.
- [ ] **Step 2:** Kör `npm run build:redigera && npx playwright test tests/redigera/arter.spec.ts`.
  Expected: FAIL.
- [ ] **Step 3: Implementera** efter skissen Red-NyArt, utan raden om ett annat namn.
- [ ] **Step 4:** Kör testerna. Expected: PASS.
- [ ] **Step 5: Commit** `feat(redigera): arter och nya silhuetter`, med bygget.

### Task 19: Start med dubbelklick

**Files:**
- Create: `verktyg/starta-redigering.R`, `Redigera fiskkartor.bat`, `redigera.command`
- Modify: `README.md` (avsnittet "Redigera kartor"), `.github/workflows/test.yml` (jobbet `r` på Windows)
- Test: `publicering/tests/testthat/test-start.R`

**Interfaces:**
- Produces:
  - `verktyg/starta-redigering.R`: från repots rot; installerar saknade CRAN-paket ur
    `publicering/DESCRIPTION` efter en fråga (`utils::askYesNo`) med
    `options(install.packages.compile.from.source = "never")` och `type = "binary"` på Windows (annars
    kan R försöka kompilera terra eller sf och krascha utan Rtools), installerar paketet med
    `R CMD INSTALL --no-multiarch publicering` när `.behover_installeras()` är sant, och kör
    `fiskkartor::redigera()`.
  - `.behover_installeras(kalla = "publicering") -> logical`: sant om paketet saknas, eller om
    sha256 av `DESCRIPTION`, `NAMESPACE`, `R/*`, `inst/**` skiljer sig från den som sparades vid förra
    installationen (`<cache>/installerad.txt`). Funktionen ligger i startskriptet och i paketet
    (`publicering/R/start.R`), så att den går att testa.
  - `Redigera fiskkartor.bat`: letar upp den senaste `Rscript.exe` under `%ProgramFiles%\R\R-*\bin\`
    och `%LOCALAPPDATA%\Programs\R\R-*\bin\`. Versionerna sorteras som versionsnummer med ett
    inbyggt PowerShell-anrop (`Sort-Object { [version]($_.Name -replace '^R-', '') }`), inte i
    bokstavsordning, där R-4.9.0 hamnar efter R-4.10.0. Den kör startskriptet, och vid fel skriver den
    en svensk förklaring och kör `pause`. `--kontroll` skriver bara den hittade sökvägen. Miljövariabeln
    `FISKKARTOR_R_ROT` byter mapparna som genomsöks (för testet).
  - `redigera.command`: samma med `Rscript` i PATH eller `/Library/Frameworks/R.framework/Resources/bin/Rscript`.

- [ ] **Step 1: Skriv det fallerande testet** `behover_installeras ändras när koden ändras`: en kopia
  av paketet i en temporär mapp; sant först, falskt efter att hashen har sparats, sant efter en ändring
  i `R/`.
- [ ] **Step 2:** Kör `... filter = "start"`. Expected: FAIL.
- [ ] **Step 3: Implementera.** I `test.yml`, jobbet `r` på Windows: ett steg som skapar
  `<tmp>\R-4.9.0\bin\Rscript.exe` och `<tmp>\R-4.10.0\bin\Rscript.exe` (tomma filer), kör
  `"Redigera fiskkartor.bat" --kontroll` med `FISKKARTOR_R_ROT=<tmp>` och kräver att utskriften är
  sökvägen under `R-4.10.0`.
- [ ] **Step 4:** Kör R-sviten. Expected: godkänt.
- [ ] **Step 5: Commit** `feat: starta redigeringsverktyget med dubbelklick`.

### Task 20: Från början till slut, och dokumentation

**Files:**
- Create: `webb/tests/redigera/hela.spec.ts`, `publicering/inst/skript/testmiljo-redigera.R`
- Modify: `.github/workflows/test.yml` (jobbet `redigera`), `docs/wcag-granskning.md`, `README.md`

**Interfaces:**
- Consumes: allt.
- Produces: `testmiljo-redigera.R <mapp> <port>`: bygger testmiljön från `helper-redigera.R` (repo,
  filrot med två testraster, dataträd, bart `origin`), startar
  `redigera(port, oppna = FALSE, installningsfil = "<mapp>/installningar.json", cachemapp = "<mapp>/cache")`,
  så att användarens riktiga inställningar aldrig rörs, och skriver adressen med nyckel till
  `<mapp>/adress.txt`.

- [ ] **Step 1: Skriv det fallerande testet** `hela.spec.ts` (hoppas över utan `REDIGERA_R=1`):
  starta skriptet, öppna adressen, välj en fil, fyll i uppgifterna, publicera, skicka; kontrollera
  att `origin` har grenen `data` med kartan och att `main` har den nya raden i `katalog.csv`.
- [ ] **Step 2:** Kör `REDIGERA_R=1 npx playwright test tests/redigera/hela.spec.ts`. Expected: FAIL
  innan skriptet finns.
- [ ] **Step 3: Implementera** skriptet och CI-jobbet `redigera` (ubuntu, R och Node, `REDIGERA_R=1`).
  Lägg till verktyget i `docs/wcag-granskning.md` (axe i alla vyer, dialogerna, förloppen) och
  avsnittet "Redigera kartor" i README.
- [ ] **Step 4:** Kör hela sviten: R, `npx vitest run`, `npm run build`, `npm run build:redigera`,
  `npx playwright test` och `REDIGERA_R=1 npx playwright test tests/redigera/hela.spec.ts`.
  Expected: allt godkänt.
- [ ] **Step 5: Commit** `test: redigeringsverktyget från början till slut`.
