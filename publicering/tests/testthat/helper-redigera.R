# Testmiljö för redigeringsverktyget: används av API-testerna (Task 12) och av skriptet
# testmiljo-redigera.R (Task 20). Fristående från testthat och från de andra hjälpfilerna; använder
# bara paketets funktioner, terra och git. Utanför testthat behöver funktionerna paketets namnrymd:
#   environment(redigeringsmiljo) <- asNamespace("fiskkartor")  (och likaså för hjälparna nedan)

# Kör git och stoppar med utskriften vid fel.
.miljo_git <- function(...) {
  ut <- suppressWarnings(system2("git", shQuote(c(...)), stdout = TRUE, stderr = TRUE))
  if (!is.null(attr(ut, "status"))) stop(paste(c("git misslyckades:", ut), collapse = "\n"), call. = FALSE)
  invisible(ut)
}

# Ett 20 x 20-raster med 25 m celler, övre vänstra hörnet i (600000, 6600000), som testraster().
.miljo_raster <- function(fil, varden, crs = "EPSG:3006", typ = "INT1U", nodata = 255) {
  dir.create(dirname(fil), recursive = TRUE, showWarnings = FALSE)
  r <- terra::rast(nrows = 20, ncols = 20, xmin = 600000, xmax = 600500, ymin = 6599500, ymax = 6600000,
                   crs = crs)
  terra::values(r) <- rep_len(varden, terra::ncell(r))
  terra::writeRaster(r, fil, datatype = typ, NAflag = nodata, overwrite = TRUE)
  unlink(paste0(fil, ".aux.xml"))
  invisible(fil)
}

# En katalograd i samma form som las_katalog() ger, med fälten i `...` ändrade.
.miljo_rad <- function(...) {
  rad <- as.list(stats::setNames(rep(NA_character_, length(KATALOG_KOLUMNER)), KATALOG_KOLUMNER))
  rad[c("projekt", "kalla", "citering", "licens", "kontakt", "sprak", "farg")] <- list(
    "NMK Ryssja", "Nationell marin kartering (Ryssja)", "Fredriksson m fl 2021", "CC BY 4.0",
    "SLU-Aqua-fiskkartor@slu.se", "sv", "YlGnBu")
  rad$ar <- 2021L
  rad$visas <- TRUE
  andra <- list(...)
  rad[names(andra)] <- andra
  df <- as.data.frame(rad, stringsAsFactors = FALSE)
  df$utkast <- FALSE
  df
}

# Mappen "NMK Trål" och filen "Gädda uppväxt.tif" har NFD-namn på disken, som från en Mac.
MILJO_GADDA <- "NMK Trål/Gädda uppväxt.tif"
MILJO_TORSK <- "Torsk större än 20 cm_uppväxt.tif"

#' Bygger en komplett testmiljö i `rot`: ett bart repo (`origin`) med main (katalogen med två rader
#' och silhuetter.json) och, om `publicerad`, grenen data med torskkartan; en klon (repo); en filrot
#' med två klassade testraster; ett dataträd hämtat med hamta_data(); inställningar och cache i egna
#' filer (aldrig användarens). Ger list(lage, rot, bar, repo, filrot, data, cachemapp,
#' installningsfil, katalog, inst).
redigeringsmiljo <- function(rot = tempfile("redigera"), publicerad = TRUE, port = 5555L,
                             nyckel = "hemlig") {
  dir.create(rot, recursive = TRUE, showWarnings = FALSE)
  rot <- normalizePath(rot, winslash = "/")
  bar <- file.path(rot, "origin.git")
  .miljo_git("init", "--bare", "--quiet", bar)
  .miljo_git("-C", bar, "symbolic-ref", "HEAD", "refs/heads/main")
  repo <- file.path(rot, "repo")
  .miljo_git("clone", "--quiet", bar, repo)
  for (k in list(c("user.name", "Test"), c("user.email", "test@example.org"), c("commit.gpgsign", "false"))) {
    .miljo_git("-C", repo, "config", k[1], k[2])
  }
  .miljo_git("-C", repo, "checkout", "--quiet", "-b", "main")

  filrot <- file.path(rot, "filrot")
  .miljo_raster(file.path(filrot, MILJO_TORSK), c(5, 10))
  nfd <- stringi::stri_trans_nfd(MILJO_GADDA)
  .miljo_raster(file.path(filrot, nfd), c(5, 10, 255))

  katalog <- file.path(repo, "katalog", "katalog.xlsx")
  dir.create(dirname(katalog), recursive = TRUE)
  df <- rbind(
    .miljo_rad(id = "torsk-uppvaxt-vastkusten-2021", titel = "Torsk större än 20 cm, uppväxt, västkusten",
               fil_klassad = MILJO_TORSK, art = "Torsk", vetenskapligt_namn = "Gadus morhua"),
    .miljo_rad(id = "gadda-uppvaxt-2020", titel = "Gädda uppväxt", fil_klassad = MILJO_GADDA,
               art = "Gädda", ar = 2020L, visas = NA))
  df$utkast[2] <- TRUE
  skriv_katalog(df, katalog)
  exportera_csv(katalog)
  silhuetter <- file.path(repo, "webb", "src", "assets", "arter", "silhuetter.json")
  dir.create(dirname(silhuetter), recursive = TRUE)
  writeLines('{"Torsk":{"w":100,"h":40,"d":"M0 0 L100 0 L100 40Z"}}', silhuetter)
  writeLines("fiskkartor", file.path(repo, "README.md"))
  .miljo_git("-C", repo, "add", "-A")
  .miljo_git("-C", repo, "commit", "--quiet", "-m", "start")
  .miljo_git("-C", repo, "push", "--quiet", "-u", "origin", "main")

  if (publicerad) {
    start <- file.path(rot, "start")
    suppressMessages(publicera("torsk-uppvaxt-vastkusten-2021", katalog, filrot, mal_lokal(start),
                               idag = as.Date("2026-11-26")))
    suppressMessages(skicka_data(start, bar, starta_pages = FALSE))
    unlink(start, recursive = TRUE)
  }
  data <- file.path(rot, "data")
  suppressMessages(hamta_data(bar, data))

  cachemapp <- file.path(rot, "cache")
  installningsfil <- file.path(rot, "installningar.json")
  spara_installningar(repo, filrot, data, fil = installningsfil)
  webbmapp <- file.path(rot, "webb")
  dir.create(webbmapp)
  writeLines("<html>redigera</html>", file.path(webbmapp, "redigera.html"))
  lage <- .skapa_lage(port = port, nyckel = nyckel, installningsfil = installningsfil,
                      cachemapp = cachemapp, webbmapp = webbmapp)
  list(lage = lage, rot = rot, bar = bar, repo = repo, filrot = filrot, data = data,
       cachemapp = cachemapp, installningsfil = installningsfil, katalog = katalog,
       inst = las_installningar(installningsfil))
}
