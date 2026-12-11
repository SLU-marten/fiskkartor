# Hjälpmedel: startar ett jobb utan att starta någon process och ger sökvägen till arg.json,
# så att testet kan köra kor_jobb() i testprocessen.
starta_utan_process <- function(typ, arg, mapp, ...) {
  fil <- NULL
  testthat::local_mocked_bindings(
    .starta_process = function(fil_, mapp_) { fil <<- fil_; invisible(NULL) },
    .env = parent.frame()
  )
  id <- starta_jobb(typ, arg, mapp = mapp, ...)
  list(id = id, fil = fil)
}

med_typer <- function(typer, env = parent.frame()) {
  testthat::local_mocked_bindings(
    .jobbtyp = function(typ) {
      if (is.null(typer[[typ]])) stop("Okänd jobbtyp: ", typ, call. = FALSE)
      typer[[typ]]
    },
    .env = env
  )
}

test_that("kor_jobb skriver förlopp och resultat", {
  mapp <- tempfile("jobb"); on.exit(unlink(mapp, recursive = TRUE))
  sett <- list()
  id <- NULL
  med_typer(list(prov = function(arg, framsteg) {
    framsteg(0.5, "halvvägs")
    sett[[length(sett) + 1]] <<- jobb_lage(id, mapp)
    list(summa = arg$a + arg$b)
  }))
  j <- starta_utan_process("prov", list(a = 1, b = 2), mapp)
  id <- j$id
  expect_equal(jobb_lage(j$id, mapp)$tillstand, "pagar")
  kor_jobb(j$fil)
  expect_equal(sett[[1]]$andel, 0.5)
  expect_equal(sett[[1]]$meddelande, "halvvägs")
  expect_equal(sett[[1]]$tillstand, "pagar")
  s <- jobb_lage(j$id, mapp)
  expect_equal(s$tillstand, "klar")
  expect_equal(s$id, j$id); expect_equal(s$typ, "prov")
  expect_equal(s$andel, 1)
  expect_equal(s$resultat$summa, 3)
  expect_true(file.exists(file.path(mapp, j$id, "pid")))
  expect_equal(as.integer(readLines(file.path(mapp, j$id, "pid"))), Sys.getpid())
})

test_that("framsteg kan ge ett delresultat, som står kvar tills nästa och ersätts av slutresultatet", {
  mapp <- tempfile("jobb"); on.exit(unlink(mapp, recursive = TRUE))
  sett <- list()
  id <- NULL
  med_typer(list(prov = function(arg, framsteg) {
    framsteg(0.2, "början")
    sett$fore <<- jobb_lage(id, mapp)
    framsteg(0.5, "halvvägs", list(a = "klar"))
    sett$del <<- jobb_lage(id, mapp)
    framsteg(0.7, "vidare")
    sett$kvar <<- jobb_lage(id, mapp)
    list(a = "klar", b = "klar")
  }))
  j <- starta_utan_process("prov", list(), mapp)
  id <- j$id
  kor_jobb(j$fil)
  expect_null(sett$fore$resultat)
  expect_equal(sett$del$tillstand, "pagar")
  expect_equal(sett$del$resultat, list(a = "klar"))
  expect_equal(sett$kvar$meddelande, "vidare")
  expect_equal(sett$kvar$resultat, list(a = "klar"))
  expect_equal(jobb_lage(j$id, mapp)$resultat, list(a = "klar", b = "klar"))
})

test_that("miniatyrjobbet ger de färdiga miniatyrerna i förloppet, en i taget", {
  steg <- list()
  testthat::local_mocked_bindings(.miniatyr = function(fil, cachemapp) if (nzchar(fil)) paste0("/miniatyr/", fil, ".png") else NULL)
  framsteg <- function(andel, text = "", resultat = NULL) {
    if (!is.null(resultat)) steg[[length(steg) + 1]] <<- resultat
  }
  ut <- JOBBTYPER$miniatyrer(list(rel = list("a.tif", "saknas.tif", "c.tif"), abs = list("a", "", "c"), cachemapp = tempdir()),
                             framsteg)
  expect_length(steg, 3)
  expect_equal(names(steg[[1]]), "a.tif")
  expect_equal(steg[[1]][["a.tif"]], "/miniatyr/a.png")
  # En miniatyr som inte gick att göra är också klar (null).
  expect_equal(names(steg[[2]]), c("a.tif", "saknas.tif"))
  expect_null(steg[[2]][["saknas.tif"]])
  expect_equal(names(steg[[3]]), c("a.tif", "saknas.tif", "c.tif"))
  expect_equal(ut, steg[[3]])
})

