# Redigeringsverktyget: lägga in och ändra kartor på den egna datorn

**Datum:** 26 november 2026
**Bygger på:** fas 4 (havslooken), som ligger på main.
**Skisser:** <https://claude.ai/artifact/BWiPXGL554ThdkNHj5vpuG>, raden "Redigering på den egna datorn"
(ritytorna Red-Kartor, Red-NyKarta, Red-Omgang, Red-AndraFlera och Red-NyArt). Mårten godkände dem
("Det ser jättebra ut").

## Avsikt

I dag lägger man in en karta genom att fylla i en rad i `katalog/katalog.xlsx` och sedan köra
`publicera()` och `skicka_data()` i R. En ny art kräver dessutom silhuettskriptet och tre filer som
committas. Det fungerar för den som kan R-paketet, men inte för kollegorna, och det ger ingen
översikt.

Mårten vill ha ett enkelt gränssnitt för sig själv och kollegorna på SLU Aqua. Där ska man kunna:

- lägga in en ny karta och se att det är rätt fil i en liten karta, med en översikt av alla uppgifter;
- lägga in en hel omgång kartor på en gång;
- ändra uppgifter i en karta, och ändra ett fält i flera kartor samtidigt;
- lägga till en ny art med silhuett.

Han vill ha en webbapp, inte Shiny, och den ska köras lokalt på datorn. Om en annan lösning behövs
senare, till exempel en på nätet, avgörs det då.

## Mål

1. **En webbapp som körs på den egna datorn** och öppnas i webbläsaren. Den startas med ett dubbelklick
   eller med `fiskkartor::redigera()` i R.
2. **Fem vyer enligt skisserna:** kartlistan, ny karta, ny omgång, ändra flera kartor och arter.
3. **Samma regler som i dag.** Alla kontroller, all konvertering och all publicering görs av
   R-paketets befintliga funktioner. Verktyget visar deras resultat.
4. **Ett steg till webbplatsen.** Ändringar sparas först på datorn. Knappen "Skicka till webbplatsen"
   skickar både dataträdet (grenen `data`) och katalogen och silhuetterna (grenen `main`).

## Icke-mål

- En version på nätet, inloggning eller behörigheter i appen. Behörigheten är skrivrätten till
  GitHub-repot, som i dag.
- Att ta bort en publicerad karta. Det går att dölja den (`visas` = nej), som i dag. Publicerade
  filer och länkar ligger kvar.
- Att ändra id efter publicering.
- Att redigera silhuetter för hand eller ändra listan med arter i mönstren.
- Ändringar i portalen (webbplatsen) utöver att silhuetterna för nya arter följer med.

## Det som inte får hända

- **En publicerad fil skrivs över.** Regeln i `publicera()` gäller: en ändrad källfil ger en ny version.
- **Kontrollerna kringgås.** Verktyget får aldrig publicera en rad som `validera_rad()` eller
  `validera_raster()` underkänner.
- **`katalog.xlsx` blir halvskriven eller tappar rader.** Skrivningen sker via en tillfällig fil.
- **Något skickas till webbplatsen utan att man tryckt på Skicka**, eller utan att man ser vad som
  skickas.
- **Någon annans ändringar försvinner.** Har någon annan skickat sedan man började, stoppar verktyget
  och säger vad man ska göra, som `skicka_data()` gör i dag.
- **Andra webbplatser eller program kan styra verktyget.** Servern lyssnar bara på den egna datorn och
  kräver en hemlig nyckel i adressen.

## Begränsningar

- **R-paketet `publicering`** (paketnamn `fiskkartor`) är grunden. Det använder terra, sf, readxl,
  writexl, jsonlite, digest och stringi. Verktyget lägger till **httpuv** för webbservern (Shinys egen
  server, som de flesta R-installationer redan har). Inga andra nya beroenden i R.
- **Gränssnittet** byggs i Svelte 5 med Vite och TypeScript, som portalen, och återanvänder portalens
  komponenter och stilar (sidhuvudet, kartan, artikonerna, artkortet, metadatan och färgerna).
- **De som använder verktyget har R och Git.** De behöver inte ha Node: det byggda gränssnittet
  följer med i R-paketet.
- **Alla som använder verktyget får skrivrätt till GitHub-repot** (Mårten 09:47) och skickar själva.
  Verktyget kontrollerar skrivrätten när det startar. Saknas den säger det att Mårten behöver lägga
  till personen som medarbetare på GitHub. Något sätt att lämna över ändringar till någon annan
  behövs inte.
