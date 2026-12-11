#' Kolumnerna i katalogtabellen, i fast ordning
KATALOG_KOLUMNER <- c(
  "id", "titel", "projekt", "kalla", "citering", "ar", "kvalitet", "licens", "kontakt",
  "sprak", "doi", "visas", "fil_klassad", "fil_kontinuerlig", "skala_kalla", "klasser",
  "ofargade_klasser", "enhet", "farg", "art", "vetenskapligt_namn", "livsstadium",
  "havsomrade", "omrade", "rodlista", "fiskbarometern", "simblasa", "livsmiljo", "lager"
)

# Städar en textkolumn: hårda mellanslag blir vanliga, citattecken runt hela cellen tas bort
# (Utforskarens "Kopiera som sökväg" ger "C:\\a\\b.tif"), blanksteg trimmas och texten görs NFC.
.text_kolumn <- function(x) {
  x <- gsub("\u00a0", " ", as.character(x), fixed = TRUE)
  x <- trimws(x)
  x <- sub("^[\"\u201c\u201d](.*)[\"\u201c\u201d]$", "\\1", x)
  x <- stringi::stri_trans_nfc(trimws(x))
  x[!is.na(x) & x == ""] <- NA_character_
  x
}

# visas som TRUE/FALSE. Tomt eller okänt värde ger NA och ett cellfel: en karta ska aldrig döljas
# eller visas av misstag. "utkast" är ett eget läge: visas blir NA, utkast TRUE och inget cellfel.
.tolka_visas <- function(x) {
  v <- tolower(x)
  res <- rep(NA, length(v))
  res[v %in% c("ja", "true", "sant")] <- TRUE
  res[v %in% c("nej", "false", "falskt")] <- FALSE
  utkast <- !is.na(v) & v == "utkast"
  fel <- rep(NA_character_, length(v))
  fel[is.na(v)] <- "visas saknas (ja eller nej)"
  okant <- !is.na(v) & is.na(res) & !utkast
  fel[okant] <- sprintf("visas måste vara ja eller nej, inte '%s'", x[okant])
  list(varde = res, utkast = utkast, fel = fel)
}

.lagg_till_fel <- function(fel, nya) {
  ifelse(is.na(nya), fel, ifelse(is.na(fel), nya, paste(fel, nya, sep = "; ")))
}

# Städar katalogens celler (text i KATALOG_KOLUMNER; saknade kolumner blir tomma) till den form
# las_katalog() ger: texten städad, helt tomma rader borttagna, ar som heltal, visas och utkast
# tolkade, filsökvägar med "/" och kolumnen `cellfel` för det som inte gick att tolka. Attributen
# `ratext` (ar och visas som de stod) och `radnummer` (de kvarvarande radernas plats i `df`) följer
# med. Används både för Excelfilen och för rader från gränssnittet, så att en rad som gått fram och
# tillbaka jämförs lika med raden i filen (spara_rader() ger annars 409).
.stada_katalog <- function(df) {
  df <- as.data.frame(df, stringsAsFactors = FALSE)
  for (k in setdiff(KATALOG_KOLUMNER, names(df))) df[[k]] <- NA_character_
  df <- df[, KATALOG_KOLUMNER, drop = FALSE]
  for (k in KATALOG_KOLUMNER) df[[k]] <- .text_kolumn(df[[k]])
  radnummer <- which(!apply(is.na(df), 1, all))
  df <- df[radnummer, , drop = FALSE]
  ratext <- list(ar = df$ar, visas = df$visas)
  cellfel <- rep(NA_character_, nrow(df))
  ar_num <- suppressWarnings(as.numeric(df$ar))
  felar <- !is.na(df$ar) & (is.na(ar_num) | ar_num != round(ar_num))
  cellfel[felar] <- sprintf("ar måste vara ett heltal, inte '%s'", df$ar[felar])
  ar_num[felar] <- NA
  df$ar <- as.integer(round(ar_num))
  visas <- .tolka_visas(df$visas)
  df$visas <- visas$varde
  df$utkast <- visas$utkast
  cellfel <- .lagg_till_fel(cellfel, visas$fel)
  for (k in c("fil_klassad", "fil_kontinuerlig")) df[[k]] <- gsub("\\\\", "/", df[[k]])
  df$cellfel <- cellfel
  rownames(df) <- NULL
  attr(df, "radnummer") <- radnummer
  attr(df, "ratext") <- ratext
  df
}