test_that("kor_jobb fångar fel", {
  mapp <- tempfile("jobb"); on.exit(unlink(mapp, recursive = TRUE))
  med_typer(list(trasig = function(arg, framsteg) stop("Något gick snett")))
  j <- starta_utan_process("trasig", list(), mapp)
  kor_jobb(j$fil)
  s <- jobb_lage(j$id, mapp)
  expect_equal(s$tillstand, "fel")
  expect_match(s$meddelande, "Något gick snett")
})

test_that("ett andrande jobb i taget", {
  mapp <- tempfile("jobb"); on.exit(unlink(mapp, recursive = TRUE))
  testthat::local_mocked_bindings(.starta_process = function(fil, mapp) invisible(NULL))
  testthat::local_mocked_bindings(.lever = function(pid) TRUE)
  id1 <- starta_jobb("publicera", list(), mapp = mapp)
  fel <- tryCatch(starta_jobb("publicera", list(), mapp = mapp), error = function(e) e)
  expect_s3_class(fel, "fiskkartor_upptagen")
  expect_match(conditionMessage(fel), "Ett jobb pågår redan")
  # ett icke-ändrande jobb släpps igenom
  expect_type(starta_jobb("filfakta", list(), mapp = mapp), "character")
})

test_that("avbryt stoppar ett jobb", {
  mapp <- tempfile("jobb"); on.exit(unlink(mapp, recursive = TRUE))
  med_typer(list(loop = function(arg, framsteg) {
    for (i in 1:1000) { framsteg(i / 1000, "jobbar"); Sys.sleep(0.01) }
    "aldrig"
  }))
  j <- starta_utan_process("loop", list(), mapp)
  file.create(file.path(mapp, j$id, "avbryt"))
  kor_jobb(j$fil)
  s <- jobb_lage(j$id, mapp)
  expect_equal(s$tillstand, "avbrutet")
})

test_that("avbryt_jobb skriver avbryt och dödar en process som inte svarar", {
  mapp <- tempfile("jobb"); on.exit(unlink(mapp, recursive = TRUE))
  testthat::local_mocked_bindings(.starta_process = function(fil, mapp) invisible(NULL))
  id <- starta_jobb("publicera", list(), mapp = mapp)
  writeLines("999999", file.path(mapp, id, "pid"))
  dödade <- NULL
  testthat::local_mocked_bindings(
    .lever = function(pid) TRUE,
    .doda = function(pid) { dödade <<- pid; invisible(TRUE) },
    .avbrytfrist = function() 0.3
  )
  s <- avbryt_jobb(id, mapp)
  expect_true(file.exists(file.path(mapp, id, "avbryt")))
  expect_equal(dödade, 999999L)
  expect_equal(s$tillstand, "avbrutet")
})

test_that("ett jobb vars process har dött blir fel och låser inte", {
  mapp <- tempfile("jobb"); on.exit(unlink(mapp, recursive = TRUE))
  testthat::local_mocked_bindings(.starta_process = function(fil, mapp) invisible(NULL))
  id <- starta_jobb("publicera", list(), mapp = mapp)
  writeLines("424242", file.path(mapp, id, "pid"))
  writeLines(c(paste("rad", 1:30), "Error: paketet saknas"), file.path(mapp, id, "stderr.log"))
  testthat::local_mocked_bindings(.lever = function(pid) FALSE)
  s <- jobb_lage(id, mapp)
  expect_equal(s$tillstand, "fel")
  expect_match(s$meddelande, "paketet saknas")
  expect_false(grepl("rad 5\\b", s$meddelande))
  expect_match(s$meddelande, "rad 30")
  # och ett nytt ändrande jobb går att starta
  expect_type(starta_jobb("publicera", list(), mapp = mapp), "character")
})

