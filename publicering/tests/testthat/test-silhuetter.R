# Testbild: 200 x 100 bildpunkter. En ellips med mitten (100, 50) och radierna 70 och 30 (x 30–170,
# y 20–80) i färgen `fisk`, en fläck med radien 10 mitt i i färgen `flack`, resten i `bakgrund`.
# alfa = TRUE ger ett fjärde band som är 0 utanför ellipsen och 255 innanför.
testbild <- function(bakgrund, fisk, flack = fisk, alfa = FALSE, tackande = FALSE) {
  r <- terra::rast(nrows = 100, ncols = 200, xmin = 0, xmax = 200, ymin = 0, ymax = 100, nlyrs = if (alfa) 4 else 3)
  xy <- terra::xyFromCell(r, seq_len(terra::ncell(r)))
  x <- xy[, 1]; y <- 100 - xy[, 2]
  i_ellips <- ((x - 100) / 70)^2 + ((y - 50) / 30)^2 <= 1
  i_flack <- (x - 100)^2 + (y - 50)^2 <= 100
  v <- matrix(rep(bakgrund, each = terra::ncell(r)), ncol = 3)
  v[i_ellips, ] <- matrix(rep(fisk, each = sum(i_ellips)), ncol = 3)
  v[i_flack, ] <- matrix(rep(flack, each = sum(i_flack)), ncol = 3)
  if (alfa) v <- cbind(v, if (tackande) 255 else ifelse(i_ellips, 255, 0))
  terra::values(r) <- v
  f <- file.path(withr::local_tempdir(.local_envir = parent.frame()), "x.png")
  terra::writeRaster(r, f, datatype = "INT1U", filetype = "PNG")
  unlink(paste0(f, ".aux.xml"))
  f
}

test_that("silhuett skär ut fisken mot vit bakgrund och behåller en ljus buk", {
  s <- silhuett(testbild(bakgrund = c(255, 255, 255), fisk = c(60, 60, 60), flack = c(250, 250, 250)))
  expect_lte(abs(s$w - 141L), 2)
  expect_lte(abs(s$h - 61L), 2)
  expect_match(s$d, "^M[0-9]")
  expect_equal(lengths(regmatches(s$d, gregexpr("M", s$d))), 1)
})

test_that("silhuett klarar en bild med alfakanal men ogenomskinlig vit bakgrund", {
  # Många program sparar en vit PNG med alfakanal. Då avgör färgen, inte alfakanalen.
  s <- silhuett(testbild(bakgrund = c(255, 255, 255), fisk = c(60, 60, 60), alfa = TRUE, tackande = TRUE))
  expect_lte(abs(s$w - 141L), 2)
  expect_lte(abs(s$h - 61L), 2)
})

test_that("silhuett klarar svart bakgrund", {
  s <- silhuett(testbild(bakgrund = c(0, 0, 0), fisk = c(200, 200, 200)))
  expect_lte(abs(s$w - 141L), 2)
  expect_lte(abs(s$h - 61L), 2)
})

test_that("silhuett klarar genomskinlig bakgrund", {
  s <- silhuett(testbild(bakgrund = c(255, 255, 255), fisk = c(255, 255, 255), alfa = TRUE))
  expect_lte(abs(s$w - 141L), 2)
  expect_lte(abs(s$h - 61L), 2)
})

test_that("monster_meny har varje art en gång och mönstren har rätt mått", {
  s <- list(A = list(w = 100L, h = 40L, d = "M0 0 L100 0 L100 40Z"), B = list(w = 50L, h = 40L, d = "M0 0 L50 0 L50 40Z"))
  m <- monster_meny(s, c("A", "B"))
  expect_match(m, 'viewBox="0 0 316 844"', fixed = TRUE)
  expect_equal(lengths(regmatches(m, gregexpr("<path", m))), 2)
  expect_match(monster_sidhuvud(s, c("A", "B")), 'viewBox="0 0 1440 144"', fixed = TRUE)
  expect_identical(monster_meny(s, c("A", "B")), m)
})

