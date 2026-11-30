# Städningen av cachen när verktyget startar: avslutade jobb äldre än 7 dagar och förhandsvisningar
# som inte använts på 30 dagar tas bort.

gammal <- function(sokvag, dagar) {
  for (f in list.files(sokvag, full.names = TRUE, recursive = TRUE)) {
    Sys.setFileTime(f, Sys.time() - dagar * 86400)
  }
}

ett_jobb <- function(cache, id, tillstand, dagar, pid = NULL) {
  dir <- file.path(.jobbmapp(cache), id)
  dir.create(dir, recursive = TRUE)
  .skriv_status(dir, "publicera", tillstand)
  writeLines("{}", file.path(dir, "arg.json"))
  if (!is.null(pid)) writeLines(as.character(pid), file.path(dir, "pid"))
  gammal(dir, dagar)
  dir
}

en_visning <- function(cache, nyckel, dagar, kalla_dagar = dagar) {
  dir <- file.path(cache, "forhandsvisning", nyckel)
  dir.create(dir, recursive = TRUE)
  writeLines("tif", file.path(dir, "radata.tif"))
  gammal(dir, dagar)
  writeLines("{}", file.path(dir, "kalla.json"))
  Sys.setFileTime(file.path(dir, "kalla.json"), Sys.time() - kalla_dagar * 86400)
  dir
}

test_that("stada_cache tar bort gamla avslutade jobb och behåller pågående och nya", {
  cache <- tempfile("cache")
  gammalt_klart <- ett_jobb(cache, "20261101-100000-aaaaaa", "klar", 8)
  gammalt_fel <- ett_jobb(cache, "20261101-100000-bbbbbb", "fel", 30)
  nytt_klart <- ett_jobb(cache, "20261129-100000-cccccc", "klar", 2)
  gammalt_pagar_levande <- ett_jobb(cache, "20261101-100000-dddddd", "pagar", 20, pid = Sys.getpid())
  gammalt_pagar_dott <- ett_jobb(cache, "20261101-100000-eeeeee", "pagar", 20, pid = 999999L)
  olasbart <- file.path(.jobbmapp(cache), "20261101-100000-ffffff")
  dir.create(olasbart)
  writeLines("inte json", file.path(olasbart, "status.json"))
  gammal(olasbart, 10)

  r <- stada_cache(cache)
  expect_false(dir.exists(gammalt_klart))
  expect_false(dir.exists(gammalt_fel))
  expect_true(dir.exists(nytt_klart))
  expect_true(dir.exists(gammalt_pagar_levande))
  expect_false(dir.exists(gammalt_pagar_dott))
  expect_false(dir.exists(olasbart))
  expect_equal(r$jobb, 4L)
})

test_that("stada_cache tar bort förhandsvisningar som inte använts på 30 dagar", {
  cache <- tempfile("cache")
  gammal_visning <- en_visning(cache, "0123456789abcdef", 31)
  ny_visning <- en_visning(cache, "1123456789abcdef", 3)
  anvand_nyss <- en_visning(cache, "2123456789abcdef", 60, kalla_dagar = 1)
  r <- stada_cache(cache)
  expect_false(dir.exists(gammal_visning))
  expect_true(dir.exists(ny_visning))
  expect_true(dir.exists(anvand_nyss))
  expect_equal(r$forhandsvisningar, 1L)
})

test_that("stada_cache klarar en cache som inte finns", {
  r <- stada_cache(tempfile("finns-inte"))
  expect_equal(r, list(jobb = 0L, forhandsvisningar = 0L))
})
