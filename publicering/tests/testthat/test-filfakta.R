# Fakta om rasterfiler, preliminära klasser, klassfärger och miniatyrer.

typer <- function(fakta) vapply(fakta$kontroll, function(k) k$typ, "")
texter <- function(fakta) vapply(fakta$kontroll, function(k) k$text, "")

test_that(".klassfarger ger samma färger som klassfarger() i stil.ts", {
  # Räknat för hand med formeln i webb/src/karta/stil.ts (KLASSKALA = HAVSSKALA utan första färgen,
  # linjär interpolation, Math.round).
  expect_equal(.klassfarger(1), list(c(0, 72, 81)))
  expect_equal(.klassfarger(2), list(c(0, 176, 185), c(0, 72, 81)))
  expect_equal(.klassfarger(3), list(c(0, 176, 185), c(0, 118, 129), c(0, 72, 81)))
  expect_equal(.klassfarger(4), list(c(0, 176, 185), c(0, 137, 148), c(0, 103, 113), c(0, 72, 81)))
  expect_equal(.klassfarger(5), list(c(0, 176, 185), c(0, 147, 157), c(0, 118, 129), c(0, 95, 105),
                                     c(0, 72, 81)))
  expect_equal(.klassfarger(0), list())
})

test_that("filfakta för en bra fil", {
  f <- testraster(c(5, 10))
  fakta <- filfakta(f)
  expect_equal(fakta$epsg, 3006L)
  expect_equal(fakta$crs, "SWEREF99 TM")
  expect_equal(fakta$upplosning, 25)
  expect_equal(fakta$bredd, 20L)
  expect_equal(fakta$hojd, 20L)
  expect_equal(as.numeric(fakta$varden), c(5, 10))
  expect_equal(fakta$min, 5)
  expect_equal(fakta$max, 10)
  expect_equal(fakta$nodata, 255)
  expect_equal(fakta$bytes, file.size(f))
  expect_equal(fakta$webbBytes, round(0.2 * file.size(f)))
  expect_equal(typer(fakta), c("ok", "ok", "ok"))
  expect_match(texter(fakta)[1], "SWEREF99 TM (EPSG:3006)", fixed = TRUE)
  expect_match(texter(fakta)[2], "255", fixed = TRUE)
  expect_match(texter(fakta)[3], "5, 10", fixed = TRUE)
  # Värdena skrivs utan utfyllnad (format() av I() fyller annars ut till samma bredd).
  expect_match(texter(fakta)[3], "är 5, 10$")
})

test_that("filfakta för en fil utan värden och en med fel koordinatsystem", {
  tom <- filfakta(testraster(NA))
  expect_equal(typer(tom), c("ok", "ok", "fel"))
  expect_match(texter(tom)[3], "inga giltiga värden", fixed = TRUE)
  expect_null(tom$min)
  expect_null(tom$max)
  expect_length(tom$varden, 0)

  utm <- filfakta(testraster(c(5, 10), crs = "EPSG:32633"))
  expect_equal(utm$epsg, 32633L)
  expect_equal(typer(utm), c("fel", "ok", "ok"))
  expect_match(texter(utm)[1], "Koordinatsystemet EPSG:32633 är inte tillåtet", fixed = TRUE)
  # kontrollen visar inte källfilens hela sökväg
  expect_false(any(grepl(tempdir(), texter(utm), fixed = TRUE)))

  utan_nodata <- filfakta(testraster(c(5, 10), nodata = NA))
  expect_equal(typer(utan_nodata), c("ok", "fel", "ok"))
  expect_match(texter(utan_nodata)[2], "nodata-värde", fixed = TRUE)
})

test_that("filfakta ger en fel-rad, inte ett fel, för en fil som inte går att läsa eller saknas", {
  f <- withr::local_tempfile(fileext = ".tif")
  writeLines("inte ett raster", f)
  fakta <- filfakta(f)
  expect_equal(typer(fakta), "fel")
  expect_match(texter(fakta), "går inte att läsa", fixed = TRUE)
  expect_equal(fakta$bytes, file.size(f))
  expect_null(fakta$epsg)

  saknas <- filfakta(file.path(tempdir(), "finns-inte.tif"))
  expect_equal(typer(saknas), "fel")
  expect_match(texter(saknas), "Hittar inte filen", fixed = TRUE)
  expect_equal(saknas$bytes, 0)
})

test_that("filfakta ger inga värden när de är fler än 50", {
  fakta <- filfakta(testraster(seq(0, 1, length.out = 400), typ = "FLT4S", nodata = NaN))
  expect_null(fakta$varden)
  expect_equal(fakta$min, 0)
  expect_equal(fakta$max, 1)
  expect_equal(typer(fakta), c("ok", "ok", "ok"))
})

