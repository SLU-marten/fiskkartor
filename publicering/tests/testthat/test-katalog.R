skriv_test_xlsx <- function(rader) {
  f <- tempfile(fileext = ".xlsx")
  writexl::write_xlsx(list(katalog = rader), f)
  f
}

test_that("las_katalog städar Excel-celler", {
  f <- skriv_test_xlsx(data.frame(id = c(" a-1 ", NA), titel = c("A", NA), ar = c("2021.0", NA),
                                  visas = c("JA", NA), fil_klassad = c("data\\rst\\x å.tif", NA)))
  k <- las_katalog(f)
  expect_equal(nrow(k), 1)
  expect_identical(names(k), c(KATALOG_KOLUMNER, "utkast", "cellfel"))
  expect_true(is.na(k$cellfel))
  expect_equal(k$id, "a-1"); expect_identical(k$ar, 2021L); expect_true(k$visas)
  expect_equal(k$fil_klassad, "data/rst/x å.tif")
})

test_that("las_katalog stoppar inte på trasiga celler utan markerar raden", {
  f <- skriv_test_xlsx(data.frame(id = c("a-1", "b-2", "c-3", "d-4"), titel = "T",
                                  ar = c("2021", "2021 x", "2021", "2021"),
                                  visas = c("kanske", "ja", NA, "nej")))
  k <- las_katalog(f)
  expect_identical(k$visas, c(NA, TRUE, NA, FALSE))
  expect_identical(k$ar, c(2021L, NA, 2021L, 2021L))
  expect_identical(k$cellfel, c("visas måste vara ja eller nej, inte 'kanske'",
                                "ar måste vara ett heltal, inte '2021 x'",
                                "visas saknas (ja eller nej)", NA))
  expect_match(validera_rad(k[3, ], tempdir()), "c-3: visas saknas (ja eller nej)", fixed = TRUE, all = FALSE)
  expect_match(validera_rad(k[1, ], tempdir()), "a-1: visas måste vara ja eller nej", fixed = TRUE, all = FALSE)
})

test_that("hårda mellanslag och citattecken runt celler tas bort", {
  f <- skriv_test_xlsx(data.frame(id = "a-1", art = "\u00a0Torsk ", visas = "ja",
                                  fil_klassad = "\"C:\\a\\b.tif\"", kalla = "\u201cNMK\u201d"))
  k <- las_katalog(f)
  expect_identical(k$art, "Torsk")
  expect_identical(k$fil_klassad, "C:/a/b.tif")
  expect_identical(k$kalla, "NMK")
})

test_that("exportera_csv behåller trasiga värden som de stod", {
  f <- skriv_test_xlsx(data.frame(id = "a-1", ar = "2021 x", visas = "kanske"))
  csv <- exportera_csv(f)
  rad <- readLines(csv, encoding = "UTF-8", warn = FALSE)[2]
  expect_match(rad, ";2021 x;", fixed = TRUE)
  expect_match(rad, ";kanske;", fixed = TRUE)
  expect_false(grepl("cellfel", readLines(csv, encoding = "UTF-8", warn = FALSE)[1]))
})

test_that("exportera_csv skriver semikolon och BOM", {
  f <- skriv_test_xlsx(data.frame(id = "a-1", titel = "Åsa", visas = "ja"))
  k <- las_katalog(f)
  x <- tempfile(fileext = ".xlsx"); skriv_katalog(k, x)
  csv <- exportera_csv(x)
  expect_equal(basename(csv), "katalog.csv")
  bytes <- readBin(csv, "raw", 3)
  expect_equal(bytes, as.raw(c(0xEF, 0xBB, 0xBF)))
  rader <- readLines(csv, encoding = "UTF-8", warn = FALSE)
  expect_match(sub("^﻿", "", rader[1]), "^id;titel;")
  expect_match(rader[2], "Åsa")
})

test_that("exportera_csv varnar men stoppar inte när katalog.csv inte kan skrivas", {
  # Som när filen är öppen i Excel: här är katalog.csv en mapp, så den kan inte öppnas för skrivning.
  d <- tempfile(); dir.create(d)
  x <- file.path(d, "katalog.xlsx")
  skriv_katalog(las_katalog(skriv_test_xlsx(data.frame(id = "a-1", visas = "ja"))), x)
  dir.create(file.path(d, "katalog.csv"))
  expect_warning(svar <- exportera_csv(x), "katalog.csv")
  expect_true(is.na(svar))
})