- **Källfilerna ligger på en gemensam disk** med samma mappstruktur för alla (Mårten 09:47). Varje
  dator pekar `filrot` på den mappen, så katalogens relativa filvägar fungerar för alla. Nya filer
  läggs på den gemensamma disken innan de läggs in: filbläddraren visar bara `filrot`.
- **Sällan flera samtidigt** (Mårten 09:47). En person i taget räcker. Verktyget ska stoppa säkert när
  någon annan har skickat, inte slå ihop ändringar.
- **Windows** är den viktigaste plattformen (förvaltaren och CI kör Windows). macOS och Linux ska
  fungera.
- **Tillgänglighet:** WCAG 2.1 AA, som portalen. Verktyget är internt, men samma krav gäller.
- **Språk:** gränssnittet är på svenska. Engelska behövs inte.

## Tillvägagångssätt

| Väg | Vad det innebär | Valt |
|---|---|---|
| 1. Svelte-app med R bakom | Gränssnittet i portalens teknik och utseende; R kör kontroller, publicering och Git | **Ja**, Mårten 09:29 |
| 2. Enkel HTML med R bakom | Snabbare att bygga, men inte skissernas utseende, och förhandsvisningen blir en stillbild | Nej |
| 3. Allt i webbläsaren | Regler och konvertering skrivs om i JavaScript och måste hållas lika på två ställen | Nej |
| Shiny | Mårten ville ha en webbapp | Nej, Mårten 09:00 |
| På nätet | Kräver uppladdning av stora filer och GitHub-konton i appen | Inte nu, Mårten 09:01 |

## Hur det byggs

### Delarna

1. **R: en lokal server** (`publicering/R/redigera.R` med fler filer efter behov). `redigera()`:
   - läser inställningarna (se nedan) och kontrollerar Git, repot och dataträdet;
   - startar httpuv på `127.0.0.1` på en ledig port med en slumpad nyckel;
   - öppnar webbläsaren på `http://127.0.0.1:<port>/?nyckel=<nyckel>`;
   - serverar det byggda gränssnittet och ett JSON-API som anropar paketets funktioner.
2. **Gränssnittet:** en egen ingång i `webb/` (`redigera.html`), byggd till `publicering/inst/redigera/`
   och incheckad där. Portalens bygge för GitHub Pages tar inte med den.
3. **En startfil** i repots rot för dubbelklick: `Redigera fiskkartor.bat` för Windows och
   `redigera.command` för macOS. Båda kör `Rscript -e "pkgload::load_all('publicering'); redigera()"`
   från repots mapp.

### Inställningar

Första gången frågar verktyget efter tre mappar och sparar dem för användaren (i
`tools::R_user_dir("fiskkartor", "config")`):

- **repot:** den lokala kopian av `SLU-marten/fiskkartor` (där `katalog/katalog.xlsx` ligger);
- **källfilerna (`filrot`):** mappen som katalogens filvägar är relativa till;
- **dataträdet:** mappen som `hamta_data()` fyller. Finns den inte hämtar verktyget den.

### Var uppgifterna finns

- **Katalogen** är som i dag `katalog/katalog.xlsx` (med `katalog.csv` bredvid). Verktyget läser den med
  `las_katalog()` och skriver med `skriv_katalog()`, via en tillfällig fil. Den går fortfarande att
  öppna i Excel. Är filen öppen i Excel när verktyget ska spara, säger verktyget det.
- **Det publicerade** är dataträdets `katalog.json` och kartornas `metadata.json`.
- **Silhuetterna** är `webb/src/assets/arter/silhuetter.json` och de två mönstren i repot.

### Status för en karta

Verktyget räknar ut statusen genom att jämföra katalogens rad med dataträdet och med webbplatsen:

| Status | Betyder |
|---|---|
| Utkast | Raden finns i katalogen men har aldrig publicerats |
| Ändrad | Raden eller källfilen skiljer sig från det publicerade i dataträdet |
| Inte skickad | Publicerad i dataträdet men inte skickad till webbplatsen |
| Publicerad | Samma i katalogen, dataträdet och på webbplatsen |
| Dold | `visas` är nej |
| Fel i raden | `validera_rad()` hittar fel |

Uppe till höger visar sidhuvudet antalet ändringar som inte är skickade.

### Arbetsflödet

1. **Spara** skriver raden till `katalog.xlsx`. Raden får vara ofullständig: den blir ett utkast.
2. **Publicera** kör `publicera()` för de valda raderna mot dataträdet. Det är samma funktion som i dag.
   Rader med fel publiceras inte, och felen visas vid fälten.
