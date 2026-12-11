# Publicering av en karta med lager (kolumnen lager, se lager.R). Varje version får en lista `lager` med
# en post per lager i visningsordning, och filerna <lager-id>.tif (och <lager-id>_3006.tif) i versionsmappen.

# Versionens lager som en lista av poster, också för en version i den äldre formen (klassad och
# kontinuerlig), så att de går att jämföra.
.versionens_lager <- function(v) {
  if (!is.null(v$lager)) return(v$lager)
  ut <- list()
  if (!is.null(v$klassad)) ut[[length(ut) + 1]] <- c(list(id = "klassad", typ = "klassad"), v$klassad)
  if (!is.null(v$kontinuerlig)) ut[[length(ut) + 1]] <- c(list(id = "kontinuerlig", typ = "kontinuerlig"), v$kontinuerlig)
  ut
}

# Lagrets text i versionen: namn, färgskala, enhet och klasser. Ändras de räcker det att skriva om
# metadata, filerna är desamma (utom när enheten går till eller från sannolikhet, se .lagrets_roll()).
.lager_textfalt <- function(l, klasser) {
  bas <- list(id = l$id, namn = l$namn, namn_en = if (is.na(l$namn_en)) l$namn else l$namn_en, typ = l$typ,
              palett = if (is.na(l$palett)) "hav" else .normalisera_palett(l$palett))
  if (identical(l$typ, "klassad")) return(c(bas, list(klasser = .klasser_json(klasser))))
  c(bas, list(enhet = .lagrets_enhet(l)))
}

.lagrets_enhet <- function(l) if (is.na(l$enhet)) "sannolikhet" else l$enhet

# Hur lagrets fil skrivs (skriv_cog): klassad, kontinuerlig (sannolikhet 0–1, uint16) eller varde (andra
# värden, float32 med källans värden).
.lagrets_roll <- function(l) {
  if (identical(l$typ, "klassad")) return("klassad")
  if (identical(.lagrets_enhet(l), "sannolikhet")) "kontinuerlig" else "varde"
}

# Skalan i katalog.json för ett lager som skrivs med rollen roll: lagrat värde / skala = värdet.
.lagrets_skala <- function(roll) c(klassad = NA_integer_, kontinuerlig = 1000L, varde = 1L)[[roll]]

# Förbereder versionsmappen v<n>: en mapp som metadata.json pekar på är publicerad och skrivs aldrig om;
# en mapp från en avbruten körning tas bort. Ger den relativa sökvägen.
.versionsmapp <- function(n, id, kartmapp, mal) {
  rel <- paste(kartmapp, paste0("v", n), sep = "/")
  mapp <- file.path(mal$mapp, rel)
  if (dir.exists(mapp)) {
    meta <- file.path(mal$mapp, kartmapp, "metadata.json")
    publicerade <- if (file.exists(meta)) {
      vapply(jsonlite::read_json(meta)$versioner, function(v) as.integer(v$version), 1L)
    } else integer(0)
    if (n %in% publicerade) {
      stop(sprintf(paste("%s: %s är redan publicerad men saknas i katalog.json. Dataträdet verkar",
                         "ofullständigt: kör hamta_data() i en ny mapp och publicera där."), id, rel),
           call. = FALSE)
    }
    message(sprintf("%s: tar bort %s från en avbruten körning", id, rel))
    unlink(mapp, recursive = TRUE)
  }
  rel
}

# Skriver filerna för en ny version med lager och ger versionens post.
.skriv_version_lager <- function(n, rad, kartmapp, lager, kallor, klasser, mal, idag) {
  rel <- .versionsmapp(n, rad$id, kartmapp, mal)
  mapp <- file.path(mal$mapp, rel)
  klar <- FALSE
  on.exit(if (!klar) unlink(mapp, recursive = TRUE), add = TRUE)
  poster <- lapply(seq_len(nrow(lager)), function(i) {
    l <- lager[i, , drop = FALSE]
    fil <- paste0(l$id, ".tif")
    if (l$typ == "klassad") {
      cog <- skriv_cog(kallor[[i]], file.path(mapp, fil), "klassad", klasser = klasser[[i]])
      text <- .lager_textfalt(l, klasser[[i]])
      c(text[c("id", "namn", "namn_en", "typ")],
        .fil_post(paste(rel, fil, sep = "/"), cog, .vy3006(cog, mapp, rel, fil, "klassad")),
        list(palett = text$palett, klasser = text$klasser))
    } else {
      roll <- .lagrets_roll(l)
      skala <- if (is.na(l$skala_kalla)) NA_integer_ else as.integer(l$skala_kalla)
      cog <- skriv_cog(kallor[[i]], file.path(mapp, fil), roll, skala_kalla = skala)
      st <- statistik(file.path(mapp, fil), roll)
      text <- .lager_textfalt(l, NULL)
      c(text[c("id", "namn", "namn_en", "typ")],
        .fil_post(paste(rel, fil, sep = "/"), cog, .vy3006(cog, mapp, rel, fil, roll)),
        list(skala = .lagrets_skala(roll), enhet = text$enhet, palett = text$palett,
             min = st$min, max = st$max, p2 = st$p2, p98 = st$p98))
    }
  })
  klar <- TRUE
  list(version = n, publicerad = format(idag, "%Y-%m-%d"), format = .cog_format(), lager = poster)
}

