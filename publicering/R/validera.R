#' Klasser som används när kolumnen klasser är tom
STANDARDKLASSER <- "5=Viktigt;10=Mycket viktigt"

#' Kolumner som måste vara ifyllda för en karta som publiceras
KRAVDA_KOLUMNER <- c("id", "titel", "projekt", "kalla", "citering", "ar", "licens",
                     "kontakt", "sprak", "farg")

.tom <- function(x) length(x) == 0 || is.na(x) || !nzchar(trimws(x))

# Sökvägen till en källfil. Katalogen lagrar namn i NFC, men filer som kommit från macOS kan ha
# NFD-namn på disken. Hittas inte sökvägen direkt jämförs varje del med NFC-normaliserade namn.
# Ger den naiva sökvägen när filen inte finns, så att felmeddelandet visar vad katalogen säger.
.hitta_fil <- function(filrot, rel) {
  naiv <- file.path(filrot, rel)
  if (file.exists(naiv)) return(naiv)
  aktuell <- filrot
  for (del in Filter(nzchar, strsplit(rel, "/", fixed = TRUE)[[1]])) {
    kandidat <- file.path(aktuell, del)
    if (file.exists(kandidat)) {
      aktuell <- kandidat
      next
    }
    namn <- list.files(aktuell, all.files = TRUE, no.. = TRUE)
    traff <- namn[stringi::stri_trans_nfc(namn) == stringi::stri_trans_nfc(del)]
    if (length(traff) != 1) return(naiv)
    aktuell <- file.path(aktuell, traff)
  }
  aktuell
}

# Källfilernas sökvägar i katalogen är antingen absoluta (valda i datorns filfönster, var som helst:
# C:/..., //server/..., /Users/...) eller relativa till filrot (äldre kartor). Ingen del får vara "..".
.ar_absolut <- function(f) grepl("^(/|[A-Za-z]:/)", gsub("\\\\", "/", f))

# Sant när en källfils sökväg (ur katalogen eller gränssnittet) är giltig: ingen del är "..". Bara
# texten prövas; inget läses.
.sakert_relativ <- function(rel) {
  rel <- gsub("\\\\", "/", rel)
  !any(strsplit(rel, "/", fixed = TRUE)[[1]] == "..")
}

.utanfor_filrot_text <- function(kolumn, rel) {
  sprintf("%s: sökvägen %s får inte innehålla '..'. Välj filen i filfönstret i stället.", kolumn, rel)
}

# Sant för en sökväg till en .tif- eller .tiff-fil (utan hänsyn till skiftläge).
.ar_tif <- function(f) grepl("\\.tiff?$", f, ignore.case = TRUE)

.inte_tif_text <- function(kolumn, f) sprintf("%s: %s är inte en .tif- eller .tiff-fil", kolumn, f)

#' Var en källfil ligger: en absolut sökväg används som den är, en relativ läggs under `filrot`. Hittar
#' också filer vars namn på disken har en annan Unicode-form (NFD från macOS). NA när en relativ sökväg
#' inte har någon filrot att utgå från. Ger annars den naiva sökvägen när filen inte finns.
.kallsokvag <- function(filrot, f) {
  if (length(f) != 1 || is.na(f) || !nzchar(f)) return(NA_character_)
  f <- gsub("\\\\", "/", f)
  if (.ar_absolut(f)) {
    if (file.exists(f)) return(f)
    rot <- regmatches(f, regexpr("^(//[^/]+/[^/]+/|[A-Za-z]:/|/)", f))
    if (!length(rot)) return(f)
    if (rot == "/") return(sub("^//+", "/", .hitta_fil("/", substring(f, 2))))
    return(.hitta_fil(sub("/$", "", rot), substring(f, nchar(rot) + 1)))
  }
  if (is.null(filrot) || length(filrot) != 1 || is.na(filrot) || !nzchar(filrot)) return(NA_character_)
  .hitta_fil(filrot, f)
}

# Sant när källfilen finns (och är en fil).
.kalla_finns <- function(sokvag) !is.na(sokvag) && file.exists(sokvag) && !dir.exists(sokvag)

