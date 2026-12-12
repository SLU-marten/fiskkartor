# Kartans lager: en karta (en modell) kan ha flera raster, till exempel binär, tre klasser, sannolikhet
# och osäkerhet. Lagren står som JSON i katalogens kolumn `lager`, en lista med ett objekt per lager i den
# ordning de visas (det första visas först):
#
#   [{"id":"binar","namn":"Binär","namn_en":"Binary","typ":"klassad","fil":"D:/.../abborre_binary.tif",
#     "klasser":"0=Ej viktigt område;1=Viktigt område","ofargade_klasser":"0"},
#    {"id":"sannolikhet","namn":"Sannolikhet","namn_en":"Probability","typ":"kontinuerlig",
#     "fil":"D:/.../abborre_wmean.tif","enhet":"sannolikhet","palett":"hav"},
#    {"id":"osakerhet","namn":"Osäkerhet","namn_en":"Uncertainty","typ":"kontinuerlig",
#     "fil":"D:/.../abborre_sd.tif","enhet":"standardavvikelse","palett":"lila"}]
#
# Ett kontinuerligt lager med enheten "sannolikhet" (standard) har värden 0–1 eller 0–1000. Med en annan
# enhet kan värdena vara vad som helst; de publiceras som de är (float32) och färgas mellan min och max.
#
# En rad utan `lager` har lagren i de äldre kolumnerna: fil_klassad (lagret "klassad") och
# fil_kontinuerlig (lagret "kontinuerlig"). Båda formerna går att publicera.

#' Fälten i ett lager, i den ordning de skrivs.
LAGER_FALT <- c("id", "namn", "namn_en", "typ", "fil", "klasser", "ofargade_klasser", "enhet",
                "skala_kalla", "palett")

#' Färgskalorna som ett lager kan ha (samma som webbplatsens PALETTER i webb/src/karta/stil.ts). Hav är
#' standard.
LAGER_PALETTER <- c("hav", "skog", "varme", "lila", "gra", "viridis")

#' En egen färgskala, som användaren väljer färg för färg i redigeringsverktyget: färgerna som #rrggbb
#' med komma emellan, till exempel "#fde725,#21918c,#440154" (EGEN_SKALA i webb/src/karta/stil.ts). Ett
#' klassat lager har en färg per färgad klass i värdeordning, ett kontinuerligt går genom färgerna.
EGEN_FARGSKALA <- "^#[0-9a-f]{6}(,#[0-9a-f]{6})*$"

# En egen färgskala utan mellanslag och med gemener (som den skrivs i katalog.json), annars texten som den är.
.normalisera_palett <- function(p) {
  if (length(p) != 1 || is.na(p)) return(p)
  t <- tolower(gsub("[[:space:]]+", "", p))
  if (grepl(EGEN_FARGSKALA, t)) t else p
}

# Om p är ett av palettnamnen eller en egen färgskala.
.giltig_palett <- function(p) p %in% LAGER_PALETTER || grepl(EGEN_FARGSKALA, .normalisera_palett(p))

# Kolumnerna som beskriver lager i en rad utan `lager`. De ska vara tomma när `lager` är ifylld.
.GAMLA_LAGERKOLUMNER <- c("fil_klassad", "fil_kontinuerlig", "skala_kalla", "klasser", "ofargade_klasser", "enhet")

# Ett lagerfält som text, eller NA.
.lagertext <- function(x) {
  if (is.null(x) || !length(x)) return(NA_character_)
  x <- as.character(unlist(x)[[1]])
  if (is.na(x)) return(NA_character_)
  x <- stringi::stri_trans_nfc(trimws(gsub("\u00a0", " ", x, fixed = TRUE)))
  if (nzchar(x)) x else NA_character_
}

