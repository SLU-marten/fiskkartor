# JSON-API:et för redigeringsverktyget (tabellen "API:et" i planen). Varje rutt är tunn: tolka
# anropet, anropa paketets funktion och forma svaret efter typerna i webb/src/redigera/api.ts, med
# camelCase-nycklar. Listor som ska vara JSON-listor skyddas med I() eller är listor av listor
# (auto_unbox gör annars en lista med ett element till en skalär); saknade värden blir null.
# Allt långsamt körs som bakgrundsjobb (jobb.R, jobbtyper.R) med jobbmappen och cachen i
# `lage$cachemapp`, så att tester aldrig rör användarens riktiga cache.

# ---- Anropet ------------------------------------------------------------------------------------

.MAX_KROPP <- 20 * 2^20

.las_kropp <- function(req) {
  inp <- req$rook.input
  if (is.null(inp) || is.null(inp$read)) return(raw(0))
  b <- inp$read(.MAX_KROPP + 1)
  if (length(b) > .MAX_KROPP) .http_fel(400, "Filen är för stor. Den får vara högst 20 MB.")
  b
}

.las_json <- function(req) {
  b <- .las_kropp(req)
  if (!length(b)) return(list())
  j <- tryCatch({
    text <- rawToChar(b)
    Encoding(text) <- "UTF-8"
    jsonlite::fromJSON(text, simplifyVector = FALSE)
  }, error = function(e) .http_fel(400, "Anropet har ogiltig JSON."))
  if (!is.list(j)) .http_fel(400, "Anropet ska vara ett JSON-objekt.")
  j
}

# Ett värde ur frågan (?namn=värde), avkodat (också + som blanksteg) och i NFC. NA om det saknas
# eller är tomt.
.fraga <- function(req, namn) {
  q <- sub("^\\?", "", .rubrik(req, "QUERY_STRING") %||% "")
  for (del in strsplit(q, "&", fixed = TRUE)[[1]]) {
    kv <- regmatches(del, regexec(paste0("^", namn, "=(.*)$"), del))[[1]]
    if (length(kv) != 2) next
    v <- stringi::stri_trans_nfc(.avkoda_url(gsub("+", " ", kv[2], fixed = TRUE)))
    return(if (nzchar(v)) v else NA_character_)
  }
  NA_character_
}