3. **Skicka till webbplatsen** visar först en lista över vad som skickas (kartor, katalogen,
   silhuetter). Sedan:
   - kör den `skicka_data()` för dataträdet;
   - committar `katalog/katalog.xlsx`, `katalog/katalog.csv` och de ändrade silhuettfilerna och pushar
     dem till `main`. Har `main` ändrats sedan man hämtade, stoppar verktyget och visar vad som
     krockar.

   När verktyget startar hämtar det `main` (`git pull --ff-only`) om det går utan krockar, och säger
   till om det inte går.

### När någon annan har hunnit skicka

En person i taget räcker, men verktyget ska aldrig tappa någons ändringar.

- **Dataträdet:** `hamta_data()` sparar vilken commit på grenen `data` som hämtades (utanför det som
  skickas). `skicka_data()` vägrar om grenen har ändrats sedan dess, också när ändringen bara gäller
  text eller en dold karta. I dag jämförs bara kartfilerna, och kontrollen görs först när man skickar,
  så en kollegas textändring kan skrivas över. Det rättas i paketet.
- **Katalogen på `main`:** har `main` ändrats sedan man hämtade, skickas ingenting.
- **Då erbjuder verktyget "Börja om från deras version":**
  - de egna ändringarna sparas i en Excelfil vid sidan om (`mina-andringar-<datum>.xlsx`, samma
    kolumner som katalogen);
  - katalogen och dataträdet hämtas på nytt;
  - de egna raderna kan sedan läsas in igen med "Fyll i från Excel" och publiceras.
- Verktyget uppmuntrar att man skickar när man är klar för dagen, så att krockar blir sällsynta.

### Vyerna (enligt skisserna)

1. **Kartlistan** (Red-Kartor): alla rader med sökning, filter på projekt och status, och "Visa dolda
   kartor". Kryssrutor för att markera kartor. Med markerade kartor visas "Ändra fält" och "Dölj på
   webbplatsen". Knapparna "Ny karta" och "Ny omgång".
2. **Ny karta och ändra en karta** (Red-NyKarta), i tre spalter:
   - **Filerna:** man väljer filen i en filbläddrare som börjar i `filrot`. Verktyget gör en tillfällig
     COG med `skriv_cog()` och visar den i portalens kartkomponent, med teckenförklaring. Under kartan
     står fakta om filen (koordinatsystem, upplösning, storlek, värden, nodata, ungefärlig storlek på
     webben) och kontrollen från `validera_raster()`.
   - **Den kontinuerliga filen** (`fil_kontinuerlig`, frivillig, finns för de flesta kartor) väljs i
     ett andra fält. Har den klassade filen en fil med samma namn i en mapp för kontinuerliga filer
     (som `rst/NMK Ryssja/X.tif` och `data/rst/NMK Ryssja/X.tif` i dag) föreslås den. Förhandsvisningen
     kan växla mellan de två, och kontrollen och storleken på webben gäller båda. `skala_kalla` och
     `enhet` står vid den kontinuerliga filen.
   - **Uppgifterna:** katalogens fält i grupper (Kartan, Art, Källa och licens, Klasser, Fler
     uppgifter). Förslag fylls i från filnamnet och från andra kartor över samma art (vetenskapligt
     namn, källa och liknande). Id föreslås med `skapa_id()` och låses när kartan har publicerats.
     Klasserna föreslås ur filens värden.
   - **Översikten:** alla uppgifter som de kommer att visas, med en förhandsvisning av artkortet. Det
     som saknas står i rött, och Publicera går inte att trycka på förrän raden är utan fel.
   - Att ändra en befintlig karta är samma vy. Byter man fil syns det att kartan får en ny version.
3. **Ny omgång** (Red-Omgang):
   - välj flera klassade filer eller en mapp i filbläddraren;
   - fyll i de gemensamma uppgifterna en gång;
   - en rad per karta med en liten karta, titel, art och livsstadium, förslag från filnamnen och
     kontroll. Den kontinuerliga filen paras med den klassade efter samma regel som för en karta, och
     raden visar om en kontinuerlig fil hittades;
   - "Fyll i från Excel" läser en tabell med en rad per karta (kolumnen `fil_klassad` och katalogens
     övriga kolumnnamn, också `fil_kontinuerlig`). Tabellen laddas upp i webbläsaren;
   - den valda filen visas större med alla uppgifter;
   - "Publicera N kartor" publicerar de rader som klarar kontrollen. Övriga sparas som utkast.
4. **Ändra flera kartor** (Red-AndraFlera):
   - för varje fält visas vad de markerade kartorna har nu ("NMK (alla 12)" eller "3 olika värden",
     som går att fälla ut);
   - ett tomt fält ändras inte;
   - titel, id och filer går inte att ändra här;
   - en förhandsvisning listar varje ändring med värdet före och efter innan något sparas.