test_that("las_katalog läser utkast utan cellfel", {
  f <- skriv_test_xlsx(data.frame(id = c("a", "b", "c"), visas = c("utkast", "Utkast", "ja")))
  k <- las_katalog(f)
  expect_identical(k$utkast, c(TRUE, TRUE, FALSE))
  expect_identical(k$visas, c(NA, NA, TRUE))
  expect_true(all(is.na(k$cellfel)))
})

test_that("skriv_katalog skriver utkast och stoppar för visas NA", {
  df <- rbind(testrad(id = "a", visas = TRUE), testrad(id = "b", visas = NA))
  df$utkast <- c(FALSE, TRUE)
  f <- tempfile(fileext = ".xlsx")
  skriv_katalog(df, f)
  k <- las_katalog(f)
  expect_identical(k$utkast, c(FALSE, TRUE))
  expect_identical(k$visas, c(TRUE, NA))
  df$utkast <- FALSE
  expect_error(skriv_katalog(df, tempfile(fileext = ".xlsx")), "visas saknas för b")
})

test_that("skriv_katalog utan kolumnen utkast fungerar som förut", {
  df <- rbind(testrad(id = "a", visas = TRUE), testrad(id = "b", visas = FALSE))
  expect_false("utkast" %in% names(df))
  f <- tempfile(fileext = ".xlsx")
  skriv_katalog(df, f)
  k <- las_katalog(f)
  expect_identical(k$visas, c(TRUE, FALSE))
  expect_identical(k$utkast, c(FALSE, FALSE))
})

test_that("skriv_katalog lämnar originalet orört när filen inte kan bytas ut", {
  skip_on_os("windows")
  mapp <- tempfile("skrivskydd"); dir.create(mapp)
  f <- file.path(mapp, "katalog.xlsx")
  skriv_katalog(testrad(id = "gammal"), f)
  fore <- readBin(f, "raw", file.size(f))
  Sys.chmod(mapp, "555")
  on.exit(Sys.chmod(mapp, "755"), add = TRUE)
  skip_if(file.access(mapp, 2) == 0, "katalogen går fortfarande att skriva (root)")
  expect_error(skriv_katalog(testrad(id = "ny"), f),
               "Kunde inte spara katalog.xlsx. Är filen öppen i Excel? Stäng den och försök igen.",
               fixed = TRUE)
  expect_identical(readBin(f, "raw", file.size(f)), fore)
})

# Katalog med a och b som den ser ut när verktyget läser den
sparmiljo <- function() {
  f <- file.path(tempfile("spara"), "katalog.xlsx")
  dir.create(dirname(f))
  df <- rbind(testrad(id = "a", titel = "A"), testrad(id = "b", titel = "B"))
  skriv_katalog(df, f)
  f
}

test_that("spara_rader ändrar bara sin rad och ser ändringar i Excel", {
  f <- sparmiljo()
  k <- las_katalog(f)
  a <- k[1, , drop = FALSE]; b <- k[2, , drop = FALSE]
  # Någon ändrar b i Excel
  hand <- k; hand$titel[2] <- "B ändrad i Excel"
  skriv_katalog(hand, f)
  a$titel <- "A ny"
  spara_rader(f, a, list(k[1, , drop = FALSE]))
  efter <- las_katalog(f)
  expect_identical(efter$titel, c("A ny", "B ändrad i Excel"))
  b$titel <- "B från verktyget"
  expect_error(spara_rader(f, b, list(k[2, , drop = FALSE])), class = "fiskkartor_konflikt")
  expect_identical(las_katalog(f)$titel, c("A ny", "B ändrad i Excel"))
})

test_that("spara_rader byter id på ett utkast utan att lämna en kopia", {
  f <- sparmiljo()
  x <- testrad(id = "x", visas = NA); x$utkast <- TRUE
  spara_rader(f, x, list(NULL))
  k <- las_katalog(f)
  expect_identical(k$id, c("a", "b", "x"))
  expect_identical(k$utkast, c(FALSE, FALSE, TRUE))
  y <- k[3, , drop = FALSE]; y$id <- "y"
  spara_rader(f, y, list(k[3, , drop = FALSE]))
  expect_identical(las_katalog(f)$id, c("a", "b", "y"))
  z <- testrad(id = "a")
  expect_error(spara_rader(f, z, list(NULL)), "Id a finns redan", class = "fiskkartor_dubblett")
  nya <- rbind(testrad(id = "n"), testrad(id = "n"))
  expect_error(spara_rader(f, nya, list(NULL, NULL)), class = "fiskkartor_dubblett")
  expect_identical(las_katalog(f)$id, c("a", "b", "y"))
})