test_that("ett jobb utan pid efter 60 s blir fel", {
  mapp <- tempfile("jobb"); on.exit(unlink(mapp, recursive = TRUE))
  testthat::local_mocked_bindings(.starta_process = function(fil, mapp) invisible(NULL))
  id <- starta_jobb("publicera", list(), mapp = mapp)
  expect_equal(jobb_lage(id, mapp)$tillstand, "pagar")
  writeLines(format(Sys.time() - 61, "%Y-%m-%dT%H:%M:%OS3", tz = "UTC"),
             file.path(mapp, id, "startad"))
  s <- jobb_lage(id, mapp)
  expect_equal(s$tillstand, "fel")
})

test_that(".jobbuttryck citerar sökvägar säkert", {
  u <- .jobbuttryck("C:/Användare/Mårten Å/jobb 1/arg.json")
  uttryck <- parse(text = u)  # måste vara giltig R-kod, med bara ASCII
  expect_false(grepl("[^ -~]", u))
  anrop <- uttryck[[length(uttryck)]]
  expect_equal(anrop[[2]], "C:/Användare/Mårten Å/jobb 1/arg.json")
  expect_match(deparse(anrop[[1]]), "kor_jobb", fixed = TRUE)
  # Först skriver processen sin pid, innan paketet läses in (det kan ta tid).
  forst <- uttryck[[1]]
  expect_identical(deparse(forst[[1]]), "writeLines")
  expect_equal(forst[[3]], "C:/Användare/Mårten Å/jobb 1/pid")
})

# Startar en R-process som skriver sin pid och väntar. Ger pid:en.
en_r_process <- function() {
  f <- tempfile("pid")
  system2(.rscript(), c("-e", shQuote(sprintf("writeLines(as.character(Sys.getpid()), '%s'); Sys.sleep(60)",
                                              normalizePath(f, winslash = "/", mustWork = FALSE)))),
          wait = FALSE, stdout = FALSE, stderr = FALSE)
  slut <- Sys.time() + 30
  while (!file.exists(f) || !length(readLines(f, warn = FALSE))) {
    if (Sys.time() > slut) stop("R-processen startade inte")
    Sys.sleep(0.1)
  }
  as.integer(readLines(f, warn = FALSE)[1])
}

test_that(".lever ser en R-process men inte en obefintlig", {
  pid <- en_r_process()
  expect_true(.lever(pid))
  tools::pskill(pid)
  slut <- Sys.time() + 10
  while (.lever(pid) && Sys.time() < slut) Sys.sleep(0.1)
  expect_false(.lever(pid))
  expect_false(.lever(.Machine$integer.max - 1L))
})

test_that(".lever räknar inte en annan process som fått jobbets pid", {
  # pid 4 är System på Windows, pid 1 är init eller motsvarande på Linux och macOS: aldrig R.
  expect_false(.lever(if (.Platform$OS.type == "windows") 4L else 1L))
})

test_that("avbryt_jobb dödar inte en process som inte är jobbets", {
  mapp <- tempfile("jobb"); on.exit(unlink(mapp, recursive = TRUE))
  testthat::local_mocked_bindings(.starta_process = function(fil, mapp) invisible(NULL))
  id <- starta_jobb("publicera", list(), mapp = mapp)
  writeLines("4242", file.path(mapp, id, "pid"))
  levande <- TRUE
  dödade <- NULL
  testthat::local_mocked_bindings(
    .lever = function(pid) { v <- levande; levande <<- FALSE; v },  # pid:en byter ägare under väntan
    .doda = function(pid) { dödade <<- pid; invisible(TRUE) },
    .avbrytfrist = function() 0
  )
  avbryt_jobb(id, mapp)
  expect_null(dödade)
})

