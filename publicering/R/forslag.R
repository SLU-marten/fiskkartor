# Förslag ur filnamn och parning av klassade och kontinuerliga rasterfiler.

# Gemener och ASCII (å, ä, ö -> a, a, o) för jämförelse av namndelar.
.jamforelsenyckel <- function(x) {
  tolower(stringi::stri_trans_general(stringi::stri_trans_nfc(as.character(x)), "Latin-ASCII"))
}

.livsstadier <- c(lek = "Lek", uppvaxt = "Uppväxt", vuxen = "Vuxen")
.omraden <- c(ostkust = "ostkusten", ostkusten = "ostkusten",
              vastkust = "västkusten", vastkusten = "västkusten")

#' Föreslå metadata ur ett filnamn
#'
#' Returnerar en lista med titel, id, art, art_kand, livsstadium, omrade och ar.
#' Fält som inte går att föreslå är NULL (listan behåller ändå alla sju namnen,
#' så att `$falt` ger NULL och `names()` är fullständig).
forslag_ur_filnamn <- function(fil, arter) {
  namn <- tools::file_path_sans_ext(basename(fil))
  delar <- strsplit(stringi::stri_trans_nfc(namn), "[_[:space:]-]+")[[1]]
  delar <- delar[nzchar(delar)]
  nycklar <- .jamforelsenyckel(delar)

  art <- NULL; art_kand <- FALSE; rest <- seq_along(delar)
  if (length(delar) > 0) {
    # Längsta artnamn först, så att "Svart smörbult" går före ett eventuellt "Svart"
    artdelar <- lapply(arter, function(a) .jamforelsenyckel(strsplit(a, "[[:space:]-]+")[[1]]))
    for (i in order(-lengths(artdelar))) {
      n <- length(artdelar[[i]])
      if (n > 0 && n <= length(nycklar) && identical(nycklar[seq_len(n)], artdelar[[i]])) {
        art <- stringi::stri_trans_nfc(arter[[i]]); art_kand <- TRUE
        rest <- seq_along(delar)[-seq_len(n)]
        break
      }
    }
    if (is.null(art)) {
      art <- paste0(toupper(substring(delar[1], 1, 1)), substring(delar[1], 2))
      rest <- seq_along(delar)[-1]
    }
  }

  rnyckel <- nycklar[rest]
  livsstadium <- NULL
  traff <- which(rnyckel %in% names(.livsstadier))
  if (length(traff) > 0) livsstadium <- unname(.livsstadier[[rnyckel[traff[1]]]])
  omrade <- NULL
  traff <- which(rnyckel %in% names(.omraden))
  if (length(traff) > 0) omrade <- unname(.omraden[[rnyckel[traff[1]]]])
  ar <- NULL
  artal <- suppressWarnings(as.integer(rnyckel[grepl("^[0-9]{4}$", rnyckel)]))
  artal <- artal[!is.na(artal) & artal >= 1900L & artal <= 2100L]
  if (length(artal) > 0) ar <- artal[length(artal)]

  titeldelar <- c(art, if (!is.null(livsstadium)) tolower(livsstadium), omrade)
  titel <- if (length(titeldelar) > 0) paste(titeldelar, collapse = " ") else NULL
  id <- if (is.null(titel)) NULL else skapa_id(paste(c(titel, ar), collapse = " "))

  # list() behåller NULL-poster bara vid skapandet, inte vid tilldelning
  list(titel = titel, id = id, art = art, art_kand = art_kand,
       livsstadium = livsstadium, omrade = omrade, ar = ar)
}

#' Hitta kontinuerliga motsvarigheter till en klassad fil
#'
#' Filer i `alla_filer` (relativa till `filrot` eller hela sökvägar) med samma filnamn (utan skiftläge,
#' NFC) men som är en annan fil, och som inte redan finns i `upptagna`. Med `filrot` jämförs filerna på
#' hela sökvägen, så att en fil som valts i filfönstret (hel sökväg) aldrig paras med sig själv när den
#' också listas relativt till filrot.
para_kontinuerlig <- function(fil_klassad, alla_filer, upptagna = character(), filrot = NA_character_,
                              fria = character()) {
  nfc <- function(x) stringi::stri_trans_nfc(as.character(x))
  namn <- function(x) tolower(basename(nfc(x)))
  nyckel <- function(x) {
    if (!length(x)) return(character(0))
    x <- gsub("\\\\", "/", nfc(x))
    if (is.na(filrot) || !nzchar(filrot)) return(x)
    hel <- ifelse(.ar_absolut(x), x, file.path(gsub("\\\\", "/", filrot), x))
    nfc(gsub("\\\\", "/", normalizePath(hel, winslash = "/", mustWork = FALSE)))
  }
  # Samma namn i en annan mapp, eller samma namn med ett ord för rollen utbytt
  # (abborre_ensemble_binary_d0-6m.tif och abborre_ensemble_wmean_d0-6m.tif). En fil i `fria` (till exempel
  # de andra filerna som väljs i samma omgång) får paras på rollordet även om den är upptagen.
  andra <- nyckel(alla_filer) != nyckel(fil_klassad)
  samma <- namn(alla_filer) == namn(fil_klassad) & andra & !(nyckel(alla_filer) %in% nyckel(upptagna))
  stam <- .rollstam(fil_klassad, .KLASSAD_ORD)
  roll <- if (is.na(stam)) rep(FALSE, length(alla_filer)) else {
    andra & !is.na(stam) & vapply(alla_filer, function(f) identical(.rollstam(f, .KONTINUERLIG_ORD), stam), TRUE) &
      (!(nyckel(alla_filer) %in% nyckel(upptagna)) | nyckel(alla_filer) %in% nyckel(fria)) &
      dirname(nyckel(alla_filer)) == dirname(nyckel(fil_klassad))
  }
  # Samma fil kan finnas både relativt till filrot och som hel sökväg: den skrivs som den valda filen.
  ut <- c(alla_filer[roll], alla_filer[samma])
  ut <- ut[order(.ar_absolut(ut) != .ar_absolut(fil_klassad))]
  ut <- ut[!duplicated(nyckel(ut))]
  # Rollordet först, sedan samma namn i en annan mapp.
  ut[order(!(nyckel(ut) %in% nyckel(alla_filer[roll])))]
}

# Ord i ett filnamn som säger att filen är klassad respektive kontinuerlig.
.KLASSAD_ORD <- c("binary", "binar", "bin", "klassad", "klass", "class", "classified", "classes")
.KONTINUERLIG_ORD <- c("wmean", "mean", "kontinuerlig", "kont", "continuous", "cont", "prob",
                       "probability", "sannolikhet")

# Filnamnet (utan mapp och ändelse, små bokstäver, NFC) med det första ordet ur `ord` utbytt mot "*",
# eller NA när namnet inte har något sådant ord. Orden avgränsas av _, -, . och mellanslag.
.rollstam <- function(fil, ord) {
  n <- tolower(stringi::stri_trans_nfc(sub("\\.tiff?$", "", basename(gsub("\\\\", "/", fil)), ignore.case = TRUE)))
  delar <- strsplit(n, "(?<=[_ .-])|(?=[_ .-])", perl = TRUE)[[1]]
  i <- which(delar %in% ord)
  if (!length(i)) return(NA_character_)
  delar[i[1]] <- "*"
  paste(delar, collapse = "")
}

#' Alla .tif/.tiff under `filrot`, relativa sökvägar med `/`
lista_tif <- function(filrot) {
  list.files(filrot, pattern = "\\.tiff?$", recursive = TRUE, ignore.case = TRUE)
}
