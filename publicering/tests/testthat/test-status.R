# Miljö: en karta publicerad i en lokal mapp. `webb` är kartorna som de ser ut på grenen.
statusmiljo <- function(rad = testrad()) {
  filrot <- testfilrot()
  rad$fil_klassad <- "Torsk större än 20 cm_uppväxt.tif"
  mal <- mal_lokal(tempfile("data"))
  publicera_rad_test <- .publicera_rad(rad, list(), filrot, mal, as.Date("2026-11-25"))
  lokalt <- publicera_rad_test$kartor
  fil <- file.path(filrot, rad$fil_klassad)
  list(df = rad, filrot = filrot, lokalt = lokalt, webb = lokalt,
       hashar = kallhash(fil, cache = withr::local_tempfile(fileext = ".json", .local_envir = parent.frame())))
}

status_av <- function(m, ...) {
  for (k in names(list(...))) m[k] <- list(list(...)[[k]])
  res <- karta_status(m$df, m$lokalt, m$webb, m$hashar, m$filrot)
  res$status
}

test_that("status utkast", {
  m <- statusmiljo()
  m$df$utkast <- TRUE
  m$df$visas <- NA
  expect_equal(status_av(m), "utkast")
})

test_that("status fel", {
  m <- statusmiljo()
  m$df$titel <- NA_character_
  res <- karta_status(m$df, m$lokalt, m$webb, m$hashar, m$filrot)
  expect_equal(res$status, "fel")
  expect_match(res$fel[[1]], "titel saknas")
})

test_that("status dold för en dold rad utan filer som aldrig publicerats", {
  df <- testrad(id = "dold-1", visas = FALSE, fil_klassad = NA_character_)
  res <- karta_status(df, list(), list(), character(0), NA_character_)
  expect_equal(res$status, "dold")
  expect_length(res$fel[[1]], 0)
})

test_that("status kontrolleras när källfilens hash inte är beräknad än", {
  m <- statusmiljo()
  expect_equal(status_av(m, hashar = character(0)), "kontrolleras")
})

test_that("en publicerad karta vars original inte hittas är publicerad, inte kontrolleras eller fel", {
  m <- statusmiljo()
  res <- karta_status(m$df, m$lokalt, m$webb, character(0), NA_character_)
  expect_equal(res$status, "publicerad")
  expect_length(res$fel[[1]], 0)
  m$df$titel <- "En ny titel"
  expect_equal(status_av(m, filrot = NA_character_, hashar = character(0)), "andrad")
  # En karta som inte är publicerad behöver sin fil.
  res <- karta_status(m$df, list(), list(), character(0), NA_character_)
  expect_equal(res$status, "fel")
  expect_match(res$fel[[1]], "hittar inte filen", all = FALSE)
})

test_that("en ny kontinuerlig fil som inte hittas ger andrad för en publicerad karta", {
  m <- statusmiljo()
  m$df$fil_kontinuerlig <- "/finns/inte/kontinuerlig.tif"
  expect_equal(status_av(m), "andrad")
})

test_that("status andrad för ny text", {
  m <- statusmiljo()
  m$df$titel <- "En ny titel"
  expect_equal(status_av(m), "andrad")
  m <- statusmiljo()
  expect_equal(status_av(m, lokalt = list()), "andrad")
})

test_that("status andrad för ny källfil", {
  m <- statusmiljo()
  m$hashar[] <- strrep("a", 64)
  expect_equal(status_av(m), "andrad")
})

test_that("status inte_skickad", {
  m <- statusmiljo()
  expect_equal(status_av(m, webb = list()), "inte_skickad")
  m <- statusmiljo()
  m$webb[[1]]$aktuellVersion <- 0L
  expect_equal(status_av(m), "inte_skickad")
})

test_that("status dold", {
  m <- statusmiljo()
  m$df$visas <- FALSE
  m$lokalt[[1]]$visas <- FALSE
  m$webb <- m$lokalt
  expect_equal(status_av(m), "dold")
})

test_that("status publicerad", {
  m <- statusmiljo()
  res <- karta_status(m$df, m$lokalt, m$webb, m$hashar, m$filrot)
  expect_equal(res$status, "publicerad")
  expect_equal(res$id, m$df$id)
  expect_true(is.list(res$fel))
})

test_that("en dold publicerad karta väntar inte på källfilens hash och reagerar inte på den", {
  m <- statusmiljo()
  m$df$visas <- FALSE
  m$lokalt[[1]]$visas <- FALSE
  m$webb <- m$lokalt
  m$hashar[] <- NA_character_
  expect_equal(status_av(m), "dold")
  expect_equal(status_av(m, filrot = NA_character_, hashar = character(0)), "dold")
  m$hashar[] <- strrep("a", 64)
  expect_equal(status_av(m), "dold")
  # visas jämförs fortfarande: inte skickad, och en publicerad post som fortfarande visas
  expect_equal(status_av(m, webb = list()), "inte_skickad")
  m2 <- statusmiljo()
  m2$df$visas <- FALSE
  m2$hashar[] <- NA_character_
  expect_equal(status_av(m2), "andrad")
})

test_that("en dold publicerad karta jämförs bara på visas, inte på texten", {
  m <- statusmiljo()
  m$df$visas <- FALSE
  m$lokalt[[1]]$visas <- FALSE
  m$webb <- m$lokalt
  # publicera() ändrar aldrig texten i en dold karta, så en ändrad text får inte ge andrad
  m$df$citering <- "Ändrad citering 2026"
  expect_equal(status_av(m), "dold")
  expect_equal(status_av(m, webb = list()), "inte_skickad")
})

test_that("en publicerad kontinuerlig karta utan klassad fil är publicerad", {
  filrot <- testfilrot()
  file.copy(testraster(seq(0.001, 0.02, length.out = 400), typ = "FLT4S", nodata = NaN), file.path(filrot, "sannolikhet.tif"))
  rad <- testrad(fil_klassad = NA_character_, fil_kontinuerlig = "sannolikhet.tif")
  lokalt <- .publicera_rad(rad, list(), filrot, mal_lokal(tempfile("data")), as.Date("2026-11-25"))$kartor
  hashar <- kallhash(file.path(filrot, "sannolikhet.tif"), cache = withr::local_tempfile(fileext = ".json"))
  res <- karta_status(rad, lokalt, lokalt, hashar, filrot)
  expect_equal(res$status, "publicerad")
})