#' Tolkar klasstexten "5=Viktigt;10=Mycket viktigt" till en tabell, sorterad efter värde.
#' `ofargade` är en lista med värden (";" eller ",") som visas utan färg.
tolka_klasser <- function(text, ofargade = NA_character_) {
  if (.tom(text)) text <- STANDARDKLASSER
  delar <- trimws(strsplit(text, ";", fixed = TRUE)[[1]])
  delar <- delar[nzchar(delar)]
  m <- regmatches(delar, regexec("^([0-9]+)\\s*=\\s*(.*\\S)\\s*$", delar))
  if (length(delar) == 0 || any(lengths(m) != 3)) {
    stop(sprintf("Kan inte tolka klasserna '%s'. Skriv dem som %s.", text, STANDARDKLASSER),
         call. = FALSE)
  }
  varde <- as.integer(vapply(m, `[`, "", 2))
  namn <- vapply(m, `[`, "", 3)
  if (any(varde > 254)) {
    stop(sprintf("Klassvärden måste ligga mellan 0 och 254 ('%s').", text), call. = FALSE)
  }
  if (anyDuplicated(varde)) {
    stop(sprintf("Ett klassvärde förekommer flera gånger i '%s'.", text), call. = FALSE)
  }
  ofarg <- integer(0)
  if (!.tom(ofargade)) {
    ofarg <- suppressWarnings(as.integer(trimws(strsplit(ofargade, "[;,]")[[1]])))
    if (anyNA(ofarg) || !all(ofarg %in% varde)) {
      stop(sprintf("ofargade_klasser ('%s') måste vara värden som finns bland klasserna ('%s').",
                   ofargade, text), call. = FALSE)
    }
  }
  ordning <- order(varde)
  data.frame(varde = varde[ordning], namn = namn[ordning], farg = !varde[ordning] %in% ofarg,
             stringsAsFactors = FALSE)
}

#' Kontrollerar en katalograd (en rad från `las_katalog()`).
#' Ger svenska felmeddelanden, eller `character(0)` när raden är i ordning.
#' Dolda rader utan filer kontrolleras inte, de publiceras aldrig.
#' Med `saknas_ok` (en publicerad karta) är en källfil som inte hittas inget fel: webbplatsen använder
#' de publicerade kopiorna, och originalet behövs bara för en ny version.
validera_rad <- function(rad, filrot, saknas_ok = FALSE) {
  stopifnot(is.data.frame(rad), nrow(rad) == 1)
  v <- function(k) rad[[k]][[1]]
  cellfel <- if ("cellfel" %in% names(rad)) v("cellfel") else NA_character_
  ny_form <- "lager" %in% names(rad) && !.tom(v("lager"))
  har_filer <- !.tom(v("fil_klassad")) || !.tom(v("fil_kontinuerlig")) || ny_form
  if (isFALSE(v("visas")) && !har_filer && is.na(cellfel)) return(character(0))

  fel <- if (is.na(cellfel)) character(0) else strsplit(cellfel, "; ", fixed = TRUE)[[1]]
  for (k in KRAVDA_KOLUMNER) {
    if (.tom(as.character(v(k)))) fel <- c(fel, sprintf("%s saknas", k))
  }
  id <- v("id")
  if (!.tom(id) && !grepl("^[a-z0-9]+(-[a-z0-9]+)*$", id)) {
    fel <- c(fel, sprintf(
      "id får bara innehålla små bokstäver a–z, siffror och enkla bindestreck, inte '%s' (förslag: %s)",
      id, skapa_id(id)))
  }
  ar <- v("ar")
  if (!is.na(ar) && (ar < 1900 || ar > 2100)) fel <- c(fel, sprintf("ar måste ligga mellan 1900 och 2100, inte %s", ar))
  sprak <- v("sprak")
  if (!.tom(sprak) && !sprak %in% c("sv", "en")) fel <- c(fel, sprintf("sprak måste vara sv eller en, inte '%s'", sprak))
  filfel <- function(k, f) {
    if (.tom(f)) return(character(0))
    if (!.sakert_relativ(f)) return(.utanfor_filrot_text(k, f))
    if (!.ar_tif(f)) return(.inte_tif_text(k, f))
    if (isTRUE(saknas_ok)) return(character(0))
    sokvag <- .kallsokvag(filrot, f)
    if (!.kalla_finns(sokvag)) return(sprintf("%s: hittar inte filen %s", k, if (is.na(sokvag)) f else sokvag))
    character(0)
  }
  if (ny_form) {
    # Kartan har sina lager i kolumnen lager (se lager.R).
    fel <- c(fel, .lagerfel(rad, filfel))
  } else {
    skala <- v("skala_kalla")
    if (!.tom(skala) && !trimws(skala) %in% c("1", "1000")) {
      fel <- c(fel, sprintf("skala_kalla måste vara 1 eller 1000, inte '%s'", skala))
    }
    # En kontinuerlig karta (till exempel en modells sannolikhet) behöver ingen klassad fil.
    if (.tom(v("fil_klassad")) && .tom(v("fil_kontinuerlig"))) fel <- c(fel, "fil_klassad saknas")
    for (k in c("fil_klassad", "fil_kontinuerlig")) fel <- c(fel, filfel(k, v(k)))
    klasser <- tryCatch(tolka_klasser(v("klasser"), v("ofargade_klasser")),
                        error = function(e) conditionMessage(e))
    if (is.character(klasser)) fel <- c(fel, klasser)
  }

  if (length(fel) == 0) return(character(0))
  paste0(if (.tom(id)) "(rad utan id)" else id, ": ", fel)
}
