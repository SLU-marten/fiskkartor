# Den lokala servern bakom redigeringsverktyget. Den binder bara 127.0.0.1 och släpper bara in anrop
# med rätt Host och den kaka som `?nyckel=` sätter. Filer serveras med stöd för Range, eftersom
# OpenLayers läser Cloud-Optimised GeoTIFF med Range-anrop.

# ---- Fel och svar -------------------------------------------------------------------------------

#' Signalerar ett fel som `skapa_app()` översätter till ett JSON-svar med given status.
.http_fel <- function(status, text) {
  stop(structure(class = c("fiskkartor_http", "error", "condition"),
                 list(message = text, call = NULL, status = as.integer(status))))
}

.json_text <- function(x) {
  as.character(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null", na = "null", digits = NA))
}

.json_svar <- function(data, status = 200L) {
  list(status = as.integer(status),
       headers = list("Content-Type" = "application/json; charset=utf-8"),
       body = charToRaw(enc2utf8(.json_text(data))))
}

.fel_svar <- function(status, text) .json_svar(list(fel = text), status)

.typ_for <- function(sokvag) {
  switch(tolower(tools::file_ext(sokvag)),
         html = "text/html; charset=utf-8",
         js = "text/javascript; charset=utf-8",
         css = "text/css; charset=utf-8",
         json = "application/json; charset=utf-8",
         svg = "image/svg+xml",
         png = "image/png",
         tif = , tiff = "image/tiff",
         woff2 = "font/woff2",
         "application/octet-stream")
}

# ---- Sökvägar -----------------------------------------------------------------------------------

#' Sant om `full` ligger under `rot`. Roten får ett avslutande "/" före jämförelsen, så att
#' `C:/filrot2` inte godtas mot `C:/filrot`. Skiftläge ignoreras bara på Windows.
.ar_inom <- function(rot, full, skiftokanslig = .Platform$OS.type == "windows") {
  prefix <- paste0(sub("/+$", "", rot), "/")
  if (skiftokanslig) {
    prefix <- tolower(prefix)
    full <- tolower(full)
  }
  startsWith(full, prefix) && nchar(full) > nchar(prefix)
}

#' Den absoluta sökvägen för `rel` under `filrot`, eller ett 400-fel om `rel` är absolut, innehåller
#' `..` eller (via en symlänk) pekar ut ur `filrot`.
.inom_filrot <- function(filrot, rel) {
  avvisa <- function() .http_fel(400, "Sökvägen ligger utanför filmappen (filrot).")
  if (!is.character(rel) || length(rel) != 1 || is.na(rel) || !nzchar(rel)) avvisa()
  if (!is.character(filrot) || length(filrot) != 1 || is.na(filrot) || !nzchar(filrot) ||
      !dir.exists(filrot)) {
    .http_fel(400, "Filmappen (filrot) är tom eller finns inte.")
  }
  rel <- enc2utf8(rel)
  if (grepl("^([/\\\\]|[A-Za-z]:)", rel)) avvisa()
  delar <- strsplit(gsub("\\\\", "/", rel), "/", fixed = TRUE)[[1]]
  if (any(delar == "..")) avvisa()
  rot <- normalizePath(filrot, winslash = "/", mustWork = FALSE)
  full <- normalizePath(file.path(rot, rel), winslash = "/", mustWork = FALSE)
  if (!.ar_inom(rot, full)) avvisa()
  full
}

#' Sökvägen till `rel` under `filrot` när filen finns, även om namnen på disken har en annan
#' Unicode-normalisering (NFD på delade Mac-diskar). Ger bara en sökväg inom `filrot` (annars 400),
#' och NA om filen inte finns.
.rotad_fil <- function(filrot, rel) {
  full <- .inom_filrot(filrot, rel)
  rot <- normalizePath(filrot, winslash = "/", mustWork = FALSE)
  funnen <- .hitta_fil(rot, gsub("\\\\", "/", enc2utf8(rel)))
  if (!file.exists(funnen) || dir.exists(funnen)) return(NA_character_)
  funnen <- normalizePath(funnen, winslash = "/", mustWork = FALSE)
  if (!.ar_inom(rot, funnen)) .http_fel(400, "Sökvägen ligger utanför filmappen (filrot).")
  funnen
}

# Samma för en enskild fil utan rot: provar andra Unicode-former av filnamnet.
.hitta_namn <- function(sokvag) {
  if (file.exists(sokvag) && !dir.exists(sokvag)) return(sokvag)
  f <- .hitta_fil(dirname(sokvag), basename(sokvag))
  if (file.exists(f) && !dir.exists(f)) f else NA_character_
}

# ---- Filer med Range ----------------------------------------------------------------------------

# Tolkar `bytes=a-b`, `bytes=a-` och `bytes=-n`. Returnerar c(start, slut) (0-baserat, inklusive)
# eller NULL om huvudet är trasigt eller ligger utanför filen.
.tolka_range <- function(range, total) {
  m <- regmatches(range, regexec("^bytes=([0-9]*)-([0-9]*)$", trimws(range)))[[1]]
  if (length(m) != 3 || (!nzchar(m[2]) && !nzchar(m[3]))) return(NULL)
  if (nchar(m[2]) > 15 || nchar(m[3]) > 15) return(NULL)
  a <- if (nzchar(m[2])) as.numeric(m[2]) else NA_real_
  b <- if (nzchar(m[3])) as.numeric(m[3]) else NA_real_
  if (is.na(a)) {                      # bytes=-n: de n sista byten
    if (b <= 0 || total == 0) return(NULL)
    return(c(max(total - b, 0), total - 1))
  }
  if (a >= total) return(NULL)
  if (is.na(b)) b <- total - 1
  if (b < a) return(NULL)
  c(a, min(b, total - 1))
}

#' Serverar en fil. Utan `range` svarar den 200 med hela filen; med `range` 206 med exakt de
#' byten (lästa med seek och readBin) eller 416 om området är trasigt eller utanför filen.
serva_fil <- function(sokvag, range = NULL, typ = NULL) {
  fil <- .hitta_namn(enc2utf8(sokvag))
  if (is.na(fil)) return(.fel_svar(404L, "Hittar inte filen."))
  total <- file.size(fil)
  if (is.null(typ)) typ <- .typ_for(fil)
  rubriker <- list("Content-Type" = typ, "Accept-Ranges" = "bytes")
  con <- file(fil, "rb")
  on.exit(close(con))
  if (is.null(range) || !nzchar(range)) {
    return(list(status = 200L, headers = rubriker, body = readBin(con, "raw", total)))
  }
  omr <- .tolka_range(range, total)
  if (is.null(omr)) {
    rubriker[["Content-Range"]] <- sprintf("bytes */%.0f", total)
    return(list(status = 416L, headers = rubriker, body = raw(0)))
  }
  seek(con, omr[1], rw = "read")
  kropp <- readBin(con, "raw", omr[2] - omr[1] + 1)
  rubriker[["Content-Range"]] <- sprintf("bytes %.0f-%.0f/%.0f", omr[1], omr[2], total)
  list(status = 206L, headers = rubriker, body = kropp)
}

# ---- Läge och nyckel ----------------------------------------------------------------------------

.ar_windows <- function() .Platform$OS.type == "windows"

#' De 32 första hexadecimala tecknen i utdata, eller NULL om utdata inte duger.
.giltig_hex <- function(ut) {
  if (!is.character(ut)) return(NULL)
  ut <- trimws(ut)
  ut <- ut[nzchar(ut)]
  if (length(ut) == 0) return(NULL)
  if (!grepl("^[0-9a-fA-F]{32,}$", ut[1])) return(NULL)
  tolower(substr(ut[1], 1, 32))
}

.slump_unix <- function() {
  if (!file.exists("/dev/urandom")) return(NULL)
  tryCatch({
    con <- file("/dev/urandom", "rb", raw = TRUE)
    on.exit(close(con))
    .giltig_hex(paste(sprintf("%02x", as.integer(readBin(con, "raw", 16))), collapse = ""))
  }, error = function(e) NULL)
}

.slump_windows <- function() {
  kommando <- paste0("$b = New-Object byte[] 16; ",
                     "[System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); ",
                     "($b | ForEach-Object { $_.ToString('x2') }) -join ''")
  tryCatch(
    .giltig_hex(suppressWarnings(system2("powershell",
                                         c("-NoProfile", "-NonInteractive", "-InputFormat", "None", "-Command",
                                           shQuote(kommando, type = "cmd")),
                                         stdout = TRUE, stderr = FALSE, timeout = 10))),
    error = function(e) NULL)
}

#' 32 slumpmässiga hexadecimala tecken från operativsystemets slump (/dev/urandom på unix,
#' PowerShell på Windows), utan att ändra användarens slumptalsfrö. Först i sista hand används R:s
#' egen slump.
.ny_nyckel <- function() {
  hex <- if (.ar_windows()) .slump_windows() else .slump_unix()
  if (!is.null(hex)) return(hex)
  warning("Hittade ingen säker slumpkälla; nyckeln är svagare än vanligt.", call. = FALSE)
  finns <- exists(".Random.seed", envir = globalenv(), inherits = FALSE)
  if (finns) fro <- get(".Random.seed", envir = globalenv())
  on.exit({
    if (finns) assign(".Random.seed", fro, envir = globalenv())
    else if (exists(".Random.seed", envir = globalenv(), inherits = FALSE)) {
      rm(".Random.seed", envir = globalenv())
    }
  })
  set.seed(NULL)
  paste(sample(c(0:9, letters[1:6]), 32, replace = TRUE), collapse = "")
}

.skapa_lage <- function(port, nyckel, installningsfil, cachemapp, webbmapp, startrepo = NULL) {
  lage <- new.env(parent = emptyenv())
  lage$port <- port
  lage$nyckel <- nyckel
  lage$installningsfil <- installningsfil
  lage$cachemapp <- cachemapp
  lage$webbmapp <- webbmapp
  lage$rutter <- .api_rutter()
  # Repot som startfilen ligger i, föreslaget i Inställningar första gången (NULL: inget förslag).
  lage$startrepo <- startrepo
  # Satt av .vid_start(): meddelanden från starten och om användaren får skicka till GitHub.
  lage$startmeddelanden <- character(0)
  lage$kan_skicka <- TRUE
  # Vad GitHub sa om inloggningen ("saknas", "nekad" eller NULL), kontot som nekades, meddelandet om det
  # (bland startmeddelandena) och jobbet logga_in som pågår.
  lage$inloggning <- NULL
  lage$konto <- NULL
  lage$inloggningstext <- NULL
  lage$loggar_in <- NULL
  # Mappen där filfönstret senast valde rasterfiler: där börjar det nästa gång (NULL: inte än).
  lage$filmapp <- NULL
  # Det senaste ändrande jobbet och jobbet hasha som servern har startat, hasha-jobbets filer och de
  # källfiler (sökväg, storlek, ändringstid) som inte ska hashas igen (se .starta_hasha()).
  lage$andrande_jobb <- NULL
  lage$hashjobb <- NULL
  lage$hashfiler <- character(0)
  lage$hashforsok <- character(0)
  lage
}

# ---- Appen --------------------------------------------------------------------------------------

.avkoda_url <- function(x) {
  ut <- tryCatch(utils::URLdecode(x), error = function(e) x)
  Encoding(ut) <- "UTF-8"
  ut
}

.rubrik <- function(req, namn) {
  v <- req[[namn]]
  if (is.null(v) || length(v) != 1 || is.na(v)) NULL else as.character(v)
}

.har_kaka <- function(req, nyckel) {
  kaka <- .rubrik(req, "HTTP_COOKIE")
  if (is.null(kaka)) return(FALSE)
  delar <- trimws(strsplit(kaka, ";", fixed = TRUE)[[1]])
  any(delar == paste0("fiskkartor=", nyckel))
}

.nyckel_i_fragan <- function(query) {
  q <- sub("^\\?", "", query %||% "")
  if (!nzchar(q)) return(NULL)
  for (del in strsplit(q, "&", fixed = TRUE)[[1]]) {
    kv <- regmatches(del, regexec("^nyckel=(.*)$", del))[[1]]
    if (length(kv) == 2) return(.avkoda_url(kv[2]))
  }
  NULL
}

.ar_svar <- function(x) is.list(x) && all(c("status", "headers", "body") %in% names(x))

# Adressen med nyckeln, som startfilen öppnar och knappen Öppna i en annan webbläsare kopierar.
.adress <- function(lage) sprintf("http://127.0.0.1:%d/?nyckel=%s", lage$port, lage$nyckel)

# Sidan som en webbläsare utan verktygets kaka får: adressen skrevs in för hand eller kopierades från
# adressfältet (där nyckeln inte står kvar efter starten) till en annan webbläsare.
.UTAN_NYCKEL_SIDA <- paste(
  '<!doctype html>',
  '<html lang="sv">',
  '<head>',
  '<meta charset="utf-8">',
  '<meta name="viewport" content="width=device-width, initial-scale=1">',
  '<title>Fiskkartor \u2013 redigering</title>',
  '<style>',
  'body { font-family: system-ui, sans-serif; max-width: 40rem; margin: 3rem auto; padding: 0 1rem;',
  '       line-height: 1.5; color: #1f1f1f; background: #ffffff; }',
  'h1 { font-weight: 400; color: #154734; }',
  'li { margin-bottom: 0.4rem; }',
  '</style>',
  '</head>',
  '<body>',
  '<h1>Öppna redigeringsverktyget</h1>',
  '<p>Den här webbläsaren har inte fått verktygets nyckel, så verktyget visas inte här. Nyckeln står bara',
  'i adressen som verktyget öppnar själv, inte i adressfältet efteråt.</p>',
  '<p>Så öppnar du verktyget i den här webbläsaren:</p>',
  '<ol>',
  '<li>Gå till verktyget i webbläsaren där det redan är öppet.</li>',
  '<li>Tryck på <strong>Öppna i en annan webbläsare</strong> längst ner på sidan. Då kopieras adressen.</li>',
  '<li>Klistra in adressen i adressfältet här och tryck på Enter.</li>',
  '</ol>',
  '<p>Är verktyget inte öppet någonstans? Stäng verktygets svarta fönster och dubbelklicka på',
  '<strong>Redigera fiskkartor</strong> igen.</p>',
  '</body>',
  '</html>',
  sep = "\n")

# 403 med sidan ovan för sidor, och JSON (som gränssnittet läser) för API:t och övriga anrop.
.utan_nyckel_svar <- function(metod, sokvag, text) {
  if (!(metod %in% c("GET", "HEAD")) || grepl("^/(api|forhandsvisning|miniatyr|data)(/|$)", sokvag)) {
    return(.fel_svar(403L, text))
  }
  list(status = 403L,
       headers = list("Content-Type" = "text/html; charset=utf-8", "Cache-Control" = "no-store"),
       body = charToRaw(enc2utf8(.UTAN_NYCKEL_SIDA)))
}

.ui_fil <- function(lage, sokvag) {
  web <- lage$webbmapp
  if (!is.character(web) || length(web) != 1 || is.na(web) || !nzchar(web) || !dir.exists(web)) {
    return(.fel_svar(500L, "Gränssnittets mapp saknas. Bygg om eller installera om paketet."))
  }
  rel <- sub("^/+", "", sokvag)
  fil <- if (nzchar(rel)) .rotad_fil(web, rel) else NA_character_
  if (is.na(fil)) fil <- .rotad_fil(web, "redigera.html")
  if (is.na(fil)) return(.fel_svar(404L, "Gränssnittet saknas (redigera.html)."))
  svar <- serva_fil(fil)
  svar$headers <- c(svar$headers, list("Cache-Control" = "no-store"))
  svar
}

.serva_cachefil <- function(lage, rel, range) {
  fil <- .rotad_fil(lage$cachemapp, rel)
  if (is.na(fil)) .fel_svar(404L, "Hittar inte filen.") else serva_fil(fil, range)
}

# Förhandsvisningar och miniatyrer: bara 16 hexadecimala tecken och vitlistade filnamn.
.cachefil_for <- function(lage, sokvag, range) {
  vit <- "visning\\.tif|visning_3006\\.tif|radata\\.tif|radata_3006\\.tif"
  m <- regmatches(sokvag, regexec(paste0("^/forhandsvisning/([0-9a-f]{16})/(", vit, ")$"), sokvag))[[1]]
  if (length(m) == 3) {
    return(.serva_cachefil(lage, file.path("forhandsvisning", m[2], m[3]), range))
  }
  m <- regmatches(sokvag, regexec("^/miniatyr/([0-9a-f]{16})\\.png$", sokvag))[[1]]
  if (length(m) == 2) {
    return(.serva_cachefil(lage, file.path("miniatyrer", paste0(m[2], ".png")), range))
  }
  .fel_svar(404L, "Hittar inte filen.")
}

# Publicerade kartfiler i dataträdet (/data/kartor/.../vN/visning.tif och de andra COG:arna): för
# förhandsvisningen av en publicerad karta vars original inte finns på datorn. Bara filnamnen som
# publicera() skriver, och bara inom dataträdet.
.datafil_for <- function(lage, sokvag, range) {
  rel <- sub("^/data/", "", sokvag)
  inst <- las_installningar(lage$installningsfil)
  if (is.null(inst) || !nzchar(inst$data) || !dir.exists(inst$data) || !.sakert_relativ(rel) ||
      !grepl("^kartor/(.+/)?v[0-9]+/(visning|radata)(_3006)?\\.tif$", rel)) {
    return(.fel_svar(404L, "Hittar inte filen."))
  }
  fil <- .rotad_fil(inst$data, rel)
  if (is.na(fil)) .fel_svar(404L, "Hittar inte filen.") else serva_fil(fil, range)
}

.hantera <- function(req, lage) {
  .natverk_nollstall()
  metod <- toupper(.rubrik(req, "REQUEST_METHOD") %||% "GET")
  sokvag <- .avkoda_url(.rubrik(req, "PATH_INFO") %||% "/")

  # 1. Host
  tillatna <- paste0(c("127.0.0.1:", "localhost:"), lage$port)
  host <- .rubrik(req, "HTTP_HOST")
  if (is.null(host) || !(tolower(host) %in% tillatna)) {
    return(.fel_svar(403L, "Otillåten värd."))
  }

  # 2. Nyckeln blir en kaka
  if (identical(sokvag, "/") && !is.null(.nyckel_i_fragan(.rubrik(req, "QUERY_STRING")))) {
    if (!identical(.nyckel_i_fragan(.rubrik(req, "QUERY_STRING")), lage$nyckel)) {
      return(.utan_nyckel_svar(metod, sokvag, "Fel nyckel. Starta om redigera() och använd adressen som skrivs ut."))
    }
    return(list(status = 302L,
                headers = list(Location = "/",
                               "Set-Cookie" = paste0("fiskkartor=", lage$nyckel,
                                                     "; HttpOnly; SameSite=Strict; Path=/")),
                body = raw(0)))
  }

  # 3. Kakan
  if (!.har_kaka(req, lage$nyckel)) {
    return(.utan_nyckel_svar(metod, sokvag, "Saknar giltig kaka. Öppna adressen som redigera() skrev ut."))
  }

  # 4. Ändrande anrop kräver X-Fiskkartor
  if (!(metod %in% c("GET", "HEAD")) && !identical(.rubrik(req, "HTTP_X_FISKKARTOR"), "1")) {
    return(.fel_svar(403L, "Saknar huvudet X-Fiskkartor."))
  }

  # 5. Rutterna
  for (rutt in lage$rutter) {
    if (!(metod == rutt$metod || (metod == "HEAD" && rutt$metod == "GET"))) next
    m <- regmatches(sokvag, regexec(rutt$monster, sokvag))[[1]]
    if (length(m) == 0) next
    res <- rutt$fn(req, lage, as.list(m[-1]))
    return(if (.ar_svar(res)) res else .json_svar(res, 200L))
  }

  # 6. Cachen, sedan gränssnittet
  range <- .rubrik(req, "HTTP_RANGE")
  if (grepl("^/(forhandsvisning|miniatyr)(/|$)", sokvag)) return(.cachefil_for(lage, sokvag, range))
  if (grepl("^/data(/|$)", sokvag)) return(.datafil_for(lage, sokvag, range))
  if (grepl("^/api(/|$)", sokvag)) return(.fel_svar(404L, sprintf("Hittar inte %s.", sokvag)))
  .ui_fil(lage, sokvag)
}

#' Appen för httpuv. Villkoren och ordningen står i planen: Host, nyckel, kaka, X-Fiskkartor,
#' rutter, filer. Alla svar får Referrer-Policy.
skapa_app <- function(lage) {
  list(call = function(req) {
    svar <- tryCatch(
      .hantera(req, lage),
      fiskkartor_konflikt = function(e) .fel_svar(409L, conditionMessage(e)),
      fiskkartor_dubblett = function(e) .fel_svar(409L, conditionMessage(e)),
      fiskkartor_upptagen = function(e) .fel_svar(409L, conditionMessage(e)),
      fiskkartor_http = function(e) .fel_svar(e$status, conditionMessage(e)),
      error = function(e) .fel_svar(500L, conditionMessage(e)))
    svar$headers[["Referrer-Policy"]] <- "no-referrer"
    svar
  })
}

# Gränssnittets mapp (inst/redigera), eller ett fel som säger att paketet behöver installeras om.
.kontrollera_webbmapp <- function(webbmapp) {
  if (!is.character(webbmapp) || length(webbmapp) != 1 || is.na(webbmapp) || !nzchar(webbmapp) ||
      !dir.exists(webbmapp)) {
    stop("Gränssnittets filer (inst/redigera) saknas i paketet. Installera om paketet efter att ",
         "gränssnittet byggts, och starta sedan redigera() igen.", call. = FALSE)
  }
  webbmapp
}

#' Startar redigeringsverktyget: en lokal server på 127.0.0.1 och, om `oppna`, webbläsaren.
#' Körs tills man stänger fönstret eller trycker Ctrl+C. `repo` är repot som startfilen ligger i; det
#' föreslås i Inställningar första gången.
redigera <- function(port = NULL, oppna = interactive(), installningsfil = .installningsfil(),
                     cachemapp = .cachemapp(), repo = NULL) {
  if (!is.null(repo) && (length(repo) != 1 || is.na(repo) ||
                         !file.exists(file.path(repo, "katalog", "katalog.xlsx")))) repo <- NULL
  if (!is.null(repo)) repo <- normalizePath(repo, winslash = "/")
  webbmapp <- .kontrollera_webbmapp(system.file("redigera", package = "fiskkartor"))
  if (is.null(port)) port <- httpuv::randomPort()
  lage <- .skapa_lage(port = port, nyckel = .ny_nyckel(), installningsfil = installningsfil,
                      cachemapp = cachemapp,
                      webbmapp = webbmapp, startrepo = repo)
  # Städningen får aldrig hindra starten.
  tryCatch(stada_cache(cachemapp), error = function(e) NULL)
  message("Hämtar main och kontrollerar GitHub ...")
  .vid_start(lage)
  server <- httpuv::startServer("127.0.0.1", port, skapa_app(lage))
  on.exit(httpuv::stopServer(server), add = TRUE)
  adress <- .adress(lage)
  message("Redigeringsverktyget körs på ", adress, "\nStäng fönstret eller tryck Ctrl+C för att avsluta.")
  if (isTRUE(oppna)) utils::browseURL(adress)
  tryCatch(while (TRUE) httpuv::service(250), interrupt = function(i) NULL)
  message("Redigeringsverktyget är stängt.")
  invisible(NULL)
}
