# Fakta om en rasterfil (faktarutan i verktyget), filens egna värden som preliminära klasser,
# klassfärgerna ur havsskalan och miniatyrer (små PNG-bilder) för en ny omgång.

# De unika värdena i rastret när de är högst `max`, annars NULL. Ett stickprov avgör först, så att en
# kontinuerlig fil med miljontals olika värden aldrig läses i sin helhet för det här.
.unika_varden <- function(r, max = 50L) {
  prov <- terra::spatSample(r, min(10000, terra::ncell(r)), method = "regular", values = TRUE)[[1]]
  if (length(unique(prov[!is.na(prov)])) > max) return(NULL)
  u <- terra::unique(r)
  u <- if (is.null(u)) numeric(0) else sort(as.numeric(u[[1]]))
  u <- u[!is.na(u)]
  if (length(u) > max) NULL else u
}

#' Filens egna värden som klasser (namnet är värdet), för en klassad karta som inte har några klasser
#' än. Stoppar när filen har fler än 50 värden eller värden som inte kan vara klasser.
.preliminara_klasser <- function(fil, ofargade = NA_character_) {
  u <- .unika_varden(terra::rast(fil))
  if (is.null(u)) {
    stop("Filen har för många olika värden för en klassad karta. Är det en kontinuerlig fil?", call. = FALSE)
  }
  if (!length(u)) return(tolka_klasser(NA_character_, ofargade))
  if (any(u != round(u) | u < 0 | u > 254)) {
    stop(paste("Filen har värden som inte är heltal mellan 0 och 254, så den kan inte vara en klassad karta.",
               "Är det en kontinuerlig fil?"), call. = FALSE)
  }
  u <- as.integer(u)
  tolka_klasser(paste0(u, "=", u, collapse = ";"), ofargade)
}

# SLU:s havsskala, från ljust till mörkt. Samma som HAVSSKALA i webb/src/karta/stil.ts.
.HAVSSKALA <- list(c(106, 209, 227), c(0, 176, 185), c(0, 118, 129), c(0, 72, 81))

#' Färgerna (RGB) för n färgade klasser i värdeordning. En port av klassfarger(n) i
#' webb/src/karta/stil.ts: klasserna använder havsskalan utan den ljusaste färgen, en klass blir
#' den mörkaste, annars linjär interpolation med Math.round. Ändras den ena ska den andra ändras
#' likadant (test-filfakta.R låser n = 1..5).
.klassfarger <- function(n) {
  skala <- .HAVSSKALA[-1]
  if (n == 1) return(list(skala[[length(skala)]]))
  lapply(seq_len(n) - 1, function(i) {
    pos <- i / (n - 1) * (length(skala) - 1)
    j <- min(floor(pos), length(skala) - 2)
    f <- pos - j
    a <- skala[[j + 1]]
    floor(a + (skala[[j + 2]] - a) * f + 0.5)  # Math.round
  })
}

# Nodata-värdet som GDAL läser det, eller NULL (inget värde, eller NaN).
.nodata_varde <- function(fil) {
  rad <- grep("NoData Value=", terra::describe(fil), value = TRUE, fixed = TRUE)
  if (!length(rad)) return(NULL)
  v <- suppressWarnings(as.numeric(sub(".*NoData Value=", "", rad[1])))
  if (is.na(v)) NULL else v
}

# Storleken på webben: förhandsvisningens COG (och kopian i SWEREF 99 TM) för samma källfil, eller
# NULL när ingen finns. Förhandsvisningen skriver källans sha256 i kalla.json bredvid filerna.
.webbstorlek <- function(fil, cachemapp) {
  if (is.null(cachemapp) || is.na(cachemapp) || !nzchar(cachemapp)) return(NULL)
  sha <- kallhash(fil, cache = .cachefil(cachemapp), bara_cache = TRUE)[[1]]
  if (is.na(sha)) return(NULL)
  poster <- Sys.glob(file.path(cachemapp, "forhandsvisning", "*", "kalla.json"))
  poster <- poster[vapply(poster, function(p) {
    identical(tryCatch(jsonlite::read_json(p)$sha256, error = function(e) NULL), sha)
  }, TRUE)]
  if (!length(poster)) return(NULL)
  mapp <- dirname(poster[which.max(file.mtime(poster))])
  sum(file.size(list.files(mapp, pattern = "\\.tif$", full.names = TRUE)))
}

.stor_bokstav <- function(x) paste0(toupper(substr(x, 1, 1)), substring(x, 2))