test_that("ta_bort_rader tar bort sina rader och lämnar de andra som de stod", {
  f <- sparmiljo()
  x <- testrad(id = "x", visas = NA); x$utkast <- TRUE
  spara_rader(f, x, list(NULL))
  k <- las_katalog(f)
  # Någon ändrar b i Excel efter att raderna lästes; den ändringen står kvar.
  hand <- k; hand$titel[2] <- "B ändrad i Excel"
  skriv_katalog(hand, f)
  ta_bort_rader(f, list(k[3, , drop = FALSE], k[1, , drop = FALSE]))
  efter <- las_katalog(f)
  expect_identical(efter$id, "b")
  expect_identical(efter$titel, "B ändrad i Excel")
  expect_false(any(grepl("^x;", readLines(file.path(dirname(f), "katalog.csv"), encoding = "UTF-8"))))
  # En rad som har ändrats sedan den lästes tas inte bort.
  expect_error(ta_bort_rader(f, list(k[2, , drop = FALSE])), class = "fiskkartor_konflikt")
  expect_identical(las_katalog(f)$id, "b")
  ta_bort_rader(f, list(efter[1, , drop = FALSE]))
  expect_equal(nrow(las_katalog(f)), 0L)
})

test_that("spara_rader håller katalog.csv i takt", {
  f <- sparmiljo()
  spara_rader(f, testrad(id = "ny", titel = "Ny karta"), list(NULL))
  csv <- readLines(file.path(dirname(f), "katalog.csv"), encoding = "UTF-8", warn = FALSE)
  expect_true(any(grepl("^ny;Ny karta;", csv)))
})

test_that("spara_rader rör inte en annan rads trasiga cell", {
  f <- sparmiljo()
  k <- las_katalog(f)
  hand <- k; hand$visas <- c("kanske", "ja")
  writexl::write_xlsx(list(katalog = transform(hand[, KATALOG_KOLUMNER], visas = c("kanske", "ja"))), f)
  k <- las_katalog(f)
  b <- k[2, , drop = FALSE]; b$titel <- "B ny"
  spara_rader(f, b, list(k[2, , drop = FALSE]))
  expect_match(las_katalog(f)$cellfel[1], "kanske")
})

test_that("spara_rader låter en annan rads tomma visas vara kvar", {
  f <- sparmiljo()
  k <- las_katalog(f)
  tab <- k[, KATALOG_KOLUMNER]
  tab$visas <- c("ja", NA)
  writexl::write_xlsx(list(katalog = tab), f)
  k <- las_katalog(f)
  expect_match(k$cellfel[2], "visas saknas")
  a <- k[1, , drop = FALSE]; a$titel <- "A ny"
  spara_rader(f, a, list(k[1, , drop = FALSE]))
  efter <- las_katalog(f)
  expect_identical(efter$titel, c("A ny", "B"))
  expect_match(efter$cellfel[2], "visas saknas")
  # Den egna raden med tom visas stoppas däremot
  b <- k[2, , drop = FALSE]
  expect_error(spara_rader(f, b, list(k[2, , drop = FALSE])), "visas saknas för b")
})

test_that("spara_rader vägrar en katalog.xlsx med flera blad och lämnar filen orörd", {
  f <- sparmiljo()
  k <- las_katalog(f)
  writexl::write_xlsx(list(katalog = .katalogtabell(k), anteckningar = data.frame(text = "egna anteckningar")), f)
  fore <- unname(tools::md5sum(f))
  a <- k[1, , drop = FALSE]
  a$titel <- "A ny"
  expect_error(spara_rader(f, a, list(k[1, , drop = FALSE])),
               "katalog.xlsx har flera blad. Verktyget kan bara spara ett blad; flytta de andra till en egen fil.",
               fixed = TRUE)
  expect_identical(unname(tools::md5sum(f)), fore)
  expect_identical(readxl::excel_sheets(f), c("katalog", "anteckningar"))
})
