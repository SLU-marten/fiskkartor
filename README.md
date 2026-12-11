# Fiskkartor

Kartportal för SLU Aquas kartor över viktiga områden för fisk. Portalen är en statisk webbplats:
kartorna ligger som Cloud-Optimized GeoTIFF (COG) och ritas direkt i webbläsaren, så ingen server
behöver driftas. Användare kan visa kartor i full upplösning, läsa metadata och ladda ner filerna.

- `publicering/` – R-paket som kontrollerar, konverterar och publicerar kartor.
- `schema/` – JSON-schemat för `katalog.json`, avtalet mellan R-skriptet och webbappen.
- `webb/` – webbappen (Vite, TypeScript, OpenLayers).
- `katalog/katalog.xlsx` – katalogtabellen. Här läggs nya kartor till.
- `docs/` – design, byggplan och rapporter.

## Publicera en karta

Du behöver R (med paketen i `publicering/DESCRIPTION`), Git och gärna `gh` (GitHub CLI, inloggad).

1. **Första gången på en dator:** hämta det publicerade dataträdet, så att tidigare versioner följer med.
   Dataträdet ska ligga utanför repot, till exempel bredvid det, och kan vara samma mapp som
   redigeringsverktyget använder. Exemplen nedan körs med repot som arbetsmapp.
   ```r
   pkgload::load_all("publicering")
   repo <- "https://github.com/SLU-marten/fiskkartor"
   hamta_data(repo, "../fiskkartor-data")
   ```
2. **Fyll i katalogen.** Lägg till eller ändra raden i `katalog/katalog.xlsx` (en rad per karta).
   `id` blir kartans permanenta adress. Filvägarna är relativa till mappen med källfilerna.
3. **Publicera.** En karta: `publicera("<id>", filrot = "C:/Github Projects/Vindkraft lst", mal = mal_lokal("../fiskkartor-data"))`.
   Alla: `publicera_alla(filrot = "C:/Github Projects/Vindkraft lst", mal = mal_lokal("../fiskkartor-data"))`.
   Rader med fel får status `fel` och ett meddelande som säger vad som ska rättas.
   En ändrad rasterfil ger en ny version (`v2`, `v3` …); gamla filer skrivs aldrig över.
4. **Skicka.** `skicka_data("../fiskkartor-data", repo)`. Den vägrar om filer är för stora (100 MB per fil,
   950 MB totalt) eller om publicerade kartfiler saknas lokalt – kör då `hamta_data()` först.
5. **Kontrollera** efter någon minut på <https://slu-marten.github.io/fiskkartor/>.
   Startar inte publiceringen själv, tryck på "Run workflow" under Actions → pages.

## Redigera kartor

Redigeringsverktyget öppnas i webbläsaren och startas med ett dubbelklick i repots rot:

- Windows: `Redigera fiskkartor.bat`
- macOS: `redigera.command` (första gången: högerklicka, välj Öppna)

Du behöver R och Git installerade. R hittas automatiskt, även om det inte ligger i PATH. Första
starten (och varje gång koden har ändrats) installerar verktyget sig själv, och om något R-paket saknas
frågar det om det får hämta det från CRAN. Rtools behövs inte. Om något går fel står en förklaring i
fönstret, som stannar kvar tills du trycker på en tangent. Stäng verktyget med Ctrl+C eller genom att
stänga fönstret.

Vill du ha startfilen på skrivbordet? Skapa en genväg till den (kopiera den inte): den fungerar bara
i mappen fiskkartor.

Verktyget kör bara på din dator (adressen börjar med `http://127.0.0.1`). Allt du sparar och publicerar
ligger kvar på datorn tills du trycker på **Skicka till webbplatsen**.

Verktyget öppnas i datorns standardwebbläsare. Vill du använda en annan webbläsare, tryck på **Öppna i en
annan webbläsare** längst ner på sidan och klistra in adressen i den andra webbläsaren. Adressfältet räcker
inte, eftersom verktygets nyckel bara står i adressen som startfilen öppnar.

### Första gången

