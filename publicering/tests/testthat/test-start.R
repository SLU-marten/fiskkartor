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