#' Läs katalogtabellen (Excel) och städa cellerna. Stoppar inte på en trasig cell: kolumnen
#' `cellfel` beskriver felet och validera_rad() rapporterar det för just den raden.
las_katalog <- function(sokvag, flik = "katalog") {
  df <- .stada_katalog(readxl::read_excel(sokvag, sheet = flik, col_types = "text"))
  attr(df, "excelrad") <- attr(df, "radnummer") + 1L
  attr(df, "radnummer") <- NULL
  df
}

#' Skriver en fil via en tillfällig fil i samma mapp och byter sedan namn, så att originalet aldrig
#' blir halvskrivet. `skriv(tmp)` skriver den tillfälliga filen. Misslyckas skrivningen eller
#' namnbytet (oftast för att filen är öppen i Excel) stoppar den med ett svenskt felmeddelande,
#' tar bort den tillfälliga filen och lämnar originalet orört.
.skriv_atomiskt <- function(skriv, sokvag) {
  tmp <- paste0(sokvag, ".tmp-", Sys.getpid())
  on.exit(if (file.exists(tmp)) unlink(tmp), add = TRUE)
  ok <- tryCatch({
    skriv(tmp)
    suppressWarnings(file.rename(tmp, sokvag))
  }, error = function(e) FALSE)
  if (!isTRUE(ok)) {
    stop(sprintf("Kunde inte spara %s. Är filen öppen i Excel? Stäng den och försök igen.",
                 basename(sokvag)), call. = FALSE)
  }
  invisible(sokvag)
}

# Texten i visas-cellen. Ett utkast skrivs som "utkast". Ett värde som inte kunde tolkas skrivs som
# det stod (`ratext`), så att en rad som inte ändras aldrig rörs. Annars stoppar den.
# `orort` markerar rader som inte sparas nu: en tom cell på en sådan rad skrivs tillbaka som den var.
.visas_text <- function(visas, utkast, ratext, id, orort = FALSE) {
  ut <- ifelse(utkast, "utkast", ifelse(is.na(visas), NA_character_, ifelse(visas, "ja", "nej")))
  saknas <- is.na(ut) & is.na(ratext) & !orort
  if (any(saknas)) stop(sprintf("visas saknas för %s", id[saknas][1]), call. = FALSE)
  ifelse(is.na(ut), ratext, ut)
}

.utkast_kolumn <- function(df) {
  if ("utkast" %in% names(df)) df$utkast & !is.na(df$utkast) else rep(FALSE, nrow(df))
}

# Katalogens tabell så som den skrivs till Excel. `ratext` är texten för visas och ar som de stod
# i filen (för rader som inte ändras), eller NULL. `orort` markerar de rader som inte sparas nu.
.katalogtabell <- function(df, ratext = NULL, orort = FALSE) {
  tab <- df[, KATALOG_KOLUMNER, drop = FALSE]
  n <- nrow(tab)
  rv <- if (is.null(ratext)) rep(NA_character_, n) else ratext$visas
  ra <- if (is.null(ratext)) rep(NA_character_, n) else ratext$ar
  tab$visas <- .visas_text(tab$visas, .utkast_kolumn(df), rv, tab$id, orort)
  trasig_ar <- is.na(tab$ar) & !is.na(ra)
  if (any(trasig_ar)) {
    tab$ar <- ifelse(trasig_ar, ra, as.character(tab$ar))
  }
  tab
}

