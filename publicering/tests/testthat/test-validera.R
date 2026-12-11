test_that("en giltig rad ger inga fel", {
  expect_identical(validera_rad(testrad(), testfilrot()), character(0))
})

test_that("saknad kontakt ger felet kontakt saknas", {
  fel <- validera_rad(testrad(kontakt = NA_character_), testfilrot())
  expect_match(fel, "kontakt saknas", all = FALSE)
})

test_that("en fil som inte finns ger felet hittar inte filen med sökvägen", {
  rot <- testfilrot()
  fel <- validera_rad(testrad(fil_klassad = "NMK Ryssja/Saknas_västkust.tif"), rot)
  expect_match(fel, "hittar inte filen", all = FALSE)
  expect_match(fel, file.path(rot, "NMK Ryssja/Saknas_västkust.tif"), fixed = TRUE, all = FALSE)
})

test_that("ett id med mellanslag och versaler underkänns", {
  fel <- validera_rad(testrad(id = "Torsk 1"), testfilrot())
  expect_match(fel, "id får bara innehålla", all = FALSE)
})

test_that("en dold rad utan filer valideras inte", {
  rad <- testrad(visas = FALSE, fil_klassad = NA_character_, kontakt = NA_character_)
  expect_identical(validera_rad(rad, testfilrot()), character(0))
})

test_that("en synlig rad utan någon fil underkänns", {
  fel <- validera_rad(testrad(fil_klassad = NA_character_), testfilrot())
  expect_match(fel, "fil_klassad saknas", all = FALSE)
})

test_that("en kontinuerlig karta utan klassad fil godkänns", {
  rot <- testfilrot()
  file.copy(testraster(seq(0, 1, length.out = 400), typ = "FLT4S", nodata = NaN), file.path(rot, "sannolikhet.tif"))
  rad <- testrad(fil_klassad = NA_character_, fil_kontinuerlig = "sannolikhet.tif")
  expect_identical(validera_rad(rad, rot), character(0))
})

test_that("skala_kalla får bara vara 1 eller 1000", {
  fel <- validera_rad(testrad(skala_kalla = "100"), testfilrot())
  expect_match(fel, "skala_kalla", all = FALSE)
})

test_that("PanBalticScope-klasser med ofärgad nolla tolkas", {
  k <- tolka_klasser("0=Ej viktigt område;5=Viktigt;10=Mycket viktigt", "0")
  expect_equal(nrow(k), 3)
  expect_identical(k$varde, c(0L, 5L, 10L))
  expect_identical(k$namn, c("Ej viktigt område", "Viktigt", "Mycket viktigt"))
  expect_identical(k$farg, c(FALSE, TRUE, TRUE))
})

test_that("tomma klasser ger standardklasserna", {
  k <- tolka_klasser(NA_character_)
  expect_identical(k$varde, c(5L, 10L))
  expect_identical(k$farg, c(TRUE, TRUE))
})

test_that("klasser som inte går att tolka ger ett tydligt fel", {
  expect_error(tolka_klasser("5 Viktigt;10=Mycket viktigt"), "Kan inte tolka klasserna")
})

test_that("källfiler med NFD-namn på disken hittas", {
  rot <- tempfile("nfd")
  dir.create(file.path(rot, stringi::stri_trans_nfd("NMK Trål")), recursive = TRUE)
  file.copy(testraster(c(5, 10)), file.path(rot, stringi::stri_trans_nfd("NMK Trål"), stringi::stri_trans_nfd("Gädda_uppväxt.tif")))
  expect_identical(validera_rad(testrad(fil_klassad = "NMK Trål/Gädda_uppväxt.tif"), rot), character(0))
})

test_that("validera_rad rapporterar ett utkasts fel", {
  rad <- testrad(visas = NA, citering = NA_character_)
  rad$utkast <- TRUE
  expect_match(validera_rad(rad, tempdir()), "citering saknas", all = FALSE)
})

