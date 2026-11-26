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
  as.character(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null", na = "null"))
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
  rel <- enc2utf8(rel)
  if (grepl("^([/\\\\]|[A-Za-z]:)", rel)) avvisa()
  delar <- strsplit(gsub("\\\\", "/", rel), "/", fixed = TRUE)[[1]]
  if (any(delar == "..")) avvisa()
  rot <- normalizePath(filrot, winslash = "/", mustWork = FALSE)
  full <- normalizePath(file.path(rot, rel), winslash = "/", mustWork = FALSE)
  if (!.ar_inom(rot, full)) avvisa()
  full
}

#' Hittar filen även när namnet på disken har en annan Unicode-normalisering (NFD på delade
#' Mac-diskar) än den avkodade sökvägen. NA om ingen variant finns.
.hitta_normaliserad_fil <- function(sokvag) {
  sokvag <- enc2utf8(sokvag)
  kandidater <- c(sokvag, stringi::stri_trans_nfc(sokvag), stringi::stri_trans_nfd(sokvag),
                  file.path(dirname(sokvag), stringi::stri_trans_nfc(basename(sokvag))),
                  file.path(dirname(sokvag), stringi::stri_trans_nfd(basename(sokvag))))
  for (k in unique(kandidater)) if (file.exists(k) && !dir.exists(k)) return(k)
  NA_character_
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
  fil <- .hitta_normaliserad_fil(sokvag)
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

#' 32 slumpmässiga hexadecimala tecken, utan att ändra användarens slumptalsfrö.
.ny_nyckel <- function() {
  if (file.exists("/dev/urandom")) {
    con <- file("/dev/urandom", "rb", raw = TRUE)
    on.exit(close(con))
    return(paste(sprintf("%02x", as.integer(readBin(con, "raw", 16))), collapse = ""))
  }
  finns <- exists(".Random.seed", envir = globalenv(), inherits = FALSE)
  if (finns) fro <- get(".Random.seed", envir = globalenv())
  on.exit({
    if (finns) assign(".Random.seed", fro, envir = globalenv())
    else if (exists(".Random.seed", envir = globalenv(), inherits = FALSE)) {
      rm(".Random.seed", envir = globalenv())
    }
  }, add = TRUE)
  set.seed(NULL)
  paste(sample(c(0:9, letters[1:6]), 32, replace = TRUE), collapse = "")
}

.skapa_lage <- function(port, nyckel, installningsfil, cachemapp, webbmapp) {
  lage <- new.env(parent = emptyenv())
  lage$port <- port
  lage$nyckel <- nyckel
  lage$installningsfil <- installningsfil
  lage$cachemapp <- cachemapp
  lage$webbmapp <- webbmapp
  lage$rutter <- list()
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

.ui_fil <- function(lage, sokvag) {
  rubriker <- list("Cache-Control" = "no-store")
  rel <- sub("^/+", "", sokvag)
  fil <- NA_character_
  if (nzchar(rel)) {
    kand <- .inom_filrot(lage$webbmapp, rel)
    hittad <- .hitta_normaliserad_fil(kand)
    if (!is.na(hittad)) fil <- hittad
  }
  if (is.na(fil)) fil <- file.path(lage$webbmapp, "redigera.html")
  svar <- serva_fil(fil)
  if (svar$status == 404L) return(.fel_svar(404L, "Gränssnittet saknas (redigera.html)."))
  svar$headers <- c(svar$headers, rubriker)
  svar
}

# Förhandsvisningar och miniatyrer: bara 16 hexadecimala tecken och vitlistade filnamn.
.cachefil_for <- function(lage, sokvag, range) {
  vit <- "visning\\.tif|visning_3006\\.tif|radata\\.tif|radata_3006\\.tif"
  m <- regmatches(sokvag, regexec(paste0("^/forhandsvisning/([0-9a-f]{16})/(", vit, ")$"), sokvag))[[1]]
  if (length(m) == 3) {
    return(serva_fil(file.path(lage$cachemapp, "forhandsvisning", m[2], m[3]), range))
  }
  m <- regmatches(sokvag, regexec("^/miniatyr/([0-9a-f]{16})\\.png$", sokvag))[[1]]
  if (length(m) == 2) {
    return(serva_fil(file.path(lage$cachemapp, "miniatyrer", paste0(m[2], ".png")), range))
  }
  .fel_svar(404L, "Hittar inte filen.")
}

.hantera <- function(req, lage) {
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
      return(.fel_svar(403L, "Fel nyckel. Starta om redigera() och använd adressen som skrivs ut."))
    }
    return(list(status = 302L,
                headers = list(Location = "/",
                               "Set-Cookie" = paste0("fiskkartor=", lage$nyckel,
                                                     "; HttpOnly; SameSite=Strict; Path=/")),
                body = raw(0)))
  }

  # 3. Kakan
  if (!.har_kaka(req, lage$nyckel)) {
    return(.fel_svar(403L, "Saknar giltig kaka. Öppna adressen som redigera() skrev ut."))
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

#' Startar redigeringsverktyget: en lokal server på 127.0.0.1 och, om `oppna`, webbläsaren.
#' Körs tills man trycker Esc eller Ctrl+C.
redigera <- function(port = NULL, oppna = interactive(), installningsfil = .installningsfil(),
                     cachemapp = .cachemapp()) {
  if (is.null(port)) port <- httpuv::randomPort()
  lage <- .skapa_lage(port = port, nyckel = .ny_nyckel(), installningsfil = installningsfil,
                      cachemapp = cachemapp,
                      webbmapp = system.file("redigera", package = "fiskkartor"))
  server <- httpuv::startServer("127.0.0.1", port, skapa_app(lage))
  on.exit(httpuv::stopServer(server), add = TRUE)
  adress <- sprintf("http://127.0.0.1:%d/?nyckel=%s", port, lage$nyckel)
  message("Redigeringsverktyget körs på ", adress, "\nTryck Esc eller Ctrl+C för att stänga.")
  if (isTRUE(oppna)) utils::browseURL(adress)
  tryCatch(while (TRUE) httpuv::service(250), interrupt = function(i) NULL)
  message("Redigeringsverktyget är stängt.")
  invisible(NULL)
}