#' Skriv katalogtabellen till Excel (flik "katalog"). Kolumnen `utkast` är frivillig; ett utkast
#' skrivs som visas = utkast.
skriv_katalog <- function(df, sokvag) {
  tab <- .katalogtabell(df)
  .skriv_atomiskt(function(tmp) writexl::write_xlsx(list(katalog = tab), tmp), sokvag)
  invisible(sokvag)
}

# Likhet mellan två katalograder, oberoende av typerna (heltal eller text) i cellerna.
.rad_lika <- function(a, b) {
  text <- function(rad) {
    c(vapply(KATALOG_KOLUMNER, function(k) as.character(rad[[k]][[1]]), ""),
      utkast = as.character(.utkast_kolumn(rad)[[1]]))
  }
  identical(text(a), text(b))
}

#' Sparar rader i katalogen utan att röra de andra. Läser filen på nytt, så att ändringar som gjorts
#' i Excel sedan raderna lästes finns kvar. `grunder` har en post per rad: raden som den lästes, eller
#' NULL för en ny rad. En rad med grund ersätter raden med grundens id; en rad utan grund läggs till.
#' Stoppar med klassen `fiskkartor_konflikt` om raden i filen skiljer sig från sin grund och med
#' `fiskkartor_dubblett` om ett nytt id redan finns på en annan rad.
spara_rader <- function(sokvag, rader, grunder) {
  stopifnot(is.data.frame(rader), length(grunder) == nrow(rader))
  # Filen skrivs om med bara bladet katalog; andra blad skulle försvinna.
  if (length(readxl::excel_sheets(sokvag)) > 1) {
    stop(sprintf("%s har flera blad. Verktyget kan bara spara ett blad; flytta de andra till en egen fil.",
                 basename(sokvag)), call. = FALSE)
  }
  fil <- las_katalog(sokvag)
  ratext <- attr(fil, "ratext")
  fil$utkast <- .utkast_kolumn(fil)
  kol <- c(KATALOG_KOLUMNER, "utkast")
  rader$utkast <- .utkast_kolumn(rader)
  dubblett <- function(id) {
    cond <- structure(class = c("fiskkartor_dubblett", "error", "condition"),
                      list(message = sprintf("Id %s finns redan", id), call = NULL))
    stop(cond)
  }

  nya_id <- rader$id[!is.na(rader$id)]
  if (anyDuplicated(nya_id)) dubblett(nya_id[duplicated(nya_id)][1])

  plats <- rep(NA_integer_, nrow(rader))
  for (i in seq_len(nrow(rader))) {
    grund <- grunder[[i]]
    id <- rader$id[[i]]
    if (is.null(grund)) {
      if (!is.na(id) && id %in% fil$id) dubblett(id)
      next
    }
    p <- which(!is.na(fil$id) & fil$id == grund$id[[1]])
    if (length(p) == 0 || !.rad_lika(fil[p[1], , drop = FALSE], grund)) {
      stop(structure(class = c("fiskkartor_konflikt", "error", "condition"),
                     list(message = sprintf("Raden %s har ändrats i Excel sedan du öppnade den. Läs in den på nytt.",
                                            grund$id[[1]]), call = NULL)))
    }
    plats[i] <- p[1]
    if (!is.na(id) && id %in% fil$id[-p[1]]) dubblett(id)
  }

  ny_fil <- fil[, kol, drop = FALSE]
  ra_visas <- ratext$visas
  ra_ar <- ratext$ar
  orort <- rep(TRUE, nrow(ny_fil))
  for (i in seq_len(nrow(rader))) {
    rad <- rader[i, kol, drop = FALSE]
    if (is.na(plats[i])) {
      ny_fil <- rbind(ny_fil, rad)
      ra_visas <- c(ra_visas, NA_character_)
      ra_ar <- c(ra_ar, NA_character_)
      orort <- c(orort, FALSE)
    } else {
      ny_fil[plats[i], ] <- rad
      ra_visas[plats[i]] <- NA_character_
      ra_ar[plats[i]] <- NA_character_
      orort[plats[i]] <- FALSE
    }
  }
  tab <- .katalogtabell(ny_fil, list(visas = ra_visas, ar = ra_ar), orort)
  .skriv_atomiskt(function(tmp) writexl::write_xlsx(list(katalog = tab), tmp), sokvag)
  exportera_csv(sokvag)
  invisible(sokvag)
}

