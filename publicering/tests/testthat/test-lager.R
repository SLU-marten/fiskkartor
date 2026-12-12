# Kartor med lager (kolumnen lager): tolkning, kontroll, publicering och status.

lagermiljo <- function() {
  rot <- tempfile("lager")
  dir.create(file.path(rot, "katalog"), recursive = TRUE)
  file.copy(testraster(c(0, 1)), file.path(rot, "abborre_binary.tif"))
  file.copy(testraster(c(0, 5, 10)), file.path(rot, "abborre_klass.tif"))
  file.copy(testraster(seq(0.001, 0.02, length.out = 400), typ = "FLT4S", nodata = NaN),
            file.path(rot, "abborre_wmean.tif"))
  # Osäkerheten har värden långt utanför 0–1000 (och negativa): de publiceras som de är.
  file.copy(testraster(seq(-5, 2500, length.out = 400), typ = "FLT4S", nodata = NaN),
            file.path(rot, "abborre_sd.tif"))
  lager <- data.frame(
    id = c("binar", "tre-klasser", "sannolikhet", "osakerhet"),
    namn = c("Binär", "Tre klasser", "Sannolikhet", "Osäkerhet"),
    namn_en = c("Binary", "Three classes", "Probability", "Uncertainty"),
    typ = c("klassad", "klassad", "kontinuerlig", "kontinuerlig"),
    fil = c("abborre_binary.tif", "abborre_klass.tif", "abborre_wmean.tif", "abborre_sd.tif"),
    klasser = c("0=Ej viktigt område;1=Viktigt område", "0=Ej viktigt;5=Viktigt;10=Mycket viktigt", NA, NA),
    ofargade_klasser = c("0", "0", NA, NA),
    enhet = c(NA, NA, "sannolikhet", "standardavvikelse"),
    skala_kalla = NA_character_,
    palett = c(NA, "skog", "hav", "lila"),
    stringsAsFactors = FALSE)
  df <- testrad(id = "abborre", titel = "Abborre", projekt = "Kust", fil_klassad = NA_character_,
                lager = lager_text(lager))
  katalog <- file.path(rot, "katalog", "katalog.xlsx")
  skriv_katalog(df, katalog)
  list(rot = rot, katalog = katalog, mal = mal_lokal(file.path(rot, "_data")), lager = lager)
}
lpub <- function(m) publicera("abborre", m$katalog, m$rot, m$mal, idag = as.Date("2026-12-11"))
lpost <- function(m) {
  k <- jsonlite::read_json(file.path(m$mal$mapp, "katalog", "katalog.json"), simplifyVector = FALSE)$kartor
  Filter(function(x) x$id == "abborre", k)[[1]]
}
landra <- function(m, andra) {
  df <- las_katalog(m$katalog)
  l <- tolka_lager(df$lager)
  andra(l) -> l
  df$lager <- lager_text(l)
  skriv_katalog(df, m$katalog)
}

test_that("lager_text och tolka_lager går fram och tillbaka och utelämnar tomma fält", {
  l <- data.frame(id = "a", namn = "A", namn_en = NA, typ = "klassad", fil = "x\\y.tif", klasser = NA,
                  ofargade_klasser = NA, enhet = NA, skala_kalla = NA, palett = NA, stringsAsFactors = FALSE)
  t <- lager_text(l)
  expect_identical(t, '[{"id":"a","namn":"A","typ":"klassad","fil":"x\\\\y.tif"}]')
  ut <- tolka_lager(t)
  expect_identical(ut$fil, "x/y.tif")
  expect_null(tolka_lager(NA_character_))
  expect_error(tolka_lager("inte json"), "lager går inte att tolka")
  expect_error(tolka_lager('{"id":"a"}'), "lager går inte att tolka")
})

test_that("radens_lager ger de äldre kolumnerna som lagren klassad och kontinuerlig", {
  rad <- testrad(fil_klassad = "a.tif", fil_kontinuerlig = "b.tif", klasser = "5=V", enhet = "sannolikhet")
  l <- radens_lager(rad)
  expect_identical(l$id, c("klassad", "kontinuerlig"))
  expect_identical(l$fil, c("a.tif", "b.tif"))
  expect_false(attr(l, "ny_form"))
  expect_identical(radernas_kallfiler(rbind(rad, testrad(fil_klassad = NA_character_, lager = '[{"fil":"c.tif"}]'))),
                   c("a.tif", "b.tif", "c.tif"))
})

