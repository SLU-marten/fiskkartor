test_that("sammanfatta_falt räknar värden", {
  df <- rbind(
    testrad(id = "a", livsmiljo = "Demersal (bottennära)"),
    testrad(id = "b", livsmiljo = "Demersal (bottennära)"),
    testrad(id = "c", livsmiljo = NA_character_)
  )
  s <- sammanfatta_falt(df, c("a", "b", "c"))
  expect_false(any(c("id", "titel", "fil_klassad", "fil_kontinuerlig") %in% names(s)))
  expect_equal(nrow(s$livsmiljo), 2)
  expect_equal(s$livsmiljo$varde[1], "Demersal (bottennära)")
  expect_equal(s$livsmiljo$antal, c(2L, 1L))
  expect_true(is.na(s$livsmiljo$varde[2]))
})

test_that("andra_flera ändrar bara angivna fält och listar ändringarna", {
  df <- rbind(
    testrad(id = "a", citering = "Gammal", kontakt = "x@slu.se"),
    testrad(id = "b", citering = "Gammal", kontakt = "x@slu.se"),
    testrad(id = "c", citering = "Ny referens", kontakt = "x@slu.se")
  )
  r <- andra_flera(df, c("a", "b", "c"), list(citering = "Ny referens", kontakt = ""))
  expect_equal(r$df$citering, rep("Ny referens", 3))
  expect_equal(r$df$kontakt, rep("x@slu.se", 3))
  expect_equal(nrow(r$andringar), 2)
  expect_equal(r$andringar$id, c("a", "b"))
  expect_equal(unique(r$andringar$falt), "citering")
  expect_equal(r$andringar$fore, c("Gammal", "Gammal"))
  expect_equal(r$andringar$efter, c("Ny referens", "Ny referens"))
})

test_that("andra_flera behåller kolumnens typ", {
  df <- rbind(testrad(id = "a", ar = 2021L), testrad(id = "b", ar = 2020L))
  r <- andra_flera(df, c("a", "b"), list(ar = "2022"))
  expect_identical(r$df$ar, c(2022L, 2022L))
  expect_equal(r$andringar$efter, c("2022", "2022"))
  expect_error(andra_flera(df, "a", list(ar = "2022,5")), "ar måste vara ett heltal")
})

test_that("andra_flera vägrar titel och filer", {
  df <- rbind(testrad(id = "a"), testrad(id = "b"))
  expect_error(andra_flera(df, c("a", "b"), list(titel = "x")),
               "Fältet titel kan bara ändras en karta i taget", fixed = TRUE)
  expect_error(andra_flera(df, c("a", "b"), list(fil_klassad = "x.tif")),
               "Fältet fil_klassad kan bara ändras en karta i taget", fixed = TRUE)
})

test_that("andra_flera ändrar inte visas för utkast", {
  df <- rbind(testrad(id = "a", visas = FALSE), testrad(id = "b", visas = NA))
  df$utkast <- c(FALSE, TRUE)
  r <- andra_flera(df, c("a", "b"), list(visas = "ja"))
  expect_identical(r$df$visas, c(TRUE, NA))
  expect_identical(r$df$utkast, c(FALSE, TRUE))
  expect_equal(r$andringar$id, "a")
  expect_equal(r$utkast, "b")
})

test_that("andra_flera ändrar andra fält i utkast", {
  df <- rbind(testrad(id = "a"), testrad(id = "b", visas = NA))
  df$utkast <- c(FALSE, TRUE)
  r <- andra_flera(df, c("a", "b"), list(citering = "Ny"))
  expect_equal(r$df$citering, c("Ny", "Ny"))
  expect_identical(r$df$utkast, c(FALSE, TRUE))
  expect_identical(r$utkast, character(0))
})

test_that("andra_flera vägrar visas = utkast", {
  df <- rbind(testrad(id = "a"), testrad(id = "b"))
  expect_error(andra_flera(df, c("a", "b"), list(visas = "utkast")), "ja eller nej", fixed = TRUE)
})