test_that("en sökväg med .. underkänns utan att filen letas upp", {
  rot <- testfilrot()
  writeLines("x", file.path(dirname(rot), "utanfor.tif"))
  for (p in c("../utanfor.tif", "a/../../utanfor.tif", "a\\..\\..\\x.tif", "C:/a/../x.tif", "//server/delad/../x.tif")) {
    fel <- validera_rad(testrad(fil_klassad = p), rot)
    expect_true(any(grepl(sprintf("fil_klassad: sökvägen %s får inte innehålla '..'", p), fel, fixed = TRUE)), info = p)
    expect_false(any(grepl("hittar inte filen", fel, fixed = TRUE)), info = p)
    fel <- validera_rad(testrad(fil_kontinuerlig = p), rot)
    expect_true(any(grepl("fil_kontinuerlig: sökvägen", fel, fixed = TRUE)), info = p)
  }
  expect_identical(validera_rad(testrad(fil_klassad = "./Torsk större än 20 cm_uppväxt.tif"), rot), character(0))
  expect_true(.sakert_relativ("NMK Trål/a..b.tif"))
})

test_that("en hel sökväg till en .tif var som helst godtas, och annat än .tif underkänns", {
  rot <- testfilrot()
  annan <- file.path(withr::local_tempdir(), "Server", "Torsk lek.tif")
  dir.create(dirname(annan))
  file.copy(testraster(c(5, 10)), annan)
  expect_identical(validera_rad(testrad(fil_klassad = annan), rot), character(0))
  expect_identical(validera_rad(testrad(fil_klassad = annan), NA_character_), character(0))
  expect_identical(validera_rad(testrad(fil_klassad = gsub("/", "\\\\", annan)), ""), character(0))
  fel <- validera_rad(testrad(fil_klassad = sub("\\.tif$", ".png", annan)), rot)
  expect_true(any(grepl("är inte en .tif- eller .tiff-fil", fel, fixed = TRUE)))
  fel <- validera_rad(testrad(fil_klassad = file.path(dirname(annan), "Saknas.tif")), rot)
  expect_true(any(grepl(paste("hittar inte filen", file.path(dirname(annan), "Saknas.tif")), fel, fixed = TRUE)))
})

test_that("en relativ sökväg utan filrot hittas inte, och saknas_ok godtar en fil som saknas", {
  fel <- validera_rad(testrad(), NA_character_)
  expect_true(any(grepl("hittar inte filen Torsk", fel, fixed = TRUE)))
  expect_identical(validera_rad(testrad(), NA_character_, saknas_ok = TRUE), character(0))
  expect_identical(validera_rad(testrad(fil_klassad = "/finns/inte.tif"), testfilrot(), saknas_ok = TRUE), character(0))
  # .. och fel filtyp underkänns ändå.
  expect_true(length(validera_rad(testrad(fil_klassad = "../x.tif"), testfilrot(), saknas_ok = TRUE)) > 0)
  expect_true(length(validera_rad(testrad(fil_klassad = "x.png"), testfilrot(), saknas_ok = TRUE)) > 0)
})

test_that(".kallsokvag hittar NFD-namn också under en hel sökväg", {
  rot <- normalizePath(withr::local_tempdir(), winslash = "/")
  dir.create(file.path(rot, stringi::stri_trans_nfd("Trål")))
  fil <- file.path(rot, stringi::stri_trans_nfd("Trål"), stringi::stri_trans_nfd("Gädda.tif"))
  writeLines("x", fil)
  hittad <- .kallsokvag(NA_character_, file.path(rot, "Trål", "Gädda.tif"))
  expect_true(file.exists(hittad))
  expect_true(.kalla_finns(hittad))
  expect_false(.kalla_finns(rot))
  expect_identical(.kallsokvag(NA_character_, "relativ.tif"), NA_character_)
  expect_identical(.kallsokvag(rot, NA_character_), NA_character_)
  expect_true(.ar_absolut("C:\\a\\b.tif"))
  expect_true(.ar_absolut("//server/delad/b.tif"))
  expect_false(.ar_absolut("C:b.tif"))
  expect_false(.ar_absolut("NMK Trål/b.tif"))
})
