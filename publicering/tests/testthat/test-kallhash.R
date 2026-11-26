skriv_kallfil <- function(bytes = 1:10) {
  f <- withr::local_tempfile(fileext = ".tif", .local_envir = parent.frame())
  writeBin(as.raw(bytes), f)
  f
}

test_that("kallhash räknar en gång och använder cachen sedan", {
  f <- skriv_kallfil()
  cache <- withr::local_tempfile(fileext = ".json")
  n <- 0
  local_mocked_bindings(.sha256_fil = function(fil) {
    n <<- n + 1
    digest::digest(file = fil, algo = "sha256")
  })
  h1 <- kallhash(f, cache = cache)
  h2 <- kallhash(f, cache = cache)
  expect_equal(n, 1)
  expect_identical(h1, h2)
  expect_match(unname(h1), "^[0-9a-f]{64}$")
})

test_that("kallhash räknar om när filen ändras", {
  f <- skriv_kallfil(1:10)
  cache <- withr::local_tempfile(fileext = ".json")
  h1 <- kallhash(f, cache = cache)
  writeBin(as.raw(1:20), f)
  h2 <- kallhash(f, cache = cache)
  expect_false(identical(unname(h1), unname(h2)))
  expect_equal(unname(h2), digest::digest(file = f, algo = "sha256"))
})

test_that("kallhash ger NA för en fil som saknas och skriver ingen post för den", {
  finns <- skriv_kallfil()
  saknas <- file.path(dirname(finns), "saknas.tif")
  cache <- withr::local_tempfile(fileext = ".json")
  h <- kallhash(c(saknas, finns), cache = cache)
  expect_true(is.na(unname(h[1])))
  expect_false(is.na(unname(h[2])))
  post <- jsonlite::fromJSON(cache, simplifyVector = FALSE)
  expect_length(post, 1)
  expect_false(any(grepl("saknas", names(post), fixed = TRUE)))
})

test_that("kallhash med bara_cache räknar ingenting", {
  f <- skriv_kallfil()
  ny <- skriv_kallfil(1:3)
  cache <- withr::local_tempfile(fileext = ".json")
  h1 <- kallhash(f, cache = cache)
  n <- 0
  local_mocked_bindings(.sha256_fil = function(fil) {
    n <<- n + 1
    digest::digest(file = fil, algo = "sha256")
  })
  h <- kallhash(c(f, ny), cache = cache, bara_cache = TRUE)
  expect_equal(n, 0)
  expect_identical(unname(h[1]), unname(h1))
  expect_true(is.na(unname(h[2])))
})

test_that("kallhash skapar cachemappen vid behov", {
  f <- skriv_kallfil()
  cache <- file.path(withr::local_tempdir(), "a", "b", "kallhash.json")
  kallhash(f, cache = cache)
  expect_true(file.exists(cache))
})

test_that(".cachefil ligger i den angivna cachemappen", {
  mapp <- withr::local_tempdir()
  expect_equal(.cachefil(mapp), file.path(mapp, "kallhash.json"))
})

test_that("kallhash behåller poster som en annan process skrev medan den räknade", {
  a <- skriv_kallfil(1:10)
  b <- skriv_kallfil(1:20)
  cache <- withr::local_tempfile(fileext = ".json")
  # En annan process (till exempel jobbet hasha) skriver b:s post medan a räknas.
  annan_process <- function() {
    info <- file.info(b)
    poster <- if (file.exists(cache)) jsonlite::fromJSON(cache, simplifyVector = FALSE) else list()
    poster[[normalizePath(b, winslash = "/")]] <- list(bytes = as.numeric(info$size),
                                                       mtime = sprintf("%.6f", as.numeric(info$mtime)),
                                                       sha256 = digest::digest(file = b, algo = "sha256"))
    writeLines(as.character(jsonlite::toJSON(poster, auto_unbox = TRUE, digits = NA)), cache)
  }
  local_mocked_bindings(.sha256_fil = function(fil) {
    annan_process()
    digest::digest(file = fil, algo = "sha256")
  })
  kallhash(a, cache = cache)
  local_mocked_bindings(.sha256_fil = function(fil) stop("ska inte räknas"))
  h <- kallhash(c(a, b), cache = cache, bara_cache = TRUE)
  expect_false(anyNA(h))
  expect_equal(unname(h[2]), digest::digest(file = b, algo = "sha256"))
})