test_that("en rad med lager kontrolleras lager för lager", {
  m <- lagermiljo()
  rad <- las_katalog(m$katalog)
  expect_identical(validera_rad(rad, m$rot), character(0))

  l <- m$lager
  l$id[2] <- "binar"
  l$typ[3] <- "punkt"
  l$fil[4] <- "saknas.tif"
  l$klasser[1] <- "inte klasser"
  fel <- validera_rad(testrad(fil_klassad = "x.tif", lager = lager_text(l)), m$rot)
  expect_match(fel, "fil_klassad ska vara tom när kartan har lager", all = FALSE)
  expect_match(fel, "lagret Binär: Kan inte tolka klasserna", all = FALSE)
  expect_match(fel, "lagret Sannolikhet: typ måste vara klassad eller kontinuerlig", all = FALSE)
  expect_match(fel, "lagret Osäkerhet: fil: hittar inte filen", all = FALSE)
  expect_match(fel, "Två lager har id:t binar", all = FALSE)
  l <- m$lager
  l$typ[3] <- NA
  fel <- validera_rad(testrad(fil_klassad = NA_character_, lager = lager_text(l)), m$rot)
  expect_match(fel, "lagret Sannolikhet: typ saknas", all = FALSE)
  expect_false(any(grepl("'NA'", fel)))
  # En egen färgskala är färger som #rrggbb med komma emellan; annat är fel.
  l <- m$lager
  l$palett <- c("#FDE725, #21918c", "#ff0000", "regnbåge", "#12345")
  fel <- validera_rad(testrad(fil_klassad = NA_character_, lager = lager_text(l)), m$rot)
  expect_false(any(grepl("lagret (Binär|Tre klasser): palett", fel)))
  expect_match(fel, "lagret Sannolikhet: palett måste vara en av hav, .* eller egna färger", all = FALSE)
  expect_match(fel, "lagret Osäkerhet: palett måste vara", all = FALSE)
  expect_match(validera_rad(testrad(fil_klassad = NA_character_, lager = "[x"), m$rot), "lager går inte att tolka")
})

test_that("en karta med fyra lager publiceras med en fil per lager och en giltig katalog.json", {
  m <- lagermiljo()
  res <- lpub(m)
  expect_identical(res$status, "publicerad")
  p <- lpost(m)
  v <- p$versioner[[1]]
  expect_null(v$klassad)
  expect_identical(vapply(v$lager, function(l) l$id, ""), m$lager$id)
  expect_identical(vapply(v$lager, function(l) l$typ, ""), m$lager$typ)
  expect_identical(v$lager[[1]]$fil, "kartor/kust/abborre/v1/binar.tif")
  expect_true(all(file.exists(file.path(m$mal$mapp, vapply(v$lager, function(l) l$fil, "")))))
  expect_identical(vapply(v$lager[[1]]$klasser, function(k) k$namn, ""), c("Ej viktigt område", "Viktigt område"))
  expect_identical(v$lager[[4]]$palett, "lila")
  expect_identical(v$lager[[2]]$palett, "skog")
  expect_identical(v$lager[[1]]$palett, "hav")
  expect_identical(v$lager[[4]]$enhet, "standardavvikelse")
  # Sannolikheten lagras som uint16 × 1000, osäkerheten med sina egna värden som float32.
  expect_identical(v$lager[[3]]$skala, 1000L)
  expect_equal(v$lager[[3]]$max, 0.02)
  expect_identical(v$lager[[4]]$skala, 1L)
  expect_equal(v$lager[[4]]$min, -5)
  expect_equal(v$lager[[4]]$max, 2500)
  sd <- terra::rast(file.path(m$mal$mapp, v$lager[[4]]$fil))
  expect_identical(terra::datatype(sd), "FLT4S")
  expect_equal(terra::global(sd, "max", na.rm = TRUE)$max, 2500)
  expect_true(schema_giltig(file.path(m$mal$mapp, "katalog", "katalog.json")))
  expect_identical(lpub(m)$status, "oförändrad")
})

test_that("en egen färgskala publiceras med gemener och utan mellanslag och ändrar bara texten", {
  m <- lagermiljo()
  lpub(m)
  landra(m, function(l) {
    l$palett[l$id == "tre-klasser"] <- "#FDE725, #21918C"
    l$palett[l$id == "osakerhet"] <- "#ffffff,#ff0000,#000000"
    l
  })
  res <- lpub(m)
  expect_identical(res$status, "uppdaterad")
  v <- lpost(m)$versioner
  expect_length(v, 1)
  palett <- vapply(v[[1]]$lager, function(l) l$palett, "")
  expect_identical(palett[[2]], "#fde725,#21918c")
  expect_identical(palett[[4]], "#ffffff,#ff0000,#000000")
  expect_true(schema_giltig(file.path(m$mal$mapp, "katalog", "katalog.json")))
})