5. **Arter** (Red-NyArt): arterna i katalogen med silhuett eller markeringen "Saknar silhuett". För en
   art utan silhuett:
   - man laddar upp bilden från Artfakta i webbläsaren;
   - verktyget kör `silhuett()` och visar bilden bredvid silhuetten, med kontrollen;
   - silhuetten visas som liten och stor ikon och på artkortet;
   - "Spara silhuetten" lägger till arten i `silhuetter.json` under katalogens namn och gör om
     mönstren. Bilden sparas inte i repot. Eftersom silhuetten sparas under katalogens namn behövs
     inget alias. Raden om ett annat namn i skissen tas bort, och de alias som finns i koden i dag
     (Hummer, Östersjöflundra) ligger kvar.
   - Verktyget läser `silhuetter.json` från repot när det körs, inte från bygget, så en ny silhuett
     syns direkt i verktyget. Portalen byggs om av GitHub när `main` skickas.

### Förslag ur filnamn

Filnamnet delas på `_`, `-` och blanksteg. Delarna jämförs, utan hänsyn till skiftläge och med å, ä
och ö jämställda med a och o, mot:

- artnamnen i katalogen och i `silhuetter.json` ("Grasej" ger Gråsej);
- livsstadierna Lek, Uppväxt och Vuxen;
- områden som redan finns i titlarna (ostkusten, västkusten);
- ett årtal.

Titeln blir art, livsstadium och område ("Gråsej vuxen västkusten"), och id:t föreslås ur titel och år.
Förslagen är bara förslag och märks så i gränssnittet.

## Säkerhet

- Servern lyssnar bara på `127.0.0.1`.
- Varje anrop måste ha sessionens nyckel. Gränssnittet får den från adressen och skickar den i ett
  huvud. `Host` måste vara `127.0.0.1:<port>` eller `localhost:<port>`, mot DNS-rebinding.
- Filbläddraren visar bara filer under `filrot`. Inga sökvägar utanför den godtas.
- Git körs med användarens egna inloggningsuppgifter. Verktyget sparar aldrig lösenord eller nycklar.

## Test

- **R (testthat):** API:ets funktioner testas utan server: status, förslag ur filnamn, flerändringar,
  skrivning av katalogen, silhuetter och Git-flödet mot ett lokalt testrepo. Ett test startar servern
  och kontrollerar nyckeln och `Host`.
- **Gränssnittet (Vitest och Playwright):** vyerna testas mot ett låtsas-API i Playwright, med axe för
  tillgängligheten.
- **Ett test från början till slut** startar R-servern med testdata och lägger in en karta genom
  gränssnittet. Det körs i CI där både R och Node finns.
- **CI kontrollerar** att det incheckade bygget i `publicering/inst/redigera/` stämmer med källkoden.

## Beslut efter granskningen

En granskare läste designen som om den skulle bygga verktyget. Mårten svarade på tre frågor 09:47:
källfilerna ligger på en gemensam disk, flera samtidigt är sällsynt, och alla får skrivrätt. Övriga
frågor avgjordes av Claude:

- **Den kontinuerliga filen** ingår i vyerna, med parning på samma filnamn och i Excelimporten.
- **Nya arters silhuetter** sparas under katalogens namn, utan aliasfunktion.
- **Silhuetterna läses när verktyget körs**, så att verktygets bygge inte behöver göras om.
- **Excelfilen och Artfaktabilden laddas upp i webbläsaren.** Filbläddraren visar bara `filrot`.
- **Paketets `hamta_data()` och `skicka_data()` ändras** så att en kollegas ändringar på grenen `data`
  aldrig skrivs över (se "När någon annan har hunnit skicka").
- **Målet för Skicka** är grenen `data` som i dag, men byggs så att det kan bytas mot en annan plats
  (till exempel aqua.slu.se) utan att gränssnittet ändras. GitHubs gränser (100 MB per fil, 950 MB
  totalt) kontrolleras som i dag.
- **Statusarna Ändrad och Inte skickad** visas var för sig i kartlistan.

## Det byggaren avgör

- Hur API:et ser ut i detalj (adresser och JSON).
- Hur långa åtgärder, som att göra en COG eller publicera en omgång, visar att de pågår.
- Hur förhandsvisningarna cachas (till exempel på källfilens sha256).
- Hur filbläddraren ser ut, så länge den liknar resten av verktyget.
- Exakta avstånd och storlekar, med skisserna som riktmärke.