Första gången frågar verktyget var repot och dataträdet ligger. Det görs en gång på varje dator, och du
kan ändra det senare under **Inställningar** längst ner på sidan.
Repot är redan ifyllt med mappen som startfilen ligger i. På Windows och macOS finns en **Bläddra …**-knapp
bredvid varje ruta, som öppnar datorns vanliga mappfönster (det kan hamna bakom webbläsaren).

- **Repo:** mappen där du klonat fiskkartor från GitHub (den med `katalog/katalog.xlsx`).
- **Dataträd:** en mapp utanför repot, till exempel bredvid det, där de publicerade kartfilerna ligger.
  Finns den inte (eller är den tom) hämtar verktyget dataträdet dit från GitHub, vilket syns som "Hämtar
  dataträdet" överst på sidan. Dataträdet får inte ligga i repot.

Rasterfilerna (`.tif`) väljer du var som helst när du lägger till en karta, på din dator eller på servern,
i datorns vanliga filfönster. Katalogen sparar hela sökvägen; en nätverksenhet (till exempel `S:`) sparas
som serverns sökväg (`//server/resurs/...`), så att den är densamma på allas datorer. Originalfilen behövs
bara när en karta läggs till eller får en ny fil eller nya klassvärden: en publicerad karta vars original
inte finns på datorn kan ändå ändras och publiceras, eftersom webbplatsen använder de publicerade filerna.
Förhandsvisningen visar då den publicerade kartan. Bakgrunden i förhandsvisningen är OpenStreetMap i grått:
CARTO, som webbplatsen använder, kräver en nyckel som bara gäller webbplatsens adress.

Skriver du en art utan å, ä eller ö (till exempel Sikloja) och det finns en art med silhuett som bara skiljer
sig där (Siklöja), föreslår verktyget den stavningen med knappen **Byt till Siklöja**. Annars blir det två
arter på webbplatsen, och den ena saknar silhuett.

- **Källfiler för äldre kartor** (visas när katalogen har sådana filer, eller när rutan redan har ett
  värde): mappen som äldre kartors filvägar i katalogen är relativa till. De kartor som flyttades från
  den gamla appen har filvägar som börjar med `Data not in app/`, och då väljer du mappen som innehåller
  `Data not in app` (väljer du `Data not in app` själv sparar verktyget mappen ovanför). Under rutan står
  hur många av filerna som hittas. Den behövs inte för nya kartor och kan lämnas tom. På Linux, där det
  inte finns något filfönster, väljer du filerna i den här mappen i verktygets egen filbläddrare.

Vid varje start hämtar verktyget det senaste från `main`, så att du ser andras ändringar. Har ett annat
program en fil öppen (till exempel Excel med katalogen) byter verktyget ut den så snart programmet är
stängt; så länge går det inte att skicka.

### Vyerna

- **Kartor:** alla kartor med art, projekt, år, version och status. Sök på titel, art, id eller projekt,
  och filtrera på projekt och status. Markera kartor för att **Ändra fält** i alla på en gång eller
  **Dölj markerade** (de försvinner från webbplatsen när du skickar). **Ta bort** tar bort kartorna ur
  katalogen efter en fråga; dina rasterfiler (originalen) rörs aldrig. En publicerad karta tas också bort
  ur dataträdet och försvinner från webbplatsen när du skickar, och då slutar länkar och citeringar till
  den att fungera. Vill du bara att en karta inte ska synas är Dölj markerade bättre.
- **Ny karta:** välj den klassade filen med **Välj fil**. Verktyget visar filens fakta och kontroll och
  en förhandsvisning i portalens karta, och fyller i förslag ur filnamnet och från andra kartor över
  samma art (märkta som förslag). Det som saknas står i rött i översikten. **Spara utkast** sparar utan
  att kartan syns på webbplatsen; **Publicera** gör kartans filer i dataträdet.
- **En karta** (klicka på titeln i listan): samma formulär. En publicerad karta behåller sin adress (id),
  och en ny källfil ger en ny version (v2, v3 …). **Ta bort kartan** uppe till höger tar bort kartan,
  med samma varning som i listan när den är publicerad.