test_that("saknade_arter följer webbens namnregel", {
  k <- withr::local_tempfile(fileext = ".json")
  jsonlite::write_json(list(kartor = lapply(c("Braxen/björkna", " torsk", "Hummer", "Östersjöflundra", "Fenknot"),
                                            function(a) list(falt = list(art = a)))), k, auto_unbox = TRUE)
  s <- list(Braxen = list(), Torsk = list(), "Europeisk hummer" = list(), Skrubbskädda = list())
  expect_identical(saknade_arter(s, k), "Fenknot")
})

test_that("spara_silhuett lägger till arten under katalogens namn", {
  assets <- withr::local_tempdir()
  writeLines("{}", file.path(assets, "silhuetter.json"))
  s <- spara_silhuett(testbild(bakgrund = c(255, 255, 255), fisk = c(60, 60, 60)), "Hälleflundra", assets)
  expect_named(s, c("w", "h", "d"))
  j <- jsonlite::read_json(file.path(assets, "silhuetter.json"))
  expect_named(j, "Hälleflundra")
  expect_identical(j[["Hälleflundra"]]$d, s$d)
  expect_true(file.exists(file.path(assets, "monster-sidhuvud.svg")))
  expect_true(file.exists(file.path(assets, "monster-meny.svg")))
  expect_length(list.files(assets), 3)
})

test_that("spara_silhuett sparar under samma nyckel som uppslagningen använder", {
  assets <- withr::local_tempdir()
  post <- list(w = 1L, h = 1L, d = "M0 0Z")
  jsonlite::write_json(list(Torsk = post), file.path(assets, "silhuetter.json"), auto_unbox = TRUE)
  fil <- testbild(bakgrund = c(255, 255, 255), fisk = c(60, 60, 60))
  spara_silhuett(fil, "Braxen/björkna", assets)
  spara_silhuett(fil, " Hummer ", assets)
  spara_silhuett(fil, "torsk", assets)
  j <- jsonlite::read_json(file.path(assets, "silhuetter.json"))
  expect_identical(names(j), c("Braxen", "Europeisk hummer", "Torsk"))
  expect_gt(j$Torsk$w, 1)
  for (art in c("Braxen/björkna", "Hummer", "torsk")) expect_false(is.na(.artnyckel(art, names(j))))
})

test_that("spara_silhuett sorterar i svensk ordning och ersätter en befintlig art", {
  assets <- withr::local_tempdir()
  post <- list(w = 1L, h = 1L, d = "M0 0Z")
  jsonlite::write_json(list(Ål = post, Zander = post, Abborre = post), file.path(assets, "silhuetter.json"), auto_unbox = TRUE)
  fil <- testbild(bakgrund = c(255, 255, 255), fisk = c(60, 60, 60))
  spara_silhuett(fil, "Abborre", assets)
  spara_silhuett(fil, "Ödla", assets)
  j <- jsonlite::read_json(file.path(assets, "silhuetter.json"))
  expect_identical(names(j), c("Abborre", "Zander", "Ål", "Ödla"))
  expect_gt(j$Abborre$w, 100)
})

test_that("granska_silhuett varnar för flera delar och felar för en hel bild", {
  g <- granska_silhuett(testbild(bakgrund = c(255, 255, 255), fisk = c(60, 60, 60)))
  expect_named(g, c("silhuett", "kontroll"))
  expect_identical(g$kontroll[[1]], list(typ = "ok", text = "Bakgrunden är vit och skildes från fisken"))
  expect_identical(g$kontroll[[2]], list(typ = "ok", text = "En sammanhängande form"))
  svart <- granska_silhuett(testbild(bakgrund = c(0, 0, 0), fisk = c(200, 200, 200)))
  expect_match(svart$kontroll[[1]]$text, "svart")
  genomskinlig <- granska_silhuett(testbild(bakgrund = c(255, 255, 255), fisk = c(255, 255, 255), alfa = TRUE))
  expect_match(genomskinlig$kontroll[[1]]$text, "genomskinlig")
  # Fisken delad i två delar av en bakgrundsfärgad list.
  delad <- withr::local_tempfile(fileext = ".png")
  r <- suppressWarnings(terra::rast(testbild(bakgrund = c(255, 255, 255), fisk = c(60, 60, 60))))
  v <- terra::values(r)
  xy <- terra::xyFromCell(r, seq_len(terra::ncell(r)))
  v[xy[, 1] >= 98 & xy[, 1] <= 102, ] <- 255
  terra::values(r) <- v
  terra::writeRaster(r, delad, datatype = "INT1U", filetype = "PNG")
  unlink(paste0(delad, ".aux.xml"))
  gd <- granska_silhuett(delad)
  expect_identical(gd$kontroll[[2]]$typ, "varning")
  expect_match(gd$kontroll[[2]]$text, "^[0-9]+ delar$")
  # Allt i samma färg: ingen bakgrund att skilja.
  hel <- granska_silhuett(testbild(bakgrund = c(90, 90, 90), fisk = c(90, 90, 90)))
  expect_identical(hel$kontroll[[1]]$typ, "fel")
  expect_identical(hel$kontroll[[1]]$text, "Bakgrunden gick inte att skilja från fisken")
})