# Publicerar en rad med lager. `gammal` är kartans post i katalog.json eller NULL. Ger list(post, status,
# version, andrad); post är NULL när inget ändras.
.publicera_lager <- function(rad, gammal, filrot, mal, idag) {
  id <- rad$id
  lager <- radens_lager(rad)
  klasser <- lapply(seq_len(nrow(lager)), function(i) {
    if (lager$typ[i] == "klassad") tolka_klasser(lager$klasser[i], lager$ofargade_klasser[i]) else NULL
  })
  kallor <- vapply(lager$fil, function(f) .kallsokvag(filrot, f), "", USE.NAMES = FALSE)
  finns <- vapply(kallor, .kalla_finns, TRUE, USE.NAMES = FALSE)
  sha <- vapply(seq_along(kallor), function(i) {
    if (finns[i]) digest::digest(file = kallor[i], algo = "sha256") else NA_character_
  }, "")
  kraver_original <- function(varfor, vilka = which(!finns)) {
    if (!length(vilka)) return(invisible(NULL))
    filer <- ifelse(is.na(kallor[vilka]), lager$fil[vilka], kallor[vilka])
    stop(sprintf("%s: %s behöver originalfilen, men hittar inte %s. Välj filen på nytt på kartans sida.",
                 id, varfor, paste(filer, collapse = " eller ")), call. = FALSE)
  }

  kartmapp <- if (is.null(gammal)) paste("kartor", skapa_id(rad$projekt), id, sep = "/") else dirname(gammal$metadata)
  if (is.null(gammal) && file.exists(file.path(mal$mapp, kartmapp, "metadata.json"))) {
    stop(sprintf(paste("%s: kartan finns i dataträdet (%s/metadata.json) men inte i katalog.json. Dataträdet",
                       "verkar ofullständigt: kör hamta_data() i en ny mapp och publicera där."), id, kartmapp),
         call. = FALSE)
  }
  versioner <- if (is.null(gammal)) list() else gammal$versioner
  nummer <- vapply(versioner, function(v) as.integer(v$version), 1L)

  ny_version <- TRUE
  if (!is.null(gammal)) {
    i <- which(nummer == gammal$aktuellVersion)
    akt <- versioner[[i]]
    # Samma lager (id, typ och källfil): bara texten kan ha ändrats. Ett original som inte hittas räknas som
    # oförändrat. En version i den äldre formen jämförs som lagren klassad och kontinuerlig, så att en karta
    # som får lagerformen (till exempel en egen färgskala) inte får en ny version när filerna är desamma.
    gamla <- .versionens_lager(akt)
    if (!length(gamla)) gamla <- NULL
    gamla_id <- vapply(gamla, function(g) g$id, "")
    j <- match(lager$id, gamla_id)
    if (!is.null(gamla) && length(gamla) == nrow(lager) && !anyNA(j) &&
        .version_format(akt) >= .cog_format()) {
      akt_sha <- vapply(gamla[j], function(g) g$kallaSha256, "")
      akt_typ <- vapply(gamla[j], function(g) g$typ, "")
      # Ett kontinuerligt lager som byter mellan sannolikhet och andra värden skrivs på ett annat sätt.
      akt_skala <- vapply(gamla[j], function(g) if (is.null(g$skala)) NA_integer_ else as.integer(g$skala), 1L)
      ny_skala <- vapply(seq_len(nrow(lager)), function(k) .lagrets_skala(.lagrets_roll(lager[k, , drop = FALSE])), 1L)
      sha_jmf <- ifelse(finns, sha, akt_sha)
      if (identical(unname(sha_jmf), unname(akt_sha)) && identical(akt_typ, lager$typ) &&
          identical(akt_skala, ny_skala)) {
        ny_version <- FALSE
        nya <- lapply(seq_len(nrow(lager)), function(k) {
          g <- gamla[[j[k]]]
          l <- lager[k, , drop = FALSE]
          if (l$typ == "klassad") {
            fore <- g$klasser
            kl <- klasser[[k]]
            samma <- length(fore) == nrow(kl) &&
              identical(vapply(fore, function(x) as.integer(x$varde), 1L), kl$varde) &&
              identical(vapply(fore, function(x) isTRUE(x$farg), TRUE), kl$farg)
            if (!samma) {
              if (!finns[k]) kraver_original("nya klassvärden eller färgval", k)
              fel <- validera_raster(kallor[k], "klassad", kl)
              if (length(fel)) {
                stop(paste(c(sprintf("Kan inte publicera %s med de nya klasserna:", id), fel), collapse = "\n"),
                     call. = FALSE)
              }
            }
          }
          text <- .lager_textfalt(l, klasser[[k]])
          for (f in names(text)) g[[f]] <- text[[f]]
          g
        })
        versioner[[i]]$lager <- nya
        versioner[[i]]$klassad <- NULL
        versioner[[i]]$kontinuerlig <- NULL
      }
    }
  }

  if (ny_version) {
    kraver_original(if (is.null(gammal)) "en ny karta" else "en ny version")
    n <- if (length(nummer)) max(nummer) + 1L else 1L
    versioner <- c(versioner, list(.skriv_version_lager(n, rad, kartmapp, lager, kallor, klasser, mal, idag)))
    status <- "publicerad"
  } else {
    n <- gammal$aktuellVersion
    status <- "uppdaterad"
  }
  ny <- .karta_post(rad, kartmapp, versioner, n, visas = TRUE)
  if (!ny_version && identical(.till_json(ny), .till_json(gammal))) {
    return(list(post = NULL, status = "oförändrad", version = n, andrad = FALSE))
  }
  .skriv_json(ny, file.path(mal$mapp, ny$metadata))
  list(post = ny, status = status, version = n, andrad = TRUE)
}
