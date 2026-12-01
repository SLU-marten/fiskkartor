# En kopia av paketets kodmappar i en temporär mapp, så att testet aldrig rör det riktiga paketet.
kopiera_paket <- function(env = parent.frame()) {
  rot <- withr::local_tempdir(.local_envir = env)
  kalla <- file.path(rot, "publicering")
  dir.create(file.path(kalla, "R"), recursive = TRUE)
  dir.create(file.path(kalla, "inst", "redigera", "assets"), recursive = TRUE)
  writeLines(c("Package: fiskkartor", "Version: 0.1.0", "Imports: terra, sf"), file.path(kalla, "DESCRIPTION"))
  writeLines("exportPattern(\"^[[:alpha:]]+\")", file.path(kalla, "NAMESPACE"))
  writeLines("f <- function() 1", file.path(kalla, "R", "a.R"))
  writeLines("<html></html>", file.path(kalla, "inst", "redigera", "redigera.html"))
  writeLines("x", file.path(kalla, "inst", "redigera", "assets", "app.js"))
  kalla
}

test_that("behover_installeras ändras när koden ändras", {
  kalla <- kopiera_paket()
  stamp <- withr::local_tempfile(fileext = ".txt")
  # Paketet är installerat, men ingen hash är sparad: installera.
  expect_true(.behover_installeras(kalla, stamp = stamp, installerat = TRUE))
  .spara_installerad(kalla, stamp = stamp)
  expect_false(.behover_installeras(kalla, stamp = stamp, installerat = TRUE))
  writeLines("f <- function() 2", file.path(kalla, "R", "a.R"))
  expect_true(.behover_installeras(kalla, stamp = stamp, installerat = TRUE))
})

test_that("behover_installeras är sant när paketet saknas, även med sparad hash", {
  kalla <- kopiera_paket()
  stamp <- withr::local_tempfile(fileext = ".txt")
  .spara_installerad(kalla, stamp = stamp)
  expect_true(.behover_installeras(kalla, stamp = stamp, installerat = FALSE))
})

test_that("behover_installeras märker ändrad DESCRIPTION, NAMESPACE, inst och nya filer", {
  kalla <- kopiera_paket()
  stamp <- withr::local_tempfile(fileext = ".txt")
  .spara_installerad(kalla, stamp = stamp)
  for (andra in list(
    function() writeLines("Version: 0.2.0", file.path(kalla, "DESCRIPTION")),
    function() writeLines("export(f)", file.path(kalla, "NAMESPACE")),
    function() writeLines("y", file.path(kalla, "inst", "redigera", "assets", "app.js")),
    function() writeLines("z", file.path(kalla, "R", "ny.R"))
  )) {
    .spara_installerad(kalla, stamp = stamp)
    expect_false(.behover_installeras(kalla, stamp = stamp, installerat = TRUE))
    andra()
    expect_true(.behover_installeras(kalla, stamp = stamp, installerat = TRUE))
  }
})

test_that("behover_installeras ignorerar tests och oförändrade filer med nya tidsstämplar", {
  kalla <- kopiera_paket()
  stamp <- withr::local_tempfile(fileext = ".txt")
  .spara_installerad(kalla, stamp = stamp)
  dir.create(file.path(kalla, "tests"))
  writeLines("test", file.path(kalla, "tests", "t.R"))
  Sys.setFileTime(file.path(kalla, "R", "a.R"), Sys.time() + 3600)
  expect_false(.behover_installeras(kalla, stamp = stamp, installerat = TRUE))
})

test_that("spara_installerad skapar stampelns mapp", {
  kalla <- kopiera_paket()
  stamp <- file.path(withr::local_tempdir(), "cache", "installerad.txt")
  .spara_installerad(kalla, stamp = stamp)
  expect_true(file.exists(stamp))
})

test_that("saknade_paket listar CRAN-beroenden som inte finns", {
  kalla <- kopiera_paket()
  expect_equal(.saknade_paket(kalla, finns = function(p) p == "sf"), "terra")
  expect_equal(.saknade_paket(kalla, finns = function(p) TRUE), character())
})

test_that("standardkontrollen av installerat paket ser skillnad på paket som finns och saknas", {
  expect_false(.fiskkartor_installerat("finnsinteettpaketalls"))
  expect_true(.fiskkartor_installerat("stats"))
  # Utan paket ska behover_installeras vara sant även när hashen stämmer (ny R-version, tomt bibliotek).
  kalla <- kopiera_paket()
  stamp <- withr::local_tempfile(fileext = ".txt")
  .spara_installerad(kalla, stamp = stamp)
  expect_true(.behover_installeras(kalla, stamp = stamp, installerat = .fiskkartor_installerat("finnsinteettpaketalls")))
})