#' Fakta om en rasterfil för faktarutan (typen Filfakta i API:et): koordinatsystem, upplösning i
#' meter, bredd, höjd, unika värden (högst 50, annars NULL), min, max, nodata, storlek, ungefärlig
#' storlek på webben och en kontroll. Kontrollen kommer från validera_raster() utan klasser och
#' skala: inga fel ger ok-rader för koordinatsystem, nodata och värden. En fil som inte går att läsa
#' ger en fel-rad, aldrig ett fel. `webbBytes` är förhandsvisningens storlek när en sådan finns i
#' `cachemapp`, annars 0,2 × filens storlek.
filfakta <- function(fil, cachemapp = NULL) {
  bytes <- if (file.exists(fil)) as.numeric(file.size(fil)) else 0
  # GDAL varnar för en fil som inte går att läsa; det blir en fel-rad i kontrollen i stället.
  k <- suppressWarnings(.kontrollera_raster(fil, NULL, NULL, NA_integer_))
  fel <- k$fel
  prefix <- paste0(fil, ": ")
  fel[startsWith(fel, prefix)] <- substring(fel[startsWith(fel, prefix)], nchar(prefix) + 1)
  rad <- function(typ, text) list(typ = typ, text = .stor_bokstav(text))
  svar <- list(epsg = NULL, crs = "", upplosning = NULL, bredd = NULL, hojd = NULL, varden = NULL,
               min = NULL, max = NULL, nodata = NULL, bytes = bytes, webbBytes = round(0.2 * bytes),
               finns = file.exists(fil), kontroll = lapply(fel, function(t) rad("fel", t)))
  r <- if (file.exists(fil)) tryCatch(suppressWarnings(terra::rast(fil)), error = function(e) NULL) else NULL
  if (is.null(r)) return(svar)

  epsg <- epsg_kod(r)
  svar["epsg"] <- list(if (is.na(epsg)) NULL else epsg)
  svar$crs <- if (nzchar(terra::crs(r))) terra::crs(r, describe = TRUE)$name else ""
  svar$upplosning <- if (is.na(epsg)) max(terra::res(r)) else .upplosning_meter(r, epsg)
  svar$bredd <- terra::ncol(r)
  svar$hojd <- terra::nrow(r)
  svar["nodata"] <- list(.nodata_varde(fil))
  webb <- .webbstorlek(fil, cachemapp)
  if (!is.null(webb)) svar$webbBytes <- webb
  if (terra::nlyr(r) != 1) return(svar)
  har_varden <- is.finite(k$min) && is.finite(k$max)
  if (har_varden) {
    svar$min <- k$min
    svar$max <- k$max
    u <- .unika_varden(r)
    svar["varden"] <- list(if (is.null(u)) NULL else I(u))
  } else {
    svar$varden <- I(numeric(0))
  }

  # Felen grupperas efter vad de gäller; en grupp utan fel får en ok-rad.
  grupp <- function(monster) fel[grepl(monster, fel, fixed = TRUE)]
  crs_fel <- grupp("koordinatsystem")
  nodata_fel <- grupp("nodata-värde")
  varde_fel <- grupp("giltiga värden")
  if (length(setdiff(fel, c(crs_fel, nodata_fel, varde_fel)))) return(svar)
  ok_crs <- sprintf("koordinatsystemet är %s (EPSG:%s)", svar$crs, epsg)
  ok_nodata <- if (is.null(svar$nodata)) "tomma celler saknar värde (NaN)" else
    sprintf("tomma celler har nodata-värdet %s", .tal(svar$nodata))
  ok_varden <- if (!har_varden) "" else if (!is.null(svar$varden)) {
    # unclass(): format() av ett I()-värde fyller ut alla tal till samma bredd ("är  5, 10").
    sprintf("värdena är %s", paste(.tal(unclass(svar$varden)), collapse = ", "))
  } else {
    sprintf("värdena går från %s till %s", .tal(k$min), .tal(k$max))
  }
  svar$kontroll <- c(
    if (length(crs_fel)) lapply(crs_fel, function(t) rad("fel", t)) else list(rad("ok", ok_crs)),
    if (length(nodata_fel)) lapply(nodata_fel, function(t) rad("fel", t)) else list(rad("ok", ok_nodata)),
    if (length(varde_fel)) lapply(varde_fel, function(t) rad("fel", t)) else list(rad("ok", ok_varden)))
  svar
}

# Miniatyrer är högst så här många bildpunkter breda (och höga).
.MINIATYR_STORLEK <- 160L

#' Skriver en miniatyr av en klassad fil som PNG (RGBA): högst 160 bildpunkter, nedskalad med MAX
#' som portalens översikter, färgade klasser i havsskalan (.klassfarger) och nodata och ofärgade
#' klasser genomskinliga. Utan `klasser` är filens egna värden klasserna.
.skriv_miniatyr <- function(fil, png, klasser = NULL) {
  if (is.null(klasser)) klasser <- .preliminara_klasser(fil)
  r <- terra::rast(fil)
  fakt <- ceiling(max(terra::ncol(r), terra::nrow(r)) / .MINIATYR_STORLEK)
  if (fakt > 1) r <- terra::aggregate(r, fact = fakt, fun = "max", na.rm = TRUE)
  v <- terra::values(r, mat = FALSE)
  fargade <- klasser$varde[klasser$farg]
  i <- match(v, fargade)
  rgba <- matrix(0, nrow = length(v), ncol = 4)
  har <- !is.na(i)
  if (any(har)) {
    palett <- do.call(rbind, .klassfarger(length(fargade)))
    rgba[har, 1:3] <- palett[i[har], , drop = FALSE]
    rgba[har, 4] <- 255
  }
  bild <- terra::rast(nrows = terra::nrow(r), ncols = terra::ncol(r), nlyrs = 4, xmin = 0,
                      xmax = terra::ncol(r), ymin = 0, ymax = terra::nrow(r), crs = "")
  terra::values(bild) <- rgba
  dir.create(dirname(png), recursive = TRUE, showWarnings = FALSE)
  tmp <- file.path(dirname(png), paste0(".", basename(png), ".", Sys.getpid(), ".tmp.png"))
  on.exit(unlink(c(tmp, paste0(tmp, ".aux.xml"))), add = TRUE)
  terra::writeRaster(bild, tmp, datatype = "INT1U", filetype = "PNG", overwrite = TRUE)
  if (!file.rename(tmp, png)) stop(sprintf("Kunde inte skriva miniatyren %s", png), call. = FALSE)
  invisible(png)
}