test_that("ett jobb körs i en egen process", {
  skip_if(!nzchar(.rscript()) || !file.exists(.rscript()), "Rscript saknas")
  mapp <- tempfile("jobb"); on.exit(unlink(mapp, recursive = TRUE))
  id <- starta_jobb("finns_inte", list(), mapp = mapp)
  slut <- Sys.time() + 30
  s <- jobb_lage(id, mapp)
  while (s$tillstand == "pagar" && Sys.time() < slut) { Sys.sleep(0.5); s <- jobb_lage(id, mapp) }
  expect_equal(s$tillstand, "fel")
  expect_match(s$meddelande, "Okänd jobbtyp")
  expect_true(file.exists(file.path(mapp, id, "pid")))
  expect_false(as.integer(readLines(file.path(mapp, id, "pid"))) == Sys.getpid())
})

test_that("avbryt innan processen hunnit skriva pid stoppar jobbet när det väl startar", {
  mapp <- tempfile("jobb"); on.exit(unlink(mapp, recursive = TRUE))
  koerdes <- FALSE
  med_typer(list(prov = function(arg, framsteg) { koerdes <<- TRUE; "klart" }))
  j <- starta_utan_process("prov", list(), mapp)
  testthat::local_mocked_bindings(.avbrytfrist = function() 0.2)
  s <- avbryt_jobb(j$id, mapp)  # ingen pid än: statusen blir avbrutet direkt
  expect_equal(s$tillstand, "avbrutet")
  kor_jobb(j$fil)               # barnprocessen startar först nu
  expect_false(koerdes)
  expect_equal(jobb_lage(j$id, mapp)$tillstand, "avbrutet")
})

test_that("kor_jobb kör inte jobbet om avbryt redan finns", {
  mapp <- tempfile("jobb"); on.exit(unlink(mapp, recursive = TRUE))
  koerdes <- FALSE
  med_typer(list(prov = function(arg, framsteg) { koerdes <<- TRUE; "klart" }))
  j <- starta_utan_process("prov", list(), mapp)
  file.create(file.path(mapp, j$id, "avbryt"))
  kor_jobb(j$fil)
  expect_false(koerdes)
  expect_equal(jobb_lage(j$id, mapp)$tillstand, "avbrutet")
})

test_that("statusskrivningen provar igen när status.json är låst", {
  mapp <- tempfile("jobb"); on.exit(unlink(mapp, recursive = TRUE))
  med_typer(list(prov = function(arg, framsteg) { framsteg(0.5, "x"); "ok" }))
  j <- starta_utan_process("prov", list(), mapp)
  orig <- .json_jobb
  n <- 0
  testthat::local_mocked_bindings(
    .statusvila = function() 0,
    .json_jobb = function(x, sokvag) { n <<- n + 1; if (n <= 3) stop("låst") else orig(x, sokvag) }
  )
  kor_jobb(j$fil)
  expect_equal(jobb_lage(j$id, mapp)$tillstand, "klar")
})

test_that("kor_jobb kastar aldrig ut ett statusfel", {
  mapp <- tempfile("jobb"); on.exit(unlink(mapp, recursive = TRUE))
  med_typer(list(prov = function(arg, framsteg) stop("jobbfel")))
  j <- starta_utan_process("prov", list(), mapp)
  testthat::local_mocked_bindings(
    .statusvila = function() 0,
    .json_jobb = function(x, sokvag) stop("låst")
  )
  expect_no_error(kor_jobb(j$fil))
})

test_that("ett jobb vars status inte går att läsa räknas fortfarande som pågående", {
  mapp <- tempfile("jobb"); on.exit(unlink(mapp, recursive = TRUE))
  testthat::local_mocked_bindings(.starta_process = function(fil, mapp) invisible(NULL))
  starta_jobb("publicera", list(), mapp = mapp)
  testthat::local_mocked_bindings(.las_status = function(dir) NULL, .lever = function(pid) TRUE)
  fel <- tryCatch(starta_jobb("publicera", list(), mapp = mapp), error = function(e) e)
  expect_s3_class(fel, "fiskkartor_upptagen")
})