test_that("stampeln gäller ett bibliotek och en R-version", {
  kalla <- kopiera_paket()
  stamp <- withr::local_tempfile(fileext = ".txt")
  lib1 <- withr::local_tempdir(); lib2 <- withr::local_tempdir()
  .spara_installerad(kalla, stamp = stamp, bibliotek = lib1)
  expect_false(.behover_installeras(kalla, stamp = stamp, installerat = TRUE, bibliotek = lib1))
  expect_true(.behover_installeras(kalla, stamp = stamp, installerat = TRUE, bibliotek = lib2))
  # Samma hash och bibliotek men stampeln från en annan R-version.
  rader <- readLines(stamp)
  writeLines(c(rader[1:2], "3.0.0"), stamp)
  expect_true(.behover_installeras(kalla, stamp = stamp, installerat = TRUE, bibliotek = lib1))
})

test_that("ta_bort_last tar bara bort en gammal 00LOCK-mapp", {
  lib <- withr::local_tempdir()
  expect_equal(.ta_bort_last(lib), "ingen")
  last <- file.path(lib, "00LOCK-publicering")
  dir.create(file.path(last, "fiskkartor"), recursive = TRUE)
  # Nyss skapad: en annan installation pågår, låset får inte tas bort.
  expect_equal(.ta_bort_last(lib), "pagar")
  expect_true(dir.exists(last))
  Sys.setFileTime(last, Sys.time() - 3600)
  expect_equal(.ta_bort_last(lib), "borttagen")
  expect_false(dir.exists(last))
})

test_that("bibliotek_skrivbart provar genom att skapa en mapp och städar efter sig", {
  lib <- withr::local_tempdir()
  expect_true(.bibliotek_skrivbart(lib))
  expect_length(list.files(lib, all.files = TRUE, no.. = TRUE), 0)
  expect_false(.bibliotek_skrivbart(file.path(lib, "finns", "inte")))
})

test_that("bibliotek_skrivbart ser en skrivskyddad mapp", {
  skip_on_os("windows")
  skip_if(Sys.info()[["user"]] == "root", "root kan skriva överallt")
  lib <- withr::local_tempdir()
  Sys.chmod(lib, "555"); on.exit(Sys.chmod(lib, "755"), add = TRUE)
  skip_if(dir.create(file.path(lib, "x"), showWarnings = FALSE), "mappen är skrivbar trots chmod")
  expect_false(.bibliotek_skrivbart(lib))
})

test_that("fiskkartor_installerat söker bara i angivet bibliotek", {
  lib <- withr::local_tempdir()
  # testthat finns i R:s bibliotek men inte i den tomma mappen (R:s basepaket hittas alltid).
  expect_true(.fiskkartor_installerat("testthat"))
  expect_false(.fiskkartor_installerat("testthat", bibliotek = lib))
  expect_true(.fiskkartor_installerat("testthat", bibliotek = dirname(find.package("testthat"))))
})

test_that("startfilen kör skriptet med source(), så att skriptet kan bytas ut medan verktyget kör", {
  bat <- test_path("..", "..", "..", "Redigera fiskkartor.bat")
  skip_if_not(file.exists(bat))
  rader <- readLines(bat, warn = FALSE)
  expect_true(any(grepl("FISKKARTOR_START=%~dp0verktyg\\starta-redigering.R", rader, fixed = TRUE)))
  expect_true(any(grepl("-e \"source(Sys.getenv('FISKKARTOR_START'), encoding = 'UTF-8')\"", rader, fixed = TRUE)))
  expect_false(any(grepl("\"%RSCRIPT%\" \"%~dp0verktyg", rader, fixed = TRUE)))
  # Det som körs sist står i ett block som slutar med exit, så att cmd aldrig läser vidare i en ny fil.
  sista <- tail(rader[nzchar(trimws(rader))], 2)
  expect_identical(trimws(sista), c("exit /b 0", ")"))
})

test_that("ett skript som läses in med source() är inte låst medan det kör (Windows)", {
  skip_on_os(c("linux", "mac", "solaris"))
  skript <- withr::local_tempfile(fileext = ".R")
  writeLines('cat(file.remove(Sys.getenv("FISKKARTOR_START")))', skript)
  rscript <- file.path(R.home("bin"), "Rscript.exe")
  withr::local_envvar(FISKKARTOR_START = skript)
  ut <- system2(rscript, c("-e", shQuote("source(Sys.getenv('FISKKARTOR_START'), encoding = 'UTF-8')")),
                stdout = TRUE, stderr = TRUE)
  expect_identical(trimws(ut[length(ut)]), "TRUE")
  expect_false(file.exists(skript))
})