.UPPLADDNINGSTYPER <- c("image/png" = "png", "image/jpeg" = "jpg", "image/jpg" = "jpg",
                        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" = "xlsx")

# Filändelsen för en uppladdad fil: ur filens första byte (PNG 89 50 4E 47, JPEG FF D8, ZIP 50 4B
# = .xlsx) och annars ur Content-Type. readxl och GDAL avgör formatet på ändelsen.
.andelse_for <- function(b, typ) {
  borjar <- function(m) length(b) >= length(m) && identical(b[seq_along(m)], as.raw(m))
  if (borjar(c(0x89, 0x50, 0x4e, 0x47))) return("png")
  if (borjar(c(0xff, 0xd8))) return("jpg")
  if (borjar(c(0x50, 0x4b))) return("xlsx")
  typ <- tolower(trimws(sub(";.*$", "", typ %||% "")))
  if (typ %in% names(.UPPLADDNINGSTYPER)) .UPPLADDNINGSTYPER[[typ]] else NA_character_
}

#' Sparar anropets kropp (högst 20 MB) i en tillfällig fil med rätt ändelse och ger sökvägen.
#' Anroparen tar bort filen; den hamnar aldrig i repot.
.spara_uppladdning <- function(req, tillatna) {
  b <- .las_kropp(req)
  if (!length(b)) .http_fel(400, "Filen är tom.")
  ext <- .andelse_for(b, .rubrik(req, "CONTENT_TYPE") %||% .rubrik(req, "HTTP_CONTENT_TYPE"))
  if (is.na(ext) || !ext %in% tillatna) {
    .http_fel(400, if ("xlsx" %in% tillatna) "Filen är inte en Excelfil (.xlsx)." else
      "Filen är inte en bild (PNG eller JPEG).")
  }
  fil <- tempfile("uppladdning", fileext = paste0(".", ext))
  writeBin(b, fil)
  fil
}

.upptagen <- function(text = "Ett jobb pågår redan. Vänta tills det är klart.") {
  stop(structure(class = c("fiskkartor_upptagen", "error", "condition"), list(message = text, call = NULL)))
}

# ---- Inställningar och läge ---------------------------------------------------------------------

.katalogfil <- function(inst) file.path(inst$repo, "katalog", "katalog.xlsx")

# Felet när repot i inställningarna inte har katalogen (till exempel flyttat), annars NULL.
.repo_fel <- function(inst) {
  if (file.exists(.katalogfil(inst))) return(NULL)
  sprintf("Hittar inte katalog/katalog.xlsx i repot %s. Ändra inställningarna.", inst$repo)
}

.inst <- function(lage) {
  inst <- las_installningar(lage$installningsfil)
  if (is.null(inst)) .http_fel(400, "Inställningarna saknas. Ange repot, filmappen och dataträdet först.")
  fel <- .repo_fel(inst)
  if (!is.null(fel)) .http_fel(400, fel)
  inst
}
.silhuettfil <- function(inst) file.path(inst$repo, .SILHUETTJSON)
.filrot_nas <- function(inst) nzchar(inst$filrot) && dir.exists(inst$filrot)
.jobbmapp_i <- function(lage) .jobbmapp(lage$cachemapp)

.kraver_data <- function(inst) {
  if (!nzchar(inst$data)) .http_fel(400, "Ange en mapp för dataträdet i inställningarna.")
}

# Grenens poster som de var när dataträdet hämtades eller skickades senast (grundkopian).
.grundposter <- function(inst) {
  f <- file.path(inst$data, .GRUNDJSON)
  if (nzchar(inst$data) && file.exists(f)) .poster_ur_json(readLines(f, warn = FALSE, encoding = "UTF-8")) else list()
}

# Ändringar som inte är skickade, utan nätverk: kartor vars post i dataträdets katalog.json skiljer
# sig från grundkopian (alla när kopian saknas), +1 när katalogfilerna skiljer sig från HEAD, en per
# silhuett som är ny eller ändrad mot HEAD, och en per lokal commit med katalog- eller silhuettfilerna
# som inte är skickad till origin/main (till exempel när pushen till main misslyckades).
.ej_skickade <- function(inst) {
  n <- 0L
  f <- file.path(inst$data, "katalog", "katalog.json")
  if (nzchar(inst$data) && file.exists(f)) {
    lokala <- .poster_ur_json(readLines(f, warn = FALSE, encoding = "UTF-8"))
    grund <- .grundposter(inst)
    n <- n + sum(!vapply(names(lokala), function(id) id %in% names(grund) && identical(lokala[[id]], grund[[id]]),
                         TRUE))
    # Kartor som är borttagna ur dataträdet men finns på grenen.
    if (file.exists(file.path(inst$data, .GRUNDJSON))) n <- n + length(setdiff(names(grund), names(lokala)))
  }
  if (dir.exists(inst$repo)) {
    # --name-only i stället för --quiet: utskriften skiljer en ändring från ett fel eller en varning.
    d <- .git_utfall(c("-c", "core.quotepath=off", "diff", "--name-only", "HEAD", "--", KATALOG_FILER), inst$repo)
    if (d$ok && any(d$utskrift %in% KATALOG_FILER)) n <- n + 1L
    n <- n + length(.silhuettnamn_som_skiljer(inst$repo, "HEAD"))
    egna <- .git_utfall(c("rev-list", "--count", "origin/main..HEAD", "--", KATALOG_FILER, SILHUETT_FILER), inst$repo)
    if (egna$ok && length(egna$utskrift)) n <- n + max(0L, suppressWarnings(as.integer(egna$utskrift[1])), na.rm = TRUE)
  }
  n
}

# Statusen för ett ändrande jobb som den här servern har startat, om det pågår.
.aktivt_jobb <- function(lage) {
  if (is.null(lage$andrande_jobb)) return(NULL)
  s <- tryCatch(jobb_lage(lage$andrande_jobb, .jobbmapp_i(lage)), error = function(e) NULL)
  if (!is.null(s) && identical(s$tillstand, "pagar")) s else NULL
}

.starta_andrande <- function(lage, typ, arg) {
  id <- starta_jobb(typ, arg, mapp = .jobbmapp_i(lage), andrar = TRUE)
  lage$andrande_jobb <- id
  id
}

# Medan verktyget börjar om får katalogen och silhuetterna inte ändras (de återställs då).
.inte_under_borja_om <- function(lage) {
  s <- .aktivt_jobb(lage)
  if (!is.null(s) && identical(s$typ, "borja_om")) {
    .upptagen("Verktyget börjar om från kollegans version. Vänta tills det är klart.")
  }
}

.lage_json <- function(lage) {
  inst <- las_installningar(lage$installningsfil)
  medd <- lage$startmeddelanden
  if (!is.null(inst)) medd <- c(medd, .repo_fel(inst))
  if (!is.null(inst) && nzchar(inst$filrot) && !.filrot_nas(inst)) {
    medd <- c(medd, sprintf("Den gemensamma disken (%s) går inte att nå.", inst$filrot))
  }
  list(installningar = inst, meddelanden = I(as.character(medd)),
       kanSkicka = !is.null(inst) && isTRUE(lage$kan_skicka),
       ejSkickade = if (is.null(inst)) 0L else .ej_skickade(inst),
       jobb = .aktivt_jobb(lage)$id,
       inloggning = lage$inloggning,
       mappdialog = isTRUE(.mappdialog_finns()),
       startrepo = lage$startrepo)
}

#' Stegen vid start (i redigera() och efter PUT /api/installningar): hämtar main, startar jobbet
#' hamta_data när dataträdet saknas eller är tomt (annars ordnas grunden, .ordna_grund, så att status och
#' ejSkickade stämmer utan nätverk) och tar reda på om användaren får skicka. Fel blir meddelanden i
#' Lage. `kanSkicka` är FALSE bara när GitHub säger nej; okänt (inget nätverk) räknas som ja, så att
#' Skicka-dialogen kan förklara hindret när det är dags.
.vid_start <- function(lage) {
  .natverk_nollstall()
  lage$startmeddelanden <- character(0)
  lage$kan_skicka <- TRUE
  inst <- las_installningar(lage$installningsfil)
  if (is.null(inst)) return(invisible(lage))
  medd <- character(0)
  fel <- tryCatch(hamta_main(inst$repo), error = function(e) conditionMessage(e))
  if (nzchar(fel)) medd <- c(medd, fel)
  if (!nzchar(inst$data)) {
    medd <- c(medd, "Ange en mapp för dataträdet i inställningarna.")
  } else if (.data_i_repot(inst$repo, inst$data)) {
    medd <- c(medd, .DATA_I_REPOT)
  } else if (.datamapp_tom(inst$data)) {
    r <- tryCatch(.starta_andrande(lage, "hamta_data", list(remote = .remote_av(inst$repo), mapp = inst$data)),
                  error = function(e) e)
    if (inherits(r, "error")) medd <- c(medd, paste("Dataträdet kunde inte hämtas:", conditionMessage(r)))
  } else if (is.null(.aktivt_jobb(lage))) {
    # Utan nätverk säger Skicka-dialogen till; här räcker det att grunden ordnas när det går.
    hinder <- tryCatch({
      remote <- .remote_av(inst$repo)
      .ordna_grund(inst$data, remote, .data_nu(remote))
    }, error = function(e) character(0))
    medd <- c(medd, setdiff(hinder, .NAS_INTE))
  }
  lage$startmeddelanden <- medd
  .kontrollera_github(lage, inst, git_lage(inst$repo)$kan_pusha)
  invisible(lage)
}

# Sparar vad GitHub sa om att skicka (kan_pusha från git_lage() eller logga_in_github()) i läget:
# kan_skicka, inloggning ("saknas", "nekad" eller NULL), kontot som nekades och meddelandet om det.
# Ett tidigare meddelande om inloggningen byts ut.
.kontrollera_github <- function(lage, inst, kan) {
  if (!is.null(lage$inloggningstext)) lage$startmeddelanden <- setdiff(lage$startmeddelanden, lage$inloggningstext)
  lage$kan_skicka <- !isFALSE(kan)
  lage$inloggning <- attr(kan, "inloggning")
  lage$konto <- attr(kan, "konto")
  text <- if (!is.null(lage$inloggning)) attr(kan, "meddelande") else NULL
  lage$inloggningstext <- text
  lage$startmeddelanden <- c(lage$startmeddelanden, text)
  invisible(lage)
}

# ---- Rader och status ---------------------------------------------------------------------------

# En rad ur las_katalog() som Rad: all text, visas som ja, nej eller utkast. Celler som inte gick att
# tolka (visas, ar) visas som de står i Excel.
.rad_ut <- function(df, i) {
  ratext <- attr(df, "ratext")
  rad <- lapply(KATALOG_KOLUMNER, function(k) {
    v <- df[[k]][[i]]
    if (k == "visas") {
      if (isTRUE(df$utkast[[i]])) return("utkast")
      if (is.na(v)) return(if (is.null(ratext)) NA_character_ else ratext$visas[[i]])
      return(if (v) "ja" else "nej")
    }
    if (k == "ar" && is.na(v) && !is.null(ratext)) return(ratext$ar[[i]])
    as.character(v)
  })
  stats::setNames(rad, KATALOG_KOLUMNER)
}

# En Rad (JSON) som en rad i samma form som las_katalog() ger, städad av samma funktion
# (.stada_katalog), med cellfel för visas och ar som inte går att tolka.
.rad_in <- function(rad) {
  if (!is.list(rad) || is.null(names(rad))) .http_fel(400, "Raden saknas i anropet.")
  varden <- lapply(KATALOG_KOLUMNER, function(k) {
    v <- unlist(rad[[k]])
    if (!length(v)) NA_character_ else as.character(v[[1]])
  })
  df <- .stada_katalog(as.data.frame(stats::setNames(varden, KATALOG_KOLUMNER), stringsAsFactors = FALSE))
  if (!nrow(df)) .http_fel(400, "Raden är tom.")
  df
}

# Källfilernas sökvägar i en rad från gränssnittet: 400 för en sökväg med ".." och för en fil som inte är
# .tif eller .tiff. Hela sökvägar (valda i filfönstret, var som helst) och sökvägar relativa till filrot
# godtas; att filen finns kontrollerar validera_rad().
.kontrollera_kallfiler <- function(inst, rad) {
  filer <- c(fil_klassad = rad$fil_klassad[[1]], fil_kontinuerlig = rad$fil_kontinuerlig[[1]])
  l <- tryCatch(tolka_lager(rad$lager[[1]]), error = function(e) NULL)
  if (!is.null(l)) filer <- c(filer, stats::setNames(l$fil, rep("lager", nrow(l))))
  for (i in seq_along(filer)) {
    f <- filer[[i]]
    k <- names(filer)[i]
    if (is.na(f)) next
    if (!.sakert_relativ(f)) .http_fel(400, .utanfor_filrot_text(k, f))
    if (!.ar_tif(f)) .http_fel(400, .inte_tif_text(k, f))
  }
  invisible(rad)
}

# En källfil som gränssnittet vill läsa (fakta, förhandsvisning, miniatyr): en absolut sökväg till en
# .tif/.tiff (vald i filfönstret), eller en sökväg relativ till filrot. Ger sökvägen när filen finns,
# annars NA; 400 för "..", för en annan filtyp eller (relativt) för en sökväg som pekar ut ur filrot.
.las_kallfil <- function(inst, f) {
  f <- gsub("\\\\", "/", enc2utf8(f))
  if (!.sakert_relativ(f)) .http_fel(400, "Sökvägen får inte innehålla '..'.")
  if (.ar_absolut(f)) {
    if (!.ar_tif(f)) .http_fel(400, "Bara .tif- och .tiff-filer kan läsas.")
    s <- .kallsokvag(NA_character_, f)
    return(if (.kalla_finns(s)) normalizePath(s, winslash = "/") else NA_character_)
  }
  if (!nzchar(inst$filrot)) return(NA_character_)
  .rotad_fil(inst$filrot, f)
}

# `version`: kartans aktuella version i dataträdets katalog.json (aktuellVersion), null när kartan inte
# är publicerad. `lokalt` är posterna ur .las_kartor().
.kartrad <- function(df, i, status, fel, lokalt) {
  v <- lokalt[[df$id[[i]]]]$aktuellVersion
  list(rad = .rad_ut(df, i), status = status, fel = I(as.character(fel)),
       version = if (is.null(v)) NULL else as.integer(v))
}

# Nycklar (sökväg, storlek, ändringstid) för filer, så att en spärr släpper när filen ändras.
.filnycklar <- function(filer) {
  info <- file.info(filer)
  paste(filer, info$size, as.numeric(info$mtime), sep = "|")
}

# Startar jobbet hasha för källfiler som saknar hash, om det inte redan pågår. När förra jobbet är
# klart spärras bara filerna det inte kunde läsa (resultatets `olasbara`); en fil som har en hash men
# saknas i cachen igen (en annan process skrev över den) provas på nytt. Ett jobb som inte blev klart
# spärrar alla sina filer, så att kartlistan inte startar samma jobb om och om igen. En spärr gäller
# så länge filen är oförändrad. Ger jobbets id, eller NULL när inget pågår.
.starta_hasha <- function(lage, filer) {
  if (!is.null(lage$hashjobb)) {
    s <- tryCatch(jobb_lage(lage$hashjobb, .jobbmapp_i(lage)), error = function(e) NULL)
    if (!is.null(s) && identical(s$tillstand, "pagar")) return(lage$hashjobb)
    sparrade <- if (identical(s$tillstand, "klar")) .textlista(s$resultat$olasbara) else lage$hashfiler
    lage$hashforsok <- unique(c(lage$hashforsok, .filnycklar(sparrade)))
    lage$hashjobb <- NULL
  }
  filer <- filer[!.filnycklar(filer) %in% lage$hashforsok]
  if (!length(filer)) return(NULL)
  lage$hashfiler <- filer
  lage$hashjobb <- starta_jobb("hasha", list(filer = I(filer), cache = .cachefil(lage$cachemapp)),
                               mapp = .jobbmapp_i(lage))
  lage$hashjobb
}

# Status för raderna i df: hashar bara ur cachen, och jobbet hasha för det som saknas. Källfiler som inte
# hittas hashas inte (en publicerad karta räknas då som oförändrad). Ger list(status, lokalt, jobb).
.kartstatus <- function(lage, inst, df) {
  lokalt <- if (nzchar(inst$data)) .las_kartor(mal_lokal(inst$data)) else list()
  filrot <- if (nzchar(inst$filrot)) inst$filrot else NA_character_
  rel <- radernas_kallfiler(df)
  rel <- rel[vapply(rel, .sakert_relativ, TRUE) & .ar_tif(rel)]
  filer <- unique(vapply(rel, function(r) .kallsokvag(filrot, r), "", USE.NAMES = FALSE))
  filer <- filer[vapply(filer, .kalla_finns, TRUE)]
  hashar <- kallhash(filer, cache = .cachefil(lage$cachemapp), bara_cache = TRUE)
  jobb <- .starta_hasha(lage, filer[is.na(hashar)])
  status <- karta_status(df, lokalt, .grundposter(inst), hashar[!is.na(hashar)], filrot)
  list(status = status, lokalt = lokalt, jobb = jobb)
}

# KartRad för raderna med de givna id:na, lästa på nytt ur katalogen.
.kartrader <- function(lage, inst, ids) {
  df <- las_katalog(.katalogfil(inst))
  rader <- which(!is.na(df$id) & df$id %in% ids)
  ks <- .kartstatus(lage, inst, df[rader, , drop = FALSE])
  st <- ks$status
  lapply(seq_along(rader), function(j) .kartrad(df, rader[j], st$status[[j]], st$fel[[j]], ks$lokalt))
}

.andringar_json <- function(d) {
  lapply(seq_len(nrow(d)), function(i) list(id = d$id[[i]], falt = d$falt[[i]], fore = d$fore[[i]],
                                            efter = d$efter[[i]]))
}

.andra_flera_api <- function(df, kropp) {
  tryCatch(andra_flera(df, .textlista(kropp$ids), kropp$andringar),
           error = function(e) .http_fel(400, conditionMessage(e)))
}

# ---- Rutterna -----------------------------------------------------------------------------------

# ---- Källfiler för äldre kartor ------------------------------------------------------------------

# Källfiler som katalogen anger relativt till filrot (äldre kartor): unika, med "/".
.relativa_kallfiler <- function(df) {
  rel <- radernas_kallfiler(df)
  rel[!.ar_absolut(rel) & vapply(rel, .sakert_relativ, TRUE, USE.NAMES = FALSE)]
}

# Mapparna som alla relativa källfiler ligger i, från filrot och nedåt (c("Data not in app", "data")),
# eller character(0).
.gemensamma_mappar <- function(rel) {
  if (!length(rel)) return(character(0))
  mappar <- lapply(strsplit(rel, "/", fixed = TRUE), function(d) utils::head(d[nzchar(d)], -1))
  gem <- mappar[[1]]
  for (d in mappar[-1]) {
    n <- min(length(gem), length(d))
    lika <- gem[seq_len(n)] == d[seq_len(n)]
    gem <- gem[seq_len(if (all(lika)) n else which(!lika)[1] - 1)]
    if (!length(gem)) break
  }
  gem
}

# Mappen för källfiler när någon har valt en mapp inuti den: för filer som börjar med
# "Data not in app/data/" blir både ".../Vindkraft lst/Data not in app" och
# ".../Vindkraft lst/Data not in app/data" till ".../Vindkraft lst". Annars `filrot` som den är.
.filrot_for_kallfiler <- function(filrot, gem) {
  if (!nzchar(filrot) || !length(gem) || !dir.exists(filrot) || dir.exists(file.path(filrot, gem[1]))) {
    return(filrot)
  }
  delar <- strsplit(sub("/+$", "", gsub("\\\\", "/", filrot)), "/", fixed = TRUE)[[1]]
  for (j in rev(seq_along(gem))) {
    if (length(delar) <= j || !identical(tolower(utils::tail(delar, j)), tolower(gem[seq_len(j)]))) next
    upp <- paste(utils::head(delar, -j), collapse = "/")
    if (!nzchar(upp) || grepl("^[A-Za-z]:$", upp)) upp <- paste0(upp, "/")
    if (dir.exists(file.path(upp, gem[1]))) return(upp)
  }
  filrot
}

# Äldre kartors källfiler för Inställningar: hur många katalogen anger relativt till filrot, hur många
# av dem som finns där och den första mappen de ligger i ("Data not in app"), eller "".
.api_kallfiler <- function(req, lage, delar) {
  inst <- .inst(lage)
  rel <- .relativa_kallfiler(las_katalog(.katalogfil(inst)))
  gem <- .gemensamma_mappar(rel)
  hittas <- if (length(rel) && .filrot_nas(inst)) {
    sum(vapply(rel, function(r) .kalla_finns(.kallsokvag(inst$filrot, r)), TRUE))
  } else 0L
  list(antal = length(rel), hittas = as.integer(hittas), mapp = if (length(gem)) gem[[1]] else "")
}

# ---- Inställningarna ----------------------------------------------------------------------------

.api_installningar <- function(req, lage, delar) {
  k <- .las_json(req)
  repo <- .text_ur(k$repo)
  filrot <- .text_ur(k$filrot)
  if (is.na(repo)) .http_fel(400, "Ange repomappen.")
  if (is.na(filrot)) filrot <- ""
  # Valdes en mapp inuti källfilernas mapp används mappen som katalogens sökvägar utgår från.
  if (nzchar(filrot)) {
    gem <- tryCatch(.gemensamma_mappar(.relativa_kallfiler(las_katalog(file.path(.utan_citat(repo), "katalog", "katalog.xlsx")))),
                    error = function(e) character(0))
    filrot <- .filrot_for_kallfiler(.utan_citat(filrot), gem)
  }
  data <- .text_ur(k$data)
  if (is.na(data)) .http_fel(400, "Ange en mapp för dataträdet.")
  tryCatch(spara_installningar(repo, filrot, data, fil = lage$installningsfil),
           error = function(e) .http_fel(400, conditionMessage(e)))
  .vid_start(lage)
  .lage_json(lage)
}

# Startar jobbet logga_in, som öppnar GitHubs inloggningsfönster. När GitHub nekade kontot glöms den
# sparade inloggningen först, så att man kan logga in med ett annat konto.
.api_logga_in <- function(req, lage, delar) {
  inst <- .inst(lage)
  if (!is.null(lage$loggar_in)) {
    s <- tryCatch(jobb_lage(lage$loggar_in, .jobbmapp_i(lage)), error = function(e) NULL)
    if (!is.null(s) && identical(s$tillstand, "pagar")) return(list(jobb = lage$loggar_in))
  }
  arg <- list(repo = inst$repo, glom = identical(lage$inloggning, "nekad"))
  lage$loggar_in <- starta_jobb("logga_in", arg, mapp = .jobbmapp_i(lage), andrar = FALSE)
  list(jobb = lage$loggar_in)
}

# Läser resultatet av ett klart logga_in-jobb (eller frågar GitHub på nytt) och svarar med Lage.
.api_kontrollera_github <- function(req, lage, delar) {
  inst <- .inst(lage)
  .natverk_nollstall()
  kan <- NULL
  if (!is.null(lage$loggar_in)) {
    s <- tryCatch(jobb_lage(lage$loggar_in, .jobbmapp_i(lage)), error = function(e) NULL)
    if (!is.null(s) && identical(s$tillstand, "klar") && !is.null(s$resultat)) {
      r <- s$resultat
      kan <- if (isTRUE(r$kan)) TRUE else if (isFALSE(r$kan)) FALSE else NA
      if (!is.null(r$inloggning)) attr(kan, "inloggning") <- r$inloggning
      if (!is.null(r$meddelande)) attr(kan, "meddelande") <- r$meddelande
      if (!is.null(r$konto)) attr(kan, "konto") <- r$konto
    }
    lage$loggar_in <- NULL
  }
  if (is.null(kan)) kan <- tryCatch(git_lage(inst$repo)$kan_pusha, error = function(e) NA)
  .kontrollera_github(lage, inst, kan)
  .lage_json(lage)
}

# Öppnar datorns filfönster för rasterfiler (.tif/.tiff), med en eller flera filer. `start` är en vald fil
# eller mapp att börja i. Svarar med de valda .tif-filernas sökvägar (tom lista om man avbröt) och i
# `ovriga` namnen på andra filer som valdes (de hoppas över).
.api_valj_filer <- function(req, lage, delar) {
  inst <- .inst(lage)
  if (!isTRUE(.mappdialog_finns())) .http_fel(400, "Filfönstret finns bara på Windows och macOS.")
  k <- .las_json(req)
  flera <- isTRUE(as.logical(unlist(k$flera)))
  start <- .text_ur(k$start)
  if (!is.na(start)) {
    start <- gsub("\\\\", "/", start)
    if (!.ar_absolut(start) && nzchar(inst$filrot)) start <- file.path(inst$filrot, start)
    if (!dir.exists(start)) start <- dirname(start)
  }
  if (is.na(start) || !dir.exists(start)) {
    start <- c(lage$filmapp, if (nzchar(inst$filrot)) inst$filrot)
    start <- c(start[dir.exists(start)], NA_character_)[[1]]
  }
  rubrik <- .text_ur(k$rubrik)
  if (is.na(rubrik)) rubrik <- if (flera) "Välj rasterfilerna" else "Välj rasterfilen"
  filer <- tryCatch(valj_filer(start, rubrik, flera),
                    error = function(e) .http_fel(500, paste("Filfönstret gick inte att öppna:", conditionMessage(e))))
  filer <- stringi::stri_trans_nfc(enc2utf8(as.character(filer)))
  tif <- .ar_tif(filer)
  if (length(filer)) lage$filmapp <- dirname(filer[[1]])
  list(filer = I(filer[tif]), ovriga = I(basename(filer[!tif])))
}

# Öppnar datorns mappdialog för ett av fälten i Inställningar. `start` är det som står i rutan; är den
# tom börjar dialogen i mappen bredvid repot (för källfilerna och dataträdet) eller i startfilens repo.
.api_valj_mapp <- function(req, lage, delar) {
  k <- .las_json(req)
  falt <- .text_ur(k$falt)
  if (is.na(falt) || !falt %in% names(.MAPPRUBRIK)) .http_fel(400, "Ange fältet: repo, filrot eller data.")
  if (!isTRUE(.mappdialog_finns())) .http_fel(400, "Mappdialogen finns bara på Windows och macOS. Skriv sökvägen i rutan.")
  start <- .utan_citat(.text_ur(k$start))
  if (is.na(start) || !dir.exists(start)) {
    repo <- .utan_citat(.text_ur(k$repo))
    if (is.na(repo)) repo <- if (is.null(lage$startrepo)) NA_character_ else lage$startrepo
    start <- if (is.na(repo)) NA_character_ else if (falt == "repo") repo else dirname(repo)
  }
  sokvag <- tryCatch(valj_mapp(start, .MAPPRUBRIK[[falt]]),
                     error = function(e) .http_fel(500, paste("Mappdialogen gick inte att öppna:", conditionMessage(e))))
  list(sokvag = if (is.na(sokvag)) NULL else sokvag)
}

# Svaret har också `jobb`: jobbet hasha när det har startats eller pågår (annars null). Gränssnittet
# läser listan igen när det är klart.
.api_kartor <- function(req, lage, delar) {
  inst <- .inst(lage)
  df <- las_katalog(.katalogfil(inst))
  st <- .kartstatus(lage, inst, df)
  list(kartor = lapply(seq_len(nrow(df)), function(i) .kartrad(df, i, st$status$status[[i]], st$status$fel[[i]], st$lokalt)),
       jobb = st$jobb)
}

.api_karta <- function(req, lage, delar) {
  inst <- .inst(lage)
  df <- las_katalog(.katalogfil(inst))
  i <- which(!is.na(df$id) & df$id == delar[[1]])[1]
  if (is.na(i)) .http_fel(404, sprintf("Hittar inte kartan %s.", delar[[1]]))
  st <- .kartstatus(lage, inst, df[i, , drop = FALSE])
  c(.kartrad(df, i, st$status$status[[1]], st$status$fel[[1]], st$lokalt), list(publicerad = st$lokalt[[df$id[[i]]]]))
}

# Svaret är KartRad och `meddelanden`: varningar från sparandet, till exempel att katalog.csv inte
# kunde skrivas (Excelfilen är ändå sparad).
.api_spara_karta <- function(req, lage, delar) {
  inst <- .inst(lage)
  .inte_under_borja_om(lage)
  k <- .las_json(req)
  rad <- .kontrollera_kallfiler(inst, .rad_in(k$rad))
  if (!is.na(rad$cellfel)) .http_fel(400, rad$cellfel)
  if (is.na(rad$id)) .http_fel(400, "Kartan behöver ett id.")
  grund <- if (is.null(k$grund)) NULL else .rad_in(k$grund)
  forvantat <- if (is.null(grund)) rad$id else grund$id
  if (!identical(stringi::stri_trans_nfc(delar[[1]]), forvantat)) {
    .http_fel(400, sprintf("Adressen gäller %s, men raden är %s.", delar[[1]], forvantat))
  }
  # Id:t är en publicerad kartas adress: det byts aldrig (publicera() skulle göra en ny karta).
  if (!is.null(grund) && !identical(grund$id, rad$id) && nzchar(inst$data) &&
      grund$id %in% names(.las_kartor(mal_lokal(inst$data)))) {
    .http_fel(400, "Id:t går inte att ändra för en publicerad karta.")
  }
  sparat <- .med_varningar(function() spara_rader(.katalogfil(inst), rad, list(grund)))
  c(.kartrader(lage, inst, rad$id)[[1]], list(meddelanden = I(sparat$varningar)))
}

.api_kontrollera <- function(req, lage, delar) {
  inst <- .inst(lage)
  rad <- .kontrollera_kallfiler(inst, .rad_in(.las_json(req)$rad))
  list(fel = I(validera_rad(rad, inst$filrot, saknas_ok = .samma_publicerade_filer(inst, rad))))
}

# Sant när raden är en publicerad karta och har samma källfiler som i katalogen: då behövs inte
# originalen (webbplatsen använder de publicerade filerna). En nyvald fil måste däremot finnas.
.samma_publicerade_filer <- function(inst, rad) {
  id <- rad$id[[1]]
  if (!nzchar(inst$data) || is.na(id) || !id %in% names(.las_kartor(mal_lokal(inst$data)))) return(FALSE)
  df <- las_katalog(.katalogfil(inst))
  i <- match(id, df$id)
  if (is.na(i)) return(FALSE)
  nfc <- function(x) if (is.na(x)) NA_character_ else stringi::stri_trans_nfc(gsub("\\\\", "/", x))
  all(vapply(c("fil_klassad", "fil_kontinuerlig", "lager"), function(k) identical(nfc(df[[k]][[i]]), nfc(rad[[k]][[1]])), TRUE))
}

.api_filer <- function(req, lage, delar) {
  inst <- .inst(lage)
  if (!nzchar(inst$filrot)) .http_fel(400, "Ingen mapp för källfiler är vald. Välj den under Inställningar.")
  if (!.filrot_nas(inst)) .http_fel(400, sprintf("Den gemensamma disken (%s) går inte att nå.", inst$filrot))
  rot <- normalizePath(inst$filrot, winslash = "/")
  rel <- .fraga(req, "mapp")
  mapp <- rot
  if (!is.na(rel)) {
    .inom_filrot(rot, rel)
    mapp <- .hitta_fil(rot, gsub("\\\\", "/", rel))
    if (!dir.exists(mapp)) .http_fel(404, "Hittar inte mappen.")
    mapp <- normalizePath(mapp, winslash = "/")
    if (!.ar_inom(rot, mapp)) .http_fel(400, "Sökvägen ligger utanför filmappen (filrot).")
  }
  # Namnen skickas som UTF-8 i NFC; .hitta_fil() hittar dem igen på en disk med NFD-namn.
  namn <- list.files(mapp)
  ar_mapp <- dir.exists(file.path(mapp, namn))
  nfc <- function(x) stringi::stri_trans_nfc(enc2utf8(x))
  filer <- namn[!ar_mapp & grepl("\\.tiff?$", namn, ignore.case = TRUE)]
  filer <- filer[stringi::stri_order(nfc(filer), locale = "sv")]
  list(mappar = I(stringi::stri_sort(nfc(namn[ar_mapp]), locale = "sv")),
       filer = lapply(filer, function(f) list(namn = nfc(f), bytes = as.numeric(file.size(file.path(mapp, f))))))
}

.api_filfakta <- function(req, lage, delar) {
  inst <- .inst(lage)
  fil <- .text_ur(.las_json(req)$fil)
  if (is.na(fil)) .http_fel(400, "Ange en fil.")
  # En fil som saknas ger en fel-rad i faktarutan, inte ett fel i anropet.
  abs <- .las_kallfil(inst, fil)
  if (is.na(abs)) abs <- if (.ar_absolut(fil) || !nzchar(inst$filrot)) gsub("\\\\", "/", fil) else .inom_filrot(inst$filrot, fil)
  list(jobb = starta_jobb("filfakta", list(fil = abs, cachemapp = lage$cachemapp), mapp = .jobbmapp_i(lage)))
}

.api_forhandsvisning <- function(req, lage, delar) {
  inst <- .inst(lage)
  k <- .las_json(req)
  fil <- .text_ur(k$fil)
  roll <- .text_ur(k$roll)
  if (!roll %in% c("klassad", "kontinuerlig")) .http_fel(400, "roll måste vara klassad eller kontinuerlig.")
  klasser <- .text_ur(k$klasser)
  ofargade <- .text_ur(k$ofargadeKlasser)
  if (!is.na(klasser)) {
    tryCatch(tolka_klasser(klasser, ofargade), error = function(e) .http_fel(400, conditionMessage(e)))
  }
  skala <- .text_ur(k$skalaKalla)
  if (!is.na(skala) && !skala %in% c("1", "1000")) .http_fel(400, "skalaKalla måste vara 1 eller 1000.")
  if (is.na(fil)) .http_fel(400, "Ange en fil.")
  abs <- .las_kallfil(inst, fil)
  if (is.na(abs)) .http_fel(404, sprintf("Hittar inte filen %s.", fil))
  arg <- list(fil = abs, roll = roll, klasser = klasser, ofargadeKlasser = ofargade, skalaKalla = skala,
              cachemapp = lage$cachemapp)
  list(jobb = starta_jobb("forhandsvisning", arg, mapp = .jobbmapp_i(lage)))
}

.api_miniatyrer <- function(req, lage, delar) {
  inst <- .inst(lage)
  filer <- .textlista(.las_json(req)$filer)
  abs <- vapply(filer, function(f) {
    a <- tryCatch(.las_kallfil(inst, f), fiskkartor_http = function(e) NA_character_)
    if (is.na(a)) "" else a
  }, "", USE.NAMES = FALSE)
  arg <- list(rel = I(filer), abs = I(abs), cachemapp = lage$cachemapp)
  list(jobb = starta_jobb("miniatyrer", arg, mapp = .jobbmapp_i(lage)))
}

.silhuettnamn <- function(inst) {
  f <- .silhuettfil(inst)
  if (!file.exists(f)) return(character(0))
  names(tryCatch(jsonlite::read_json(f), error = function(e) list()))
}

.api_forslag <- function(req, lage, delar) {
  inst <- .inst(lage)
  filer <- .textlista(.las_json(req)$filer)
  df <- las_katalog(.katalogfil(inst))
  arter <- unique(c(df$art[!is.na(df$art)], .silhuettnamn(inst)))
  alla <- if (.filrot_nas(inst)) stringi::stri_trans_nfc(enc2utf8(lista_tif(inst$filrot))) else character(0)
  absoluta <- filer[vapply(filer, .ar_absolut, TRUE)]
  if (length(absoluta)) alla <- unique(c(alla, stringi::stri_trans_nfc(enc2utf8(.tif_nara(absoluta)))))
  upptagna <- c(radernas_kallfiler(df), filer)
  upptagna <- upptagna[!is.na(upptagna)]
  list(forslag = lapply(filer, function(f) {
    s <- forslag_ur_filnamn(f, arter)
    list(fil = f, titel = s$titel, id = s$id, art = s$art, artKand = isTRUE(s$art_kand),
         livsstadium = s$livsstadium, omrade = s$omrade, ar = s$ar,
         kontinuerlig = I(para_kontinuerlig(f, alla, upptagna, if (.filrot_nas(inst)) inst$filrot else NA_character_,
                                            fria = filer)))
  }))
}

# .tif-filer nära filer valda i filfönstret: i samma mapp och i föräldramappens undermappar (en nivå), så
# att en kontinuerlig fil med samma namn i en grannmapp hittas utan att hela servern genomsöks.
.tif_nara <- function(filer) {
  mappar <- unique(dirname(gsub("\\\\", "/", filer)))
  mappar <- unique(c(mappar, unlist(lapply(unique(dirname(mappar)), function(m) {
    if (dir.exists(m)) list.dirs(m, full.names = TRUE, recursive = FALSE) else character(0)
  }))))
  ut <- unlist(lapply(mappar, function(m) {
    if (dir.exists(m)) list.files(m, pattern = "\\.tiff?$", full.names = TRUE, ignore.case = TRUE) else character(0)
  }))
  gsub("\\\\", "/", ut)
}

.api_excel <- function(req, lage, delar) {
  fil <- .spara_uppladdning(req, "xlsx")
  on.exit(unlink(fil), add = TRUE)
  flikar <- tryCatch(readxl::excel_sheets(fil),
                     error = function(e) .http_fel(400, "Filen går inte att läsa som en Excelfil (.xlsx)."))
  flik <- if ("katalog" %in% flikar) "katalog" else flikar[1]
  # readxl skriver ut ett meddelande när kolumnnamn döps om (tomma eller dubbla); det hör inte hit.
  kolumner <- trimws(names(suppressMessages(readxl::read_excel(fil, sheet = flik, n_max = 0))))
  if (!"fil_klassad" %in% kolumner) .http_fel(400, "Tabellen saknar kolumnen fil_klassad.")
  df <- suppressMessages(las_katalog(fil, flik))
  list(rader = lapply(seq_len(nrow(df)), function(i) .rad_ut(df, i)))
}

.api_sammanfatta <- function(req, lage, delar) {
  inst <- .inst(lage)
  s <- sammanfatta_falt(las_katalog(.katalogfil(inst)), .textlista(.las_json(req)$ids))
  list(falt = lapply(s, function(d) {
    lapply(seq_len(nrow(d)), function(i) list(varde = d$varde[[i]], antal = d$antal[[i]]))
  }))
}

# `meddelanden`: att valda utkast behåller sitt visas (.utkast_kvar_text), annars tom.
.api_flera_forhandsvisa <- function(req, lage, delar) {
  inst <- .inst(lage)
  df <- las_katalog(.katalogfil(inst))
  res <- .andra_flera_api(df, .las_json(req))
  list(andringar = .andringar_json(res$andringar), meddelanden = I(.utkast_kvar_text(df, res$utkast)))
}

# Svaret har också `meddelanden` (att utkast behöll sitt visas, och varningar från sparandet, som
# PUT /api/kartor/:id).
.api_flera_spara <- function(req, lage, delar) {
  inst <- .inst(lage)
  .inte_under_borja_om(lage)
  katalog <- .katalogfil(inst)
  df <- las_katalog(katalog)
  res <- .andra_flera_api(df, .las_json(req))
  varningar <- character(0)
  rader <- which(!is.na(df$id) & df$id %in% res$andringar$id)
  if (length(rader)) {
    grunder <- lapply(rader, function(i) df[i, , drop = FALSE])
    varningar <- .med_varningar(function() spara_rader(katalog, res$df[rader, , drop = FALSE], grunder))$varningar
  }
  list(andringar = .andringar_json(res$andringar), meddelanden = I(c(.utkast_kvar_text(df, res$utkast), varningar)))
}

# Sparar visas = nej och publicerar raderna direkt i serverprocessen: en dold karta läser inga filer.
# Svaret har också `meddelanden` (varningar, och fel från publiceringen av en enskild rad).
.api_dolj <- function(req, lage, delar) {
  inst <- .inst(lage)
  .kraver_data(inst)
  if (.jobb_pagar(.jobbmapp_i(lage))) .upptagen()
  ids <- unique(.textlista(.las_json(req)$ids))
  if (!length(ids)) .http_fel(400, "Välj minst en karta.")
  katalog <- .katalogfil(inst)
  df <- las_katalog(katalog)
  saknas <- setdiff(ids, df$id)
  if (length(saknas)) .http_fel(404, sprintf("Hittar inte kartan %s.", saknas[1]))
  rader <- which(!is.na(df$id) & df$id %in% ids)
  ny <- df[rader, , drop = FALSE]
  ny$visas <- FALSE
  ny$utkast <- FALSE
  medd <- .med_varningar(function() {
    spara_rader(katalog, ny, lapply(rader, function(i) df[i, , drop = FALSE]))
    unlist(lapply(ids, function(id) {
      tryCatch({
        publicera(id, katalog, inst$filrot, mal_lokal(inst$data))
        NULL
      }, error = function(e) conditionMessage(e))
    }))
  })
  list(kartor = .kartrader(lage, inst, ids), meddelanden = I(c(medd$varningar, as.character(medd$varde))))
}

# Tar bort kartor ur katalogen (Excel och CSV). En publicerad karta (i dataträdets katalog.json) tas
# bara bort med `avenPublicerade: true`: då försvinner också dess post i dataträdets
# katalog.json och dess mapp med alla versioner, och den försvinner från webbplatsen när man skickar
# (länkar och citeringar till den slutar fungera). Utan flaggan ger en publicerad karta 409.
# Källfilerna (originalen) rörs aldrig. Excel ändras först, så att en fil som är öppen i Excel stoppar
# innan dataträdet rörs. Svaret är `{ borttagna, meddelanden }`.
.api_ta_bort <- function(req, lage, delar) {
  inst <- .inst(lage)
  .kraver_data(inst)
  .inte_under_borja_om(lage)
  if (.jobb_pagar(.jobbmapp_i(lage))) .upptagen()
  k <- .las_json(req)
  ids <- unique(.textlista(k$ids))
  aven_publicerade <- isTRUE(k$avenPublicerade)
  if (!length(ids)) .http_fel(400, "Välj minst en karta.")
  katalog <- .katalogfil(inst)
  df <- las_katalog(katalog)
  saknas <- setdiff(ids, df$id)
  if (length(saknas)) .http_fel(404, sprintf("Hittar inte kartan %s.", saknas[1]))
  mal <- mal_lokal(inst$data)
  lokalt <- .las_kartor(mal)
  # Publicerad = finns i dataträdets katalog.json. En karta som bara finns kvar på grenen är redan
  # borttagen här (det väntar på Skicka); en ny rad med samma id räknas inte som publicerad.
  publicerade <- intersect(ids, names(lokalt))
  if (length(publicerade) && !aven_publicerade) {
    .http_fel(409, sprintf(paste("Kartan %s är publicerad. Bekräfta att den ska tas bort från webbplatsen,",
                                 "eller dölj den i stället."), publicerade[1]))
  }
  mappar <- vapply(publicerade, function(id) .kartmapp_att_ta_bort(lokalt[[id]]), "")
  rader <- which(!is.na(df$id) & df$id %in% ids)
  ta_bort_rader(katalog, lapply(rader, function(i) df[i, , drop = FALSE]))
  medd <- character(0)
  if (length(mappar)) {
    .skriv_katalog_json(lokalt[setdiff(names(lokalt), names(mappar))], mal)
    for (id in names(mappar)) {
      m <- file.path(inst$data, mappar[[id]])
      unlink(m, recursive = TRUE, force = TRUE)
      if (dir.exists(m)) {
        medd <- c(medd, sprintf("Alla filer för %s gick inte att ta bort ur %s. Är någon fil öppen i ett annat program?",
                                id, mappar[[id]]))
      }
    }
  }
  list(borttagna = I(ids), meddelanden = I(medd))
}

# Kartans mapp i dataträdet (kartor/<projekt>/<id>), ur posten i katalog.json. Stoppar för en sökväg som
# inte har den formen, så att borttagningen aldrig når utanför kartans egen mapp.
.kartmapp_att_ta_bort <- function(post) {
  m <- dirname(as.character(post$metadata %||% "")[1])
  if (!grepl("^kartor/[^/]+/[^/]+$", m) || grepl("(^|/)\\.\\.?(/|$)", m)) {
    .http_fel(500, sprintf("Kartan %s har en oväntad mapp i dataträdet (%s). Inget togs bort.", post$id, m))
  }
  m
}

.api_publicera <- function(req, lage, delar) {
  inst <- .inst(lage)
  .kraver_data(inst)
  ids <- .textlista(.las_json(req)$ids)
  if (!length(ids)) .http_fel(400, "Välj minst en karta.")
  # En karta som är borttagen men inte skickad: dess gamla filer finns kvar på grenen, och nya filer med
  # samma namn skulle stoppa Skicka. Den kan publiceras igen när borttagningen är skickad.
  vantar <- setdiff(intersect(ids, names(.grundposter(inst))), names(.las_kartor(mal_lokal(inst$data))))
  if (length(vantar)) {
    .http_fel(409, sprintf(paste("Kartan %s är borttagen från webbplatsen, men det är inte skickat än.",
                                 "Skicka först; sedan kan du publicera den igen."), vantar[1]))
  }
  arg <- list(ids = I(ids), katalog = .katalogfil(inst), filrot = inst$filrot, data = inst$data)
  list(jobb = .starta_andrande(lage, "publicera", arg))
}

# Svarar också med vad GitHub sa om inloggningen ("saknas", "nekad" eller null), så att dialogen kan
# visa knappen för att logga in. Ett problem med inloggningen sparas i läget, så att knappen vet om
# den sparade inloggningen ska glömmas.
.api_vad_skickas <- function(req, lage, delar) {
  inst <- .inst(lage)
  s <- vad_skickas(inst)
  inloggning <- attr(s$kan_pusha, "inloggning")
  if (!is.null(inloggning)) .kontrollera_github(lage, inst, s$kan_pusha)
  list(kartor = unname(s$kartor), borttagna = unname(s$borttagna), katalog = isTRUE(s$katalog), silhuetter = I(as.character(s$silhuetter)),
       hinder = I(as.character(s$hinder)), inloggning = inloggning)
}

.api_skicka <- function(req, lage, delar) {
  list(jobb = .starta_andrande(lage, "skicka", list(inst = .inst(lage))))
}

# Börja om hämtar main och hela dataträdet, så det körs som jobbet borja_om. Svaret är `{ jobb }`
# och jobbets resultat `{ fil }` (Excelfilen med de egna ändringarna, eller null).
.api_borja_om <- function(req, lage, delar) {
  list(jobb = .starta_andrande(lage, "borja_om", list(inst = .inst(lage))))
}

# Ett jobb-id har exakt den form starta_jobb() ger; allt annat ger 404 innan filsystemet rörs.
.JOBB_ID <- "^[0-9]{8}-[0-9]{6}-[a-z0-9]{6}$"

.jobb_id <- function(lage, id) {
  if (!grepl(.JOBB_ID, id) || !dir.exists(file.path(.jobbmapp_i(lage), id))) .http_fel(404, "Jobbet finns inte.")
  id
}

.api_jobb <- function(req, lage, delar) {
  id <- .jobb_id(lage, delar[[1]])
  tryCatch(jobb_lage(id, .jobbmapp_i(lage)), error = function(e) .http_fel(404, "Jobbet finns inte."))
}

# Jobb som skickar eller hämtar med Git går inte att avbryta: att döda R-processen stoppar inte git,
# som kan gå klart ändå.
.EJ_AVBRYTBARA <- c("skicka", "borja_om", "hamta_data", "logga_in")

.api_avbryt <- function(req, lage, delar) {
  id <- .jobb_id(lage, delar[[1]])
  s <- tryCatch(jobb_lage(id, .jobbmapp_i(lage)), error = function(e) .http_fel(404, "Jobbet finns inte."))
  if (isTRUE(s$typ %in% .EJ_AVBRYTBARA)) {
    .http_fel(409, "Det här jobbet går inte att avbryta eftersom det skickar eller hämtar med Git.")
  }
  avbryt_jobb(id, .jobbmapp_i(lage))
}

.api_arter <- function(req, lage, delar) {
  inst <- .inst(lage)
  df <- las_katalog(.katalogfil(inst))
  nycklar <- .silhuettnamn(inst)
  arter <- unique(df$art[!is.na(df$art)])
  list(arter = lapply(stringi::stri_sort(arter, locale = "sv"), function(a) {
    rader <- !is.na(df$art) & df$art == a
    latin <- df$vetenskapligt_namn[rader & !is.na(df$vetenskapligt_namn)]
    list(namn = a, latin = if (length(latin)) latin[[1]] else NULL, antal = sum(rader),
         silhuett = !is.na(.artnyckel(a, nycklar)))
  }))
}

.api_silhuetter <- function(req, lage, delar) {
  f <- .silhuettfil(.inst(lage))
  list(status = 200L, headers = list("Content-Type" = "application/json; charset=utf-8"),
       body = if (file.exists(f)) readBin(f, "raw", file.size(f)) else charToRaw("{}"))
}

.api_granska_silhuett <- function(req, lage, delar) {
  fil <- .spara_uppladdning(req, c("png", "jpg"))
  on.exit(unlink(c(fil, paste0(fil, ".aux.xml"))), add = TRUE)
  g <- granska_silhuett(fil)
  list(w = g$silhuett$w, h = g$silhuett$h, d = g$silhuett$d, kontroll = g$kontroll)
}

.api_spara_silhuett <- function(req, lage, delar) {
  inst <- .inst(lage)
  .inte_under_borja_om(lage)
  art <- .text_ur(.fraga(req, "art"))
  if (is.na(art)) .http_fel(400, "Ange arten (?art=...).")
  fil <- .spara_uppladdning(req, c("png", "jpg"))
  on.exit(unlink(c(fil, paste0(fil, ".aux.xml"))), add = TRUE)
  s <- tryCatch(spara_silhuett(fil, art, dirname(.silhuettfil(inst))),
                error = function(e) .http_fel(400, conditionMessage(e)))
  list(w = s$w, h = s$h, d = s$d)
}

.rutt <- function(metod, monster, fn) list(metod = metod, monster = monster, fn = fn)

#' Rutterna i tabellen "API:et", i den form skapa_app() använder.
.api_rutter <- function() {
  list(
    .rutt("GET", "^/api/lage$", function(req, lage, delar) .lage_json(lage)),
    .rutt("GET", "^/api/adress$", function(req, lage, delar) list(adress = .adress(lage))),
    .rutt("PUT", "^/api/installningar$", .api_installningar),
    .rutt("GET", "^/api/kallfiler$", .api_kallfiler),
    .rutt("POST", "^/api/valj-mapp$", .api_valj_mapp),
    .rutt("POST", "^/api/valj-filer$", .api_valj_filer),
    .rutt("POST", "^/api/logga-in$", .api_logga_in),
    .rutt("POST", "^/api/kontrollera-github$", .api_kontrollera_github),
    .rutt("GET", "^/api/kartor$", .api_kartor),
    .rutt("GET", "^/api/kartor/([^/]+)$", .api_karta),
    .rutt("PUT", "^/api/kartor/([^/]+)$", .api_spara_karta),
    .rutt("POST", "^/api/kontrollera$", .api_kontrollera),
    .rutt("GET", "^/api/filer$", .api_filer),
    .rutt("POST", "^/api/filfakta$", .api_filfakta),
    .rutt("POST", "^/api/forhandsvisning$", .api_forhandsvisning),
    .rutt("POST", "^/api/miniatyrer$", .api_miniatyrer),
    .rutt("POST", "^/api/forslag$", .api_forslag),
    .rutt("POST", "^/api/excel$", .api_excel),
    .rutt("POST", "^/api/flera/sammanfatta$", .api_sammanfatta),
    .rutt("POST", "^/api/flera/forhandsvisa$", .api_flera_forhandsvisa),
    .rutt("POST", "^/api/flera/spara$", .api_flera_spara),
    .rutt("POST", "^/api/dolj$", .api_dolj),
    .rutt("POST", "^/api/ta-bort$", .api_ta_bort),
    .rutt("POST", "^/api/publicera$", .api_publicera),
    .rutt("GET", "^/api/skicka$", .api_vad_skickas),
    .rutt("POST", "^/api/skicka$", .api_skicka),
    .rutt("POST", "^/api/borja-om$", .api_borja_om),
    .rutt("GET", "^/api/jobb/([^/]+)$", .api_jobb),
    .rutt("POST", "^/api/jobb/([^/]+)/avbryt$", .api_avbryt),
    .rutt("GET", "^/api/arter$", .api_arter),
    .rutt("GET", "^/api/silhuetter$", .api_silhuetter),
    .rutt("POST", "^/api/silhuett$", .api_granska_silhuett),
    .rutt("PUT", "^/api/silhuett$", .api_spara_silhuett)
  )
}