test_that(".skriv_text skriver UTF-8 med LF på alla plattformar", {
  f <- withr::local_tempfile(fileext = ".svg")
  .skriv_text(c("<svg>", "Gädda</svg>"), f)
  expect_identical(readBin(f, "raw", 100), charToRaw(enc2utf8("<svg>\nGädda</svg>\n")))
})

test_that("skriptet och paketet ger samma mönster", {
  fil <- testthat::test_path("..", "..", "..", "webb", "src", "assets", "arter", "silhuetter.json")
  skip_if_not(file.exists(fil), "webbens tillgångar finns inte här")
  s <- jsonlite::read_json(fil)
  ut <- withr::local_tempfile(fileext = ".svg")
  .skriv_text(monster_meny(s, MONSTERARTER), ut)
  expect_identical(digest::digest(file = ut, algo = "sha256"),
                   digest::digest(file = file.path(dirname(fil), "monster-meny.svg"), algo = "sha256"))
  # Och att json skrivs tillbaka byte för byte med samma skrivare som spara_silhuett().
  tillbaka <- withr::local_tempfile(fileext = ".json")
  .skriv_text(jsonlite::toJSON(s, auto_unbox = TRUE), tillbaka)
  expect_identical(digest::digest(file = tillbaka, algo = "sha256"), digest::digest(file = fil, algo = "sha256"))
})

test_that("granska_silhuett ger fel för en fil som inte går att läsa", {
  trasig <- file.path(withr::local_tempdir(), "x.png")
  writeLines("det här är ingen bild", trasig)
  g <- granska_silhuett(trasig)
  expect_null(g$silhuett)
  expect_identical(g$kontroll, list(list(typ = "fel", text = "Bilden gick inte att läsa")))
})

test_that("spara_silhuett sparar inget för en bild utan skiljbar bakgrund eller en ogiltig fil", {
  assets <- withr::local_tempdir()
  jsonlite::write_json(list(Abborre = list(w = 1L, h = 1L, d = "M0 0Z")), file.path(assets, "silhuetter.json"), auto_unbox = TRUE)
  fore <- unname(tools::md5sum(list.files(assets, full.names = TRUE)))
  hel <- testbild(bakgrund = c(90, 90, 90), fisk = c(90, 90, 90))
  expect_error(spara_silhuett(hel, "Gädda", assets), "Bakgrunden gick inte att skilja från fisken")
  trasig <- file.path(withr::local_tempdir(), "x.png")
  writeLines("ingen bild", trasig)
  expect_error(spara_silhuett(trasig, "Gädda", assets), "Bilden gick inte att läsa")
  expect_identical(list.files(assets), "silhuetter.json")
  expect_identical(unname(tools::md5sum(list.files(assets, full.names = TRUE))), fore)
})

test_that("spara_silhuett lämnar silhuetter.json orörd när ett mönster inte går att göra", {
  assets <- withr::local_tempdir()
  jsonlite::write_json(list(Abborre = list(w = 1L, h = 1L, d = "M0 0Z")), file.path(assets, "silhuetter.json"), auto_unbox = TRUE)
  fore <- unname(tools::md5sum(file.path(assets, "silhuetter.json")))
  local_mocked_bindings(monster_meny = function(...) stop("misslyckades"))
  expect_error(spara_silhuett(testbild(bakgrund = c(255, 255, 255), fisk = c(60, 60, 60)), "Gädda", assets), "misslyckades")
  expect_identical(unname(tools::md5sum(file.path(assets, "silhuetter.json"))), fore)
  expect_identical(list.files(assets), "silhuetter.json")
})