#' Tolkar kolumnen `lager` till en data.frame med en rad per lager (kolumnerna LAGER_FALT, text eller NA),
#' eller NULL när cellen är tom. Stoppar med ett svenskt felmeddelande när texten inte är en lista med
#' lager. Innehållet (filer, klasser, id) kontrolleras av .lagerfel().
tolka_lager <- function(text) {
  if (length(text) != 1 || is.na(text) || !nzchar(trimws(text))) return(NULL)
  lista <- tryCatch(jsonlite::fromJSON(text, simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(lista) || !is.null(names(lista)) || !all(vapply(lista, is.list, TRUE))) {
    stop("lager går inte att tolka. Kolumnen ska vara en lista med lager (JSON), som verktyget skriver.",
         call. = FALSE)
  }
  if (!length(lista)) return(NULL)
  rader <- lapply(lista, function(l) {
    v <- lapply(LAGER_FALT, function(f) .lagertext(l[[f]]))
    as.data.frame(stats::setNames(v, LAGER_FALT), stringsAsFactors = FALSE)
  })
  df <- do.call(rbind, rader)
  df$typ <- tolower(df$typ)
  df$fil <- gsub("\\\\", "/", df$fil)
  rownames(df) <- NULL
  df
}

#' Skriver lagren (en data.frame som tolka_lager() ger) som text för kolumnen `lager`. Tomma fält
#' utelämnas, så att texten blir kort och stabil.
lager_text <- function(lager) {
  if (is.null(lager) || !nrow(lager)) return(NA_character_)
  poster <- lapply(seq_len(nrow(lager)), function(i) {
    p <- lapply(LAGER_FALT, function(f) if (f %in% names(lager)) .lagertext(lager[[f]][[i]]) else NA_character_)
    names(p) <- LAGER_FALT
    p[!is.na(unlist(p))]
  })
  as.character(jsonlite::toJSON(poster, auto_unbox = TRUE))
}

#' Kartans lager: ur kolumnen `lager` när den är ifylld, annars ur de äldre kolumnerna (lagren
#' "klassad" och "kontinuerlig"). Ger en data.frame med kolumnerna LAGER_FALT och `ny_form` (attribut):
#' TRUE när lagren kommer från kolumnen `lager`. En tolkningsfel ger en tom tabell med attributet `fel`.
radens_lager <- function(rad) {
  v <- function(k) if (k %in% names(rad)) rad[[k]][[1]] else NA_character_
  tom <- as.data.frame(stats::setNames(rep(list(character(0)), length(LAGER_FALT)), LAGER_FALT),
                       stringsAsFactors = FALSE)
  text <- v("lager")
  if (!.tom(text)) {
    df <- tryCatch(tolka_lager(text), error = function(e) structure(tom, fel = conditionMessage(e)))
    if (is.null(df)) df <- tom
    attr(df, "ny_form") <- TRUE
    return(df)
  }
  rader <- list()
  if (!.tom(v("fil_klassad"))) {
    rader[[length(rader) + 1]] <- list(id = "klassad", namn = "Klassad", namn_en = "Classified", typ = "klassad",
                                       fil = v("fil_klassad"), klasser = v("klasser"),
                                       ofargade_klasser = v("ofargade_klasser"), enhet = NA_character_,
                                       skala_kalla = NA_character_, palett = NA_character_)
  }
  if (!.tom(v("fil_kontinuerlig"))) {
    rader[[length(rader) + 1]] <- list(id = "kontinuerlig", namn = "Kontinuerlig", namn_en = "Continuous",
                                       typ = "kontinuerlig", fil = v("fil_kontinuerlig"), klasser = NA_character_,
                                       ofargade_klasser = NA_character_, enhet = v("enhet"),
                                       skala_kalla = v("skala_kalla"), palett = NA_character_)
  }
  df <- if (length(rader)) do.call(rbind, lapply(rader, as.data.frame, stringsAsFactors = FALSE)) else tom
  for (k in LAGER_FALT) df[[k]] <- as.character(df[[k]])
  attr(df, "ny_form") <- FALSE
  df
}

#' Alla källfiler i raderna (de äldre kolumnerna och lagren), med "/" och utan tomma.
radernas_kallfiler <- function(df) {
  ut <- c(df$fil_klassad, df$fil_kontinuerlig)
  if ("lager" %in% names(df)) {
    for (t in df$lager[!is.na(df$lager)]) {
      l <- tryCatch(tolka_lager(t), error = function(e) NULL)
      if (!is.null(l)) ut <- c(ut, l$fil)
    }
  }
  ut <- gsub("\\\\", "/", ut)
  unique(ut[!is.na(ut) & nzchar(ut)])
}

# Felen i en rads lager (kolumnen `lager`), som svenska texter. `kontrollera_fil(falt, f)` ger felen för en
# källfil (samma regler som för fil_klassad), så att filerna kontrolleras på ett ställe.
.lagerfel <- function(rad, kontrollera_fil) {
  l <- radens_lager(rad)
  if (!is.null(attr(l, "fel"))) return(attr(l, "fel"))
  fel <- character(0)
  gamla <- .GAMLA_LAGERKOLUMNER[vapply(.GAMLA_LAGERKOLUMNER, function(k) !.tom(rad[[k]][[1]]), TRUE)]
  if (length(gamla)) {
    fel <- c(fel, sprintf("%s ska vara tom när kartan har lager (kolumnen lager)", paste(gamla, collapse = ", ")))
  }
  if (!nrow(l)) return(c(fel, "lager är tom: kartan behöver minst ett lager"))
  for (i in seq_len(nrow(l))) {
    namn <- if (is.na(l$namn[i])) sprintf("lager %d", i) else sprintf("lagret %s", l$namn[i])
    lf <- character(0)
    if (is.na(l$id[i])) {
      lf <- c(lf, "id saknas")
    } else if (!grepl("^[a-z0-9]+(-[a-z0-9]+)*$", l$id[i])) {
      lf <- c(lf, sprintf("id får bara innehålla små bokstäver a–z, siffror och bindestreck, inte '%s'", l$id[i]))
    }
    if (is.na(l$namn[i])) lf <- c(lf, "namn saknas")
    if (is.na(l$typ[i])) {
      lf <- c(lf, "typ saknas: lagret ska vara klassat eller kontinuerligt")
    } else if (!l$typ[i] %in% c("klassad", "kontinuerlig")) {
      lf <- c(lf, sprintf("typ måste vara klassad eller kontinuerlig, inte '%s'", l$typ[i]))
    }
    if (is.na(l$fil[i])) lf <- c(lf, "fil saknas") else lf <- c(lf, kontrollera_fil("fil", l$fil[i]))
    if (identical(l$typ[i], "klassad")) {
      k <- tryCatch(tolka_klasser(l$klasser[i], l$ofargade_klasser[i]), error = function(e) conditionMessage(e))
      if (is.character(k)) lf <- c(lf, k)
    }
    if (!is.na(l$skala_kalla[i]) && !l$skala_kalla[i] %in% c("1", "1000")) {
      lf <- c(lf, sprintf("skala_kalla måste vara 1 eller 1000, inte '%s'", l$skala_kalla[i]))
    }
    if (!is.na(l$palett[i]) && !.giltig_palett(l$palett[i])) {
      lf <- c(lf, sprintf("palett måste vara en av %s eller egna färger som #fde725,#21918c,#440154, inte '%s'",
                          paste(LAGER_PALETTER, collapse = ", "), l$palett[i]))
    }
    if (length(lf)) fel <- c(fel, paste0(namn, ": ", lf))
  }
  dubbla <- unique(l$id[!is.na(l$id) & duplicated(l$id)])
  if (length(dubbla)) fel <- c(fel, sprintf("Två lager har id:t %s", dubbla[1]))
  fel
}