- **Ny omgång:** många filer på en gång, med det som är gemensamt ifyllt en gång och resten per fil.
  I filfönstret väljer du flera filer i samma mapp; filer i andra mappar lägger du till med **Lägg till
  filer**. **Fyll i från Excel** läser uppgifterna ur en tabell.
- **Ändra fält** (från markerade kartor): fyll bara i de fält som ska ändras; tomma fält rörs inte.
  **Förhandsvisa ändringar** visar före och efter för varje karta innan du sparar.
- **Arter:** arterna i katalogen. För en art som saknar silhuett laddar du upp bilden från Artfakta,
  ser silhuetten som ikon och på artkortet och sparar den.

Status i listan: **Utkast** (sparad, inte publicerad), **Publicerad** (som på webbplatsen), **Inte
skickad** (publicerad här men inte skickad), **Ändrad** (raden eller filen har ändrats sedan kartan
publicerades: publicera igen), **Dold**, **Fel i raden** och **Kontrolleras** (verktyget räknar ut om
källfilen har ändrats).

### Skicka och Börja om

**Skicka till webbplatsen** (i sidhuvudet, där antalet ändringar som inte är skickade står) visar vad
som skickas: kartor, katalogen och silhuetter. **Skicka** skickar först dataträdet till grenen `data` och
sedan katalogen och silhuetterna till `main`, som bygger webbplatsen. Efter någon minut syns ändringarna
på <https://slu-marten.github.io/fiskkartor/>.

Har någon annan skickat sedan du började säger dialogen det, och Skicka går inte att trycka på:

- "Någon annan har skickat till grenen data sedan dataträdet hämtades. Börja om från deras version."
- "Någon annan har skickat till main. Börja om från deras version."
- "Dataträdet hämtades med en äldre version av verktyget och skiljer sig från grenen data. Börja om från
  deras version." (ett dataträd som hämtades innan verktyget började hålla reda på grenen)

**Börja om från deras version** sparar kopior av dina egna ändringar (de ändrade raderna i en Excelfil och
ändrade silhuetter) i mappen `mina-andringar` bredvid dataträdet, byter namn på ditt gamla dataträd
(`…-gammal-<tid>`) och hämtar deras version. Verktyget visar mappen och filerna. Nya kartor läser du sedan
in igen med **Fyll i från Excel** i **Ny omgång**. Ändringar i befintliga kartor gör du om i kartan, eller med
**Ändra fält**, med Excelfilen som underlag. Säger verktyget vid starten "Dina egna ändringar krockar med det som hämtades
från main. Börja om från deras version under Skicka till webbplatsen." gör du likadant.

Att skicka, börja om och hämta dataträdet går inte att avbryta, eftersom Git kan gå klart ändå.

### Om något går fel