#' Tar bort rader ur katalogen utan att röra de andra. Läser filen på nytt, som spara_rader(). `grunder`
#' är raderna som de lästes (en data.frame-rad per post); stoppar med klassen `fiskkartor_konflikt` om
#' en rad saknas i filen eller har ändrats sedan dess.
ta_bort_rader <- function(sokvag, grunder) {
  if (length(readxl::excel_sheets(sokvag)) > 1) {
    stop(sprintf("%s har flera blad. Verktyget kan bara spara ett blad; flytta de andra till en egen fil.",
                 basename(sokvag)), call. = FALSE)
  }
  fil <- las_katalog(sokvag)
  ratext <- attr(fil, "ratext")
  fil$utkast <- .utkast_kolumn(fil)
  bort <- vapply(grunder, function(grund) {
    p <- which(!is.na(fil$id) & fil$id == grund$id[[1]])
    if (length(p) == 0 || !.rad_lika(fil[p[1], , drop = FALSE], grund)) {
      stop(structure(class = c("fiskkartor_konflikt", "error", "condition"),
                     list(message = sprintf("Raden %s har ändrats i Excel sedan du öppnade den. Läs in den på nytt.",
                                            grund$id[[1]]), call = NULL)))
    }
    p[1]
  }, 1L)
  behall <- setdiff(seq_len(nrow(fil)), bort)
  ny_fil <- fil[behall, c(KATALOG_KOLUMNER, "utkast"), drop = FALSE]
  tab <- .katalogtabell(ny_fil, list(visas = ratext$visas[behall], ar = ratext$ar[behall]), TRUE)
  .skriv_atomiskt(function(tmp) writexl::write_xlsx(list(katalog = tab), tmp), sokvag)
  exportera_csv(sokvag)
  invisible(sokvag)
}

.csv_falt <- function(x) {
  x <- ifelse(is.na(x), "", as.character(x))
  behov <- grepl("[;\"\n\r]", x)
  x[behov] <- paste0("\"", gsub("\"", "\"\"", x[behov]), "\"")
  x
}

#' Exportera katalogen som CSV (UTF-8 med BOM, semikolon) bredvid Excelfilen
exportera_csv <- function(sokvag_xlsx) {
  df <- las_katalog(sokvag_xlsx)
  ratext <- attr(df, "ratext")
  # Ogiltiga värden skrivs som de stod, så att CSV:n visar samma sak som Excelfilen.
  df$visas <- ifelse(df$utkast, "utkast", ifelse(is.na(df$visas), ratext$visas, ifelse(df$visas, "ja", "nej")))
  df$ar <- ifelse(is.na(df$ar), ratext$ar, as.character(df$ar))
  df <- df[, KATALOG_KOLUMNER, drop = FALSE]
  rader <- c(paste(names(df), collapse = ";"),
             do.call(paste, c(lapply(df, .csv_falt), sep = ";")))
  sokvag <- file.path(dirname(sokvag_xlsx), "katalog.csv")
  # CSV:n är en kopia för att se ändringar i git. Går den inte att skriva (oftast för att den är
  # öppen i Excel) ska publiceringen ändå gå vidare, med en varning.
  skriv <- function(tmp) {
    con <- file(tmp, open = "wb")
    on.exit(close(con))
    writeBin(as.raw(c(0xEF, 0xBB, 0xBF)), con)
    writeBin(charToRaw(enc2utf8(paste0(paste(rader, collapse = "\n"), "\n"))), con)
  }
  tryCatch({
    .skriv_atomiskt(skriv, sokvag)
    sokvag
  }, error = function(e) {
    warning(conditionMessage(e), call. = FALSE)
    invisible(NA_character_)
  })
}
