# Status per karta för redigeringsverktygets kartlista.

# Fälten i en karta som inte kommer från radens text.
.STATUS_UTAN <- c("versioner", "metadata", "aktuellVersion")

# Radens text så som publicera() skriver den, utan versioner, metadata och aktuellVersion.
.rad_text <- function(rad, visas) {
  post <- .karta_post(rad, NA_character_, NULL, NULL, visas = visas)
  post[setdiff(names(post), .STATUS_UTAN)]
}

# Källfilernas relativa sökvägar för en rad (bara de som är ifyllda).
.kallfiler <- function(rad) {
  rel <- c(klassad = rad$fil_klassad[[1]], kontinuerlig = rad$fil_kontinuerlig[[1]])
  rel[!is.na(rel)]
}

# Hashen för en källfil. `hashar` är nycklad på sökvägarna som skickades till kallhash(), alltså
# file.path(filrot, rel). Filer med NFD-namn (macOS) provas också under sökvägen .hitta_fil() ger.
# NA när filen inte nås eller inte är beräknad än.
.hash_for <- function(hashar, filrot, rel) {
  if (is.null(filrot) || is.na(filrot) || !nzchar(filrot)) return(NA_character_)
  for (nyckel in unique(c(file.path(filrot, rel), .hitta_fil(filrot, rel)))) {
    if (nyckel %in% names(hashar)) return(unname(hashar[[nyckel]]))
  }
  NA_character_
}

#' Status för varje rad i katalogen, som data.frame(id, status, fel) där `fel` är en list-kolumn
#' med svenska texter. `df` kommer från las_katalog(). `lokalt` och `webb` är listor av kartor
#' nycklade på id (katalog.json i dataträdet respektive på grenen, se .las_kartor()). `hashar` är
#' en namngiven character-vektor från kallhash(), nycklad på de absoluta sökvägar som skickades dit,
#' alltså file.path(filrot, rel) med `rel` ur katalogen (NA = nås inte eller inte beräknad än).
#' Reglerna tillämpas i ordning: utkast, fel, dold (aldrig publicerad), kontrolleras, andrad,
#' inte_skickad, dold, publicerad. En dold publicerad karta hoppar över kontrolleras och jämförs bara
#' på visas (inte på text eller källfilernas hash).
karta_status <- function(df, lokalt, webb, hashar, filrot) {
  n <- nrow(df)
  filrot_finns <- !is.null(filrot) && length(filrot) == 1 && !is.na(filrot) && dir.exists(filrot)
  if (!filrot_finns) filrot <- NA_character_
  status <- character(n)
  fel <- vector("list", n)
  for (i in seq_len(n)) {
    rad <- df[i, , drop = FALSE]
    id <- rad$id[[1]]
    f <- validera_rad(rad, if (filrot_finns) filrot else "")
    # Utan filrot går filerna inte att kontrollera: det är "kontrolleras", inte ett fel i raden.
    if (!filrot_finns) f <- f[!grepl(": hittar inte filen ", f, fixed = TRUE)]
    fel[[i]] <- f
    ar_utkast <- isTRUE(rad$utkast[[1]])
    visas <- rad$visas[[1]]
    publicerad_lokalt <- !is.na(id) && id %in% names(lokalt)
    status[[i]] <- if (ar_utkast) {
      "utkast"
    } else if (length(f)) {
      "fel"
    } else if (isFALSE(visas) && !publicerad_lokalt) {
      "dold"
    } else {
      # En dold karta som är publicerad jämförs bara på visas: publicera() läser aldrig dess filer och
      # ändrar aldrig dess text (bara visas), så varken källfilens hash eller en ändrad text får ge
      # kontrolleras eller andrad. Texten publiceras när kartan visas igen.
      dold <- isFALSE(visas)
      rel <- .kallfiler(rad)
      sha <- if (dold) character(0) else vapply(rel, function(r) .hash_for(hashar, filrot, r), "")
      if (anyNA(sha)) {
        "kontrolleras"
      } else if (!publicerad_lokalt) {
        "andrad"
      } else {
        lok <- lokalt[[id]]
        akt <- Filter(function(v) identical(as.integer(v$version), as.integer(lok$aktuellVersion)),
                      lok$versioner)
        akt_sha <- if (length(akt)) {
          c(klassad = akt[[1]]$klassad$kallaSha256, kontinuerlig = akt[[1]]$kontinuerlig$kallaSha256)
        } else character(0)
        andrad <- if (dold) {
          !isFALSE(lok$visas)
        } else {
          !identical(.till_json(.rad_text(rad, visas)), .till_json(lok[setdiff(names(lok), .STATUS_UTAN)])) ||
            !identical(sha[names(sha)], akt_sha[names(sha)]) || length(akt_sha) != length(sha)
        }
        if (andrad) {
          "andrad"
        } else if (!(id %in% names(webb)) ||
                   !identical(.till_json(lok), .till_json(webb[[id]]))) {
          "inte_skickad"
        } else if (isFALSE(visas)) {
          "dold"
        } else {
          "publicerad"
        }
      }
    }
  }
  data.frame(id = df$id, status = status, fel = I(fel), stringsAsFactors = FALSE)
}
