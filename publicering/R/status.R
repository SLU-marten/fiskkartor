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

# Hashen för en källfil, ur `hashar` (nycklad på de sökvägar som skickades till kallhash(), alltså
# .kallsokvag() för katalogens sökväg). NA när den inte är beräknad än.
.hash_for <- function(hashar, sokvag) {
  if (is.na(sokvag) || !sokvag %in% names(hashar)) return(NA_character_)
  unname(hashar[[sokvag]])
}

#' Status för varje rad i katalogen, som data.frame(id, status, fel) där `fel` är en list-kolumn
#' med svenska texter. `df` kommer från las_katalog(). `lokalt` och `webb` är listor av kartor
#' nycklade på id (katalog.json i dataträdet respektive på grenen, se .las_kartor()). `hashar` är
#' en namngiven character-vektor från kallhash(), nycklad på de sökvägar som skickades dit, alltså
#' .kallsokvag(filrot, f) för katalogens sökväg `f` (saknas = inte beräknad än). `filrot` får vara NA.
#' En publicerad karta vars original inte hittas räknas som oförändrad i filerna.
#' Reglerna tillämpas i ordning: utkast, fel, dold (aldrig publicerad), kontrolleras, andrad,
#' inte_skickad, dold, publicerad. En dold publicerad karta hoppar över kontrolleras och jämförs bara
#' på visas (inte på text eller källfilernas hash).
karta_status <- function(df, lokalt, webb, hashar, filrot) {
  n <- nrow(df)
  status <- character(n)
  fel <- vector("list", n)
  for (i in seq_len(n)) {
    rad <- df[i, , drop = FALSE]
    id <- rad$id[[1]]
    ar_utkast <- isTRUE(rad$utkast[[1]])
    visas <- rad$visas[[1]]
    publicerad_lokalt <- !is.na(id) && id %in% names(lokalt)
    # En publicerad karta behöver inte sitt original: webbplatsen använder de publicerade kopiorna.
    f <- validera_rad(rad, filrot, saknas_ok = publicerad_lokalt)
    fel[[i]] <- f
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
      rel <- if (dold) character(0) else .kallfiler(rad)
      sokvagar <- vapply(rel, function(r) .kallsokvag(filrot, r), "")
      finns <- vapply(sokvagar, .kalla_finns, TRUE)
      sha <- vapply(seq_along(rel), function(j) if (finns[[j]]) .hash_for(hashar, sokvagar[[j]]) else NA_character_, "")
      names(sha) <- names(rel)
      if (any(finns & is.na(sha))) {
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
        # Ett original som inte hittas räknas som oförändrat.
        for (r in names(sha)[!finns]) sha[[r]] <- if (r %in% names(akt_sha)) akt_sha[[r]] else NA_character_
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