test_that("nya namn och ordning ändrar bara texten, en ny fil eller ett nytt lager ger en ny version", {
  m <- lagermiljo()
  lpub(m)
  landra(m, function(l) {
    l$namn[4] <- "Osäkerhet (SD)"
    l[c(3, 1, 2, 4), ]
  })
  res <- lpub(m)
  expect_identical(res$status, "uppdaterad")
  v <- lpost(m)$versioner
  expect_length(v, 1)
  expect_identical(vapply(v[[1]]$lager, function(l) l$id, ""), c("sannolikhet", "binar", "tre-klasser", "osakerhet"))
  expect_identical(v[[1]]$lager[[4]]$namn, "Osäkerhet (SD)")

  # Klassvärden som inte finns i filen stoppar.
  landra(m, function(l) { l$klasser[l$id == "tre-klasser"] <- "0=Ej viktigt;5=Viktigt"; l })
  expect_error(lpub(m), "nya klasserna")

  landra(m, function(l) { l$klasser[l$id == "tre-klasser"] <- "0=Ej viktigt;5=Viktigt;10=Mycket viktigt"; l[l$id != "osakerhet", ] })
  res <- lpub(m)
  expect_identical(res$version, 2L)
  expect_length(lpost(m)$versioner[[2]]$lager, 3)
  expect_length(lpost(m)$versioner[[1]]$lager, 4)

  # Sannolikhet som byter till en annan enhet skrivs om (float32 i stället för uint16): ny version.
  landra(m, function(l) { l$enhet[l$id == "sannolikhet"] <- "index"; l })
  res <- lpub(m)
  expect_identical(res$version, 3L)
  ny <- Filter(function(l) l$id == "sannolikhet", lpost(m)$versioner[[3]]$lager)[[1]]
  expect_identical(ny$skala, 1L)
  expect_equal(ny$max, 0.02)
})

test_that("en karta i den äldre formen som får lager blir en ny version i lagerformen", {
  m <- lagermiljo()
  df <- las_katalog(m$katalog)
  df$lager <- NA_character_
  df$fil_klassad <- "abborre_binary.tif"
  df$klasser <- "0=Ej viktigt område;1=Viktigt område"
  skriv_katalog(df, m$katalog)
  expect_identical(lpub(m)$version, 1L)
  expect_false(is.null(lpost(m)$versioner[[1]]$klassad))
  df$fil_klassad <- NA_character_
  df$klasser <- NA_character_
  df$lager <- lager_text(m$lager)
  skriv_katalog(df, m$katalog)
  expect_identical(lpub(m)$version, 2L)
  expect_length(lpost(m)$versioner[[2]]$lager, 4)
})

test_that("samma filer i lagerformen gör om den äldre formen utan ny version", {
  m <- lagermiljo()
  df <- las_katalog(m$katalog)
  df$lager <- NA_character_
  df$fil_klassad <- "abborre_binary.tif"
  df$klasser <- "0=Ej viktigt område;1=Viktigt område"
  df$ofargade_klasser <- "0"
  df$fil_kontinuerlig <- "abborre_wmean.tif"
  skriv_katalog(df, m$katalog)
  expect_identical(lpub(m)$version, 1L)
  fore <- lpost(m)$versioner[[1]]
  # Samma två filer, med namn och färgskalor: lagerformen, men samma version och samma filer.
  l <- m$lager[c(1, 3), ]
  l$id <- c("klassad", "kontinuerlig")
  l$palett <- c("skog", "lila")
  df$fil_klassad <- NA_character_
  df$fil_kontinuerlig <- NA_character_
  df$klasser <- NA_character_
  df$ofargade_klasser <- NA_character_
  df$lager <- lager_text(l)
  skriv_katalog(df, m$katalog)
  res <- lpub(m)
  expect_identical(res$status, "uppdaterad")
  v <- lpost(m)$versioner
  expect_length(v, 1)
  expect_null(v[[1]]$klassad)
  expect_identical(vapply(v[[1]]$lager, function(x) x$fil, ""), c(fore$klassad$fil, fore$kontinuerlig$fil))
  expect_identical(vapply(v[[1]]$lager, function(x) x$palett, ""), c("skog", "lila"))
  expect_identical(v[[1]]$lager[[1]]$namn, "Binär")
  expect_true(schema_giltig(file.path(m$mal$mapp, "katalog", "katalog.json")))
})

test_that("status för en karta med lager", {
  m <- lagermiljo()
  lpub(m)
  df <- las_katalog(m$katalog)
  lokalt <- .las_kartor(m$mal)
  filer <- file.path(m$rot, m$lager$fil)
  hashar <- kallhash(filer, cache = withr::local_tempfile(fileext = ".json"))
  expect_identical(karta_status(df, lokalt, lokalt, hashar, m$rot)$status, "publicerad")
  l <- m$lager
  l$namn[1] <- "Binär karta"
  df$lager <- lager_text(l)
  expect_identical(karta_status(df, lokalt, lokalt, hashar, m$rot)$status, "andrad")
})