test_that("preliminära klasser kommer ur filens värden", {
  kl <- .preliminara_klasser(testraster(c(0, 5, 10)), "0")
  expect_equal(kl$varde, c(0L, 5L, 10L))
  expect_equal(kl$namn, c("0", "5", "10"))
  expect_equal(kl$farg, c(FALSE, TRUE, TRUE))
  expect_error(.preliminara_klasser(testraster(seq(0, 1, length.out = 400), typ = "FLT4S", nodata = NaN)),
               "Filen har för många olika värden för en klassad karta. Är det en kontinuerlig fil?",
               fixed = TRUE)
  expect_error(.preliminara_klasser(testraster(c(0.5, 1.5), typ = "FLT4S", nodata = NaN)),
               "kontinuerlig fil", fixed = TRUE)
})

test_that("forhandsvisning gör en COG som filfakta sedan räknar webbens storlek på", {
  cache <- withr::local_tempdir()
  f <- testraster(c(5, 10))
  res <- JOBBTYPER$forhandsvisning(list(fil = f, roll = "klassad", cachemapp = cache), function(...) NULL)
  expect_match(res$hash, "^[0-9a-f]{16}$")
  expect_equal(res$url, paste0("/forhandsvisning/", res$hash, "/"))
  expect_equal(res$fil, "visning.tif")
  expect_equal(res$epsg, 3006L)
  cog <- file.path(cache, "forhandsvisning", res$hash, "visning.tif")
  expect_true(file.exists(cog))
  expect_equal(filfakta(f, cachemapp = cache)$webbBytes, file.size(cog))
  # en befintlig återanvänds
  fore <- file.mtime(cog)
  Sys.sleep(1.1)
  res2 <- JOBBTYPER$forhandsvisning(list(fil = f, roll = "klassad", cachemapp = cache), function(...) NULL)
  expect_identical(res2, res)
  expect_equal(file.mtime(cog), fore)
})

test_that("forhandsvisning gör en kopia i SWEREF 99 TM för en fil i ett annat koordinatsystem", {
  cache <- withr::local_tempdir()
  r <- terra::rast(nrows = 20, ncols = 20, xmin = 400000, xmax = 400500, ymin = 6599500, ymax = 6600000,
                   crs = "EPSG:25833")
  terra::values(r) <- rep_len(c(5, 10), 400)
  f <- withr::local_tempfile(fileext = ".tif")
  terra::writeRaster(r, f, datatype = "INT1U", NAflag = 255)
  res <- JOBBTYPER$forhandsvisning(list(fil = f, roll = "klassad", cachemapp = cache), function(...) NULL)
  mapp <- file.path(cache, "forhandsvisning", res$hash)
  expect_true(file.exists(file.path(mapp, "visning.tif")))
  expect_true(file.exists(file.path(mapp, "visning_3006.tif")))
  # kartan visar kopian, som portalens kartfil()
  expect_equal(res$fil, "visning_3006.tif")
  expect_equal(res$epsg, 3006L)
})

test_that("miniatyren är en PNG på högst 160 px med havsskalans färger och genomskinlig nodata", {
  cache <- withr::local_tempdir()
  r <- terra::rast(nrows = 10, ncols = 400, xmin = 600000, xmax = 610000, ymin = 6599750, ymax = 6600000,
                   crs = "EPSG:3006")
  v <- matrix(5, nrow = 10, ncol = 400)
  v[, 1:30] <- NA
  v[, 301:400] <- 10
  terra::values(r) <- as.vector(t(v))
  f <- withr::local_tempfile(fileext = ".tif")
  terra::writeRaster(r, f, datatype = "INT1U", NAflag = 255)
  res <- JOBBTYPER$miniatyrer(list(rel = list("a/karta.tif", "saknas.tif"), abs = list(f, ""), cachemapp = cache),
                              function(...) NULL)
  sha <- digest::digest(file = f, algo = "sha256")
  expect_equal(res[["a/karta.tif"]], paste0("/miniatyr/", substr(sha, 1, 16), ".png"))
  expect_true("saknas.tif" %in% names(res))
  expect_null(res[["saknas.tif"]])
  png <- file.path(cache, "miniatyrer", paste0(substr(sha, 1, 16), ".png"))
  expect_true(file.exists(png))
  expect_identical(readBin(png, "raw", 4), as.raw(c(0x89, 0x50, 0x4e, 0x47)))
  expect_false(file.exists(paste0(png, ".aux.xml")))
  bild <- suppressWarnings(terra::rast(png))
  expect_lte(terra::ncol(bild), 160)
  expect_equal(terra::nlyr(bild), 4)
  pix <- terra::values(bild)
  # första kolumnen är nodata och genomskinlig, sista är klass 10 (mörkast), mitten klass 5
  forsta <- pix[1, ]
  sista <- pix[terra::ncol(bild), ]
  mitten <- pix[round(terra::ncol(bild) / 2), ]
  expect_equal(unname(forsta[4]), 0)
  expect_equal(unname(sista), c(0, 72, 81, 255))
  expect_equal(unname(mitten), c(0, 176, 185, 255))
})