| Meddelande | Vad du gör |
|---|---|
| Hittar inte R. | Installera R från <https://cran.r-project.org> (på Windows på det vanliga stället) och dubbelklicka igen. |
| Startfilen måste ligga i mappen fiskkartor. | Startfilen är kopierad. Ta bort kopian och skapa en genväg i stället. |
| Följande R-paket saknas och behövs: … Får de installeras från CRAN? | Svara `j`. Svarar du nej går det inte att starta. |
| Det går inte att skriva i R:s paketmapp … | Be en administratör om hjälp eller installera R för bara dig själv. |
| Verktyget installeras redan i ett annat fönster. | Vänta tills det andra fönstret är klart. Finns inget annat fönster (en installation avbröts nyss), vänta tio minuter och försök igen. |
| Installationen av redigeringsverktyget misslyckades. | Läs meddelandena ovanför i fönstret. Saknas ett paket, starta igen och svara `j`. |
| Redigeringsverktyget stannade: … | Läs förklaringen efter kolonet, rätta och starta igen. |
| Den gemensamma disken (…) går inte att nå. | Gäller mappen Källfiler i **Inställningar**. Anslut disken (eller VPN), eller töm rutan om du inte behöver den. Publicerade kartor fungerar ändå. |
| … behöver originalfilen, men hittar inte … | Kartan ska få en ny version eller nya klassvärden, och då behövs originalet. Tryck **Byt fil** på kartans sida och välj filen. |
| Git är inte inloggat mot GitHub på den här datorn, så du kan inte skicka till webbplatsen. | Tryck på **Logga in på GitHub** och logga in i fönstret som öppnas (det kan ligga bakom webbläsaren). Sedan minns datorn inloggningen. |
| GitHub svarade inte inom 30 sekunder. | Nätet når inte GitHub (svagt wifi, VPN). Du kan arbeta som vanligt och skicka när nätet fungerar. |
| Git är inloggat på GitHub som …, som inte får skicka till fiskkartor. | Tryck på **Logga in med ett annat konto** (överst på sidan eller i Skicka-dialogen). Inloggningen öppnas i datorns standardwebbläsare och godkänner kontot som är inloggat på GitHub där: logga först ut från GitHub i den webbläsaren, eller byt konto där. Har du inget konto som får skicka, be Mårten lägga till ditt konto som medarbetare på GitHub-repot. |
| {"fel":"Saknar giltig kaka …"} eller sidan Öppna redigeringsverktyget | Adressen skrevs in för hand eller kopierades från adressfältet. Tryck på **Öppna i en annan webbläsare** i verktyget och klistra in adressen, eller dubbelklicka på startfilen igen. |
| … har inte bytts ut mot den nya versionen från GitHub, eftersom ett annat program har filen öppen. | Stäng programmet (oftast Excel) och öppna **Skicka till webbplatsen** igen, eller starta om verktyget. |
| … är ändrad på den här datorn och har också ändrats på GitHub, så main hämtades inte. | Filen är ändrad för hand i repot. Be Mårten om hjälp. |
| Repot står på grenen …, inte på main. / Andra filer är ändrade: … | Verktyget skickar bara katalogen och silhuetterna från `main`. Byt till `main`, och spara eller släng andra ändringar. |
| Dataträdet får inte ligga i repot. | Välj en mapp utanför repot under **Inställningar**, till exempel bredvid det. Verktyget hämtar dataträdet dit. |
| katalog.xlsx har flera blad. | Verktyget sparar bara bladet katalog. Flytta de andra bladen till en egen fil och försök igen. |
| Raden … har ändrats i Excel sedan du öppnade den. | Någon har ändrat just den raden i `katalog.xlsx`. Tryck **Läs in raden igen** och gör ändringen på nytt. |
| Ett jobb pågår redan. | Vänta tills förloppet överst på sidan är klart. |
| Saknar giltig kaka. / Fel nyckel. | Öppna adressen som står i verktygets fönster; varje start ger en ny adress. |

Efter Ctrl+C frågar Windows om kommandofilen ska avbrytas: svara J.

### För utvecklare

Gränssnittet ligger i `webb/src/redigera/` och byggs med `npm run build:redigera` till
`publicering/inst/redigera/`, som checkas in (paketet serverar det därifrån). Jobbet `webb` i CI bygger om
och misslyckas om bygget inte är uppdaterat. Servern och API:et ligger i `publicering/R/` (`server.R`,
`api.R`), och med paketet installerat startar `fiskkartor::redigera()` verktyget från R.

Gränssnittets tester i `webb/tests/redigera/` körs mot ett låtsas-API, vars svar ska följa `api.R`.
`hela.spec.ts` kör i stället hela verktyget mot den riktiga R-servern: en ny karta, Ändra fält, en ny
silhuett och Skicka till ett lokalt `origin`. Det kräver R med paketets beroenden, Git och UTF-8, och körs
i CI-jobbet `redigera`:

```sh
cd webb
REDIGERA_R=1 npx playwright test tests/redigera/hela.spec.ts
```

Testmiljön går också att starta för hand. Den byggs i en ny mapp och rör aldrig dina egna inställningar,
din cache, ditt repo eller GitHub; adressen står i `adress.txt`:

```sh
LANG=C.UTF-8 Rscript publicering/inst/skript/testmiljo-redigera.R /tmp/redigera-prov 8765
```
