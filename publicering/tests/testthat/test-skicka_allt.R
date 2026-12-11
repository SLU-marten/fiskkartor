# Alla Git-tester använder lokala bara repon. .starta_pages anropar gh och mockas alltid.

raknare_pages <- function(env = parent.frame()) {
  n <- new.env()
  n$antal <- 0L
  testthat::local_mocked_bindings(.starta_pages = function(remote) {
    n$antal <- n$antal + 1L
    invisible(TRUE)
  }, .env = env)
  n
}

test_that("skicka_allt skickar data före main och startar inget eget bygge när main skickas", {
  m <- skickamiljo()
  pages <- raknare_pages()
  lagg_karta(m$a, "ny-1")
  steg <- character(0)
  res <- skicka_allt(m$a, framsteg = function(andel, text) steg <<- c(steg, text))
  expect_identical(pages$antal, 0L)
  expect_true(length(steg) > 0)
  expect_match(git("-C", m$bar, "show", "data:katalog/katalog.json"), "ny-1", fixed = TRUE, all = FALSE)
  expect_true("kartor/p/ny-1/v1/visning.tif" %in% git("-C", m$bar, "ls-tree", "-r", "--name-only", "data"))
  expect_true(res$main$skickat)
  expect_identical(git("-C", m$bar, "rev-parse", "main"), res$main$sha)
  expect_match(git("-C", m$bar, "show", "main:katalog/katalog.csv"), "ny-1", fixed = TRUE, all = FALSE)
  expect_identical(git("-C", m$bar, "rev-parse", "data"), as.character(res$data))
})

test_that("skicka_allt startar ett bygge när main inte har något nytt", {
  m <- skickamiljo()
  pages <- raknare_pages()
  lagg_karta(m$a, "ny-1", katalog = FALSE)
  res <- skicka_allt(m$a)
  expect_identical(pages$antal, 1L)
  expect_false(res$main$skickat)
  expect_match(git("-C", m$bar, "show", "data:katalog/katalog.json"), "ny-1", fixed = TRUE, all = FALSE)
})

test_that("skicka_allt skickar ingenting när någon annan har skickat", {
  m <- skickamiljo()
  pages <- raknare_pages()
  lagg_karta(m$b, "fran-b")
  skicka_allt(m$b)
  data_efter_b <- git("-C", m$bar, "rev-parse", "data")
  main_efter_b <- git("-C", m$bar, "rev-parse", "main")
  lagg_karta(m$a, "fran-a")
  expect_error(skicka_allt(m$a), "Någon annan har skickat till grenen data", fixed = TRUE)
  expect_identical(git("-C", m$bar, "rev-parse", "data"), data_efter_b)
  expect_identical(git("-C", m$bar, "rev-parse", "main"), main_efter_b)
  expect_match(git("-C", m$bar, "show", "data:katalog/katalog.json"), "fran-b", fixed = TRUE, all = FALSE)
  expect_false(any(grepl("fran-a", git("-C", m$bar, "show", "data:katalog/katalog.json"))))
})

test_that("ett misslyckat main går att försöka igen", {
  m <- skickamiljo()
  pages <- raknare_pages()
  lagg_karta(m$a, "ny-1")
  verklig <- skicka_main
  anrop <- 0L
  local_mocked_bindings(skicka_main = function(repo, meddelande) {
    anrop <<- anrop + 1L
    if (anrop == 1L) stop("Kunde inte skicka till main.", call. = FALSE)
    verklig(repo, meddelande)
  })
  expect_error(skicka_allt(m$a), "Dataträdet är skickat men inte katalogen. Webbplatsen har inte ändrats. Försök igen.",
               fixed = TRUE)
  sha <- git("-C", m$bar, "rev-parse", "data")
  expect_identical(pages$antal, 0L)
  res <- skicka_allt(m$a)
  expect_true(res$main$skickat)
  expect_identical(git("-C", m$bar, "rev-parse", "data"), sha)
  expect_identical(git("-C", m$bar, "rev-list", "--count", "data"), "1")
})

test_that("nya kartor skickas även när grunden är lika med grenen", {
  m <- skickamiljo()
  pages <- raknare_pages()
  lagg_karta(m$a, "ny-1", katalog = FALSE)
  expect_identical(.las_grund(m$a$data), git("-C", m$bar, "rev-parse", "data"))
  expect_identical(vad_skickas(m$a)$kartor, list(list(id = "ny-1", titel = "Karta ny-1")))
  skicka_allt(m$a)
  expect_true("kartor/p/ny-1/v1/visning.tif" %in% git("-C", m$bar, "ls-tree", "-r", "--name-only", "data"))
  expect_length(vad_skickas(m$a)$kartor, 0)
})

test_that("vad_skickas listar kartor, katalog och silhuetter utan att ändra något", {
  m <- skickamiljo()
  expect_identical(vad_skickas(m$a), list(kartor = list(), borttagna = list(), katalog = FALSE, silhuetter = character(0),
                                          hinder = character(0), kan_pusha = TRUE))
  lagg_karta(m$a, "ny-1")
  skriv_fil(m$a$repo, "webb/src/assets/arter/silhuetter.json", "{\"Torsk\":{\"w\":1},\"Gädda\":{\"w\":2}}")
  fore_data <- .filer_i(m$a$data)
  fore_status <- git("-C", m$a$repo, "status", "--porcelain")
  v <- vad_skickas(m$a)
  expect_identical(vapply(v$kartor, function(k) k$id, ""), "ny-1")
  expect_identical(v$kartor[[1]]$titel, "Karta ny-1")
  expect_true(v$katalog)
  expect_identical(v$silhuetter, "Gädda")
  expect_identical(v$hinder, character(0))
  expect_identical(.filer_i(m$a$data), fore_data)
  expect_identical(git("-C", m$a$repo, "status", "--porcelain"), fore_status)
  expect_identical(git("-C", m$bar, "rev-list", "--count", "data"), "1")
})

test_that("vad_skickas ger hinder för en flyttad datagren, en annan gren och andra ändrade filer", {
  m <- skickamiljo()
  lagg_karta(m$b, "fran-b")
  suppressMessages(skicka_data(m$b$data, m$bar, starta_pages = FALSE))
  expect_match(vad_skickas(m$a)$hinder, "Någon annan har skickat till grenen data", fixed = TRUE, all = FALSE)
  git("-C", m$a$repo, "checkout", "--quiet", "-b", "annan")
  skriv_fil(m$a$repo, "README.md", "ändrad")
  h <- vad_skickas(m$a)$hinder
  expect_match(h, "grenen annan, inte på main", fixed = TRUE, all = FALSE)
  expect_match(h, "Andra filer är ändrade: README.md", fixed = TRUE, all = FALSE)
})

test_that("skicka_allt stoppar på hinder i main innan data skickas", {
  m <- skickamiljo()
  pages <- raknare_pages()
  lagg_karta(m$a, "ny-1")
  skriv_fil(m$a$repo, "README.md", "ändrad")
  expect_error(skicka_allt(m$a), "Andra filer är ändrade", fixed = TRUE)
  expect_identical(git("-C", m$bar, "rev-list", "--count", "data"), "1")
  expect_false(any(grepl("ny-1", git("-C", m$bar, "show", "data:katalog/katalog.json"))))
})

test_that("borja_om sparar de egna raderna och hämtar på nytt", {
  m <- skickamiljo()
  # B skickar först; A har en egen ny rad och en ändrad rad.
  lagg_karta(m$b, "fran-b")
  skicka_allt(m$b)
  x <- file.path(m$a$repo, "katalog", "katalog.xlsx")
  lagg_karta(m$a, "egen-1", "Mitt utkast", katalog = FALSE)
  egen <- testrad(id = "egen-1", titel = "Mitt utkast", visas = NA)
  egen$utkast <- TRUE
  df <- rbind(las_katalog(x)[, c(KATALOG_KOLUMNER, "utkast")], egen)
  df$titel[df$id == "a-1"] <- "Ändrad titel"
  skriv_katalog(df[, c(KATALOG_KOLUMNER, "utkast")], x)
  data_fore <- m$a$data
  res <- borja_om(m$a)
  fil <- res$fil
  expect_identical(res$mapp, file.path(dirname(m$a$data), "mina-andringar"))
  expect_identical(res$kopior, fil)
  expect_true(file.exists(fil))
  expect_match(basename(fil), "^mina-andringar-[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{4}.*\\.xlsx$")
  expect_identical(dirname(fil), file.path(dirname(m$a$data), "mina-andringar"))
  sparat <- las_katalog(fil)
  expect_setequal(sparat$id, c("a-1", "egen-1"))
  expect_identical(sparat$titel[sparat$id == "a-1"], "Ändrad titel")
  expect_true(sparat$utkast[sparat$id == "egen-1"])
  expect_identical(readxl::read_excel(fil, col_types = "text")$visas[sparat$id == "egen-1"], "utkast")
  # Katalogen är nu B:s version och repot är rent.
  expect_identical(git("-C", m$a$repo, "status", "--porcelain"), character(0))
  expect_identical(git("-C", m$a$repo, "rev-parse", "HEAD"), git("-C", m$bar, "rev-parse", "main"))
  expect_setequal(las_katalog(x)$id, c("a-1", "fran-b"))
  # Den gamla datamappen finns kvar under nytt namn; en ny är hämtad från grenen.
  gamla <- Sys.glob(paste0(data_fore, "-gammal-*"))
  expect_length(gamla, 1)
  expect_true(file.exists(file.path(gamla, "kartor", "p", "egen-1", "v1", "visning.tif")))
  expect_true(file.exists(file.path(m$a$data, "kartor", "p", "fran-b", "v1", "visning.tif")))
  expect_false(file.exists(file.path(m$a$data, "kartor", "p", "egen-1", "v1", "visning.tif")))
  expect_identical(.las_grund(m$a$data), git("-C", m$bar, "rev-parse", "data"))
})

test_that("borja_om stoppar på en annan gren utan att röra något", {
  m <- skickamiljo()
  git("-C", m$a$repo, "checkout", "--quiet", "-b", "annan")
  expect_error(borja_om(m$a), "inte på main", fixed = TRUE)
  expect_true(dir.exists(m$a$data))
  expect_length(Sys.glob(paste0(m$a$data, "-gammal-*")), 0)
})

# Ändrar titeln på en rad i en klons katalog.
ror_rad <- function(inst, id, titel) {
  x <- file.path(inst$repo, "katalog", "katalog.xlsx")
  df <- las_katalog(x)
  df$titel[df$id == id] <- titel
  skriv_katalog(df[, c(KATALOG_KOLUMNER, "utkast")], x)
  exportera_csv(x)
}

test_that("borja_om sparar inte kollegans ändringar som egna", {
  m <- skickamiljo()
  lagg_karta(m$b, "fran-b")
  ror_rad(m$b, "a-1", "B:s titel")
  skicka_allt(m$b)
  lagg_karta(m$a, "egen-1", katalog = TRUE)
  fil <- borja_om(m$a)$fil
  sparat <- las_katalog(fil)
  expect_identical(sparat$id, "egen-1")
  expect_setequal(las_katalog(file.path(m$a$repo, "katalog", "katalog.xlsx"))$id, c("a-1", "fran-b", "egen-1")[1:2])
  expect_identical(las_katalog(file.path(m$a$repo, "katalog", "katalog.xlsx"))$titel[1], "B:s titel")
})

test_that("borja_om sparar ändrade silhuettfiler och skriver ingen tom Excelfil", {
  m <- skickamiljo()
  skriv_fil(m$a$repo, "webb/src/assets/arter/silhuetter.json", "{\"Gädda\":{\"w\":2}}")
  skriv_fil(m$a$repo, "webb/src/assets/arter/monster-meny.svg", "<svg/>")
  res <- borja_om(m$a)
  expect_null(res$fil)
  mapp <- file.path(dirname(m$a$data), "mina-andringar")
  expect_identical(res$mapp, mapp)
  expect_length(res$kopior, 2)
  expect_true(all(file.exists(res$kopior)))
  expect_identical(dirname(res$kopior), rep(mapp, 2))
  expect_length(Sys.glob(file.path(mapp, "*.xlsx")), 0)
  j <- Sys.glob(file.path(mapp, "silhuetter-*.json"))
  expect_length(j, 1)
  expect_match(readLines(j, warn = FALSE, encoding = "UTF-8"), "Gädda", fixed = TRUE)
  expect_length(Sys.glob(file.path(mapp, "monster-meny-*.svg")), 1)
  expect_identical(readLines(file.path(m$a$repo, "webb/src/assets/arter/silhuetter.json")), "{\"Torsk\":{\"w\":1}}")
  expect_false(file.exists(file.path(m$a$repo, "webb/src/assets/arter/monster-meny.svg")))
})

test_that("borja_om klarar en lokal commit som aldrig skickats", {
  m <- skickamiljo()
  lagg_karta(m$a, "egen-1")
  git("-C", m$a$repo, "add", "katalog")
  git("-C", m$a$repo, "commit", "--quiet", "-m", "egen")
  lagg_karta(m$b, "fran-b")
  skicka_allt(m$b)
  fil <- borja_om(m$a)$fil
  expect_identical(git("-C", m$a$repo, "rev-parse", "HEAD"), git("-C", m$bar, "rev-parse", "main"))
  expect_identical(git("-C", m$a$repo, "status", "--porcelain"), character(0))
  expect_identical(las_katalog(fil)$id, "egen-1")
  expect_false("egen-1" %in% las_katalog(file.path(m$a$repo, "katalog", "katalog.xlsx"))$id)
})

test_that("borja_om stoppar före allt när en egen commit rör andra filer", {
  m <- skickamiljo()
  skriv_fil(m$a$repo, "README.md", "egen kod")
  git("-C", m$a$repo, "commit", "--quiet", "-am", "kod")
  head <- git("-C", m$a$repo, "rev-parse", "HEAD")
  expect_error(borja_om(m$a), "README.md", fixed = TRUE)
  expect_identical(git("-C", m$a$repo, "rev-parse", "HEAD"), head)
  expect_true(dir.exists(m$a$data))
  expect_false(dir.exists(file.path(dirname(m$a$data), "mina-andringar")))
  git("-C", m$a$repo, "reset", "--quiet", "--hard", "origin/main")
  skriv_fil(m$a$repo, "README.md", "ocommittad")
  expect_error(borja_om(m$a), "README.md", fixed = TRUE)
})

test_that("borja_om som inte kan döpa om dataträdet ändrar inget i repot", {
  m <- skickamiljo()
  lagg_karta(m$a, "egen-1")
  head <- git("-C", m$a$repo, "rev-parse", "HEAD")
  status <- git("-C", m$a$repo, "status", "--porcelain")
  local_mocked_bindings(.byt_namn = function(fran, till) FALSE)
  expect_error(borja_om(m$a), "Stäng program som har filer i dataträdet öppna, till exempel QGIS, och försök igen.",
               fixed = TRUE)
  expect_identical(git("-C", m$a$repo, "rev-parse", "HEAD"), head)
  expect_identical(git("-C", m$a$repo, "status", "--porcelain"), status)
  expect_true("egen-1" %in% las_katalog(file.path(m$a$repo, "katalog", "katalog.xlsx"))$id)
  expect_true(dir.exists(m$a$data))
})

test_that("en borttagen publicerad karta tas bort från grenen, men bara den", {
  m <- skickamiljo()
  pages <- raknare_pages()
  lagg_karta(m$a, "b-1", katalog = FALSE)
  skicka_allt(m$a)
  # Som Ta bort i verktyget: posten ur katalog.json och kartans mapp ur dataträdet.
  med_mapp <- function(data, ids) {
    f <- file.path(data, "katalog", "katalog.json")
    k <- jsonlite::read_json(f, simplifyVector = FALSE)
    k$kartor <- lapply(Filter(function(p) p$id %in% ids, k$kartor),
                       function(p) c(p, list(metadata = sprintf("kartor/p/%s/metadata.json", p$id))))
    jsonlite::write_json(k, f, auto_unbox = TRUE, pretty = TRUE)
  }
  med_mapp(m$a$data, c("a-1", "b-1"))
  skicka_allt(m$a)
  med_mapp(m$a$data, "b-1")
  unlink(file.path(m$a$data, "kartor", "p", "a-1"), recursive = TRUE)
  expect_identical(.borttagna_mappar(m$a), "kartor/p/a-1")
  expect_identical(vad_skickas(m$a)$borttagna, list(list(id = "a-1", titel = "Karta a-1")))
  skicka_allt(m$a)
  pa_grenen <- git("-C", m$bar, "ls-tree", "-r", "--name-only", "data")
  expect_false(any(startsWith(pa_grenen, "kartor/p/a-1/")))
  expect_true("kartor/p/b-1/v1/visning.tif" %in% pa_grenen)
  expect_length(vad_skickas(m$a)$borttagna, 0)

  # En publicerad fil som saknas utan att kartan är borttagen stoppar fortfarande.
  unlink(file.path(m$a$data, "kartor", "p", "b-1"), recursive = TRUE)
  expect_error(skicka_allt(m$a), "saknas")
  expect_true("kartor/p/b-1/v1/visning.tif" %in% git("-C", m$bar, "ls-tree", "-r", "--name-only", "data"))
})

test_that("vad_skickas läser grundkopian i stället för att hämta grenen", {
  m <- skickamiljo()
  expect_true(file.exists(file.path(m$a$data, ".fiskkartor-grund.json")))
  lagg_karta(m$a, "ny-1", katalog = FALSE)
  local_mocked_bindings(.poster_pa_grenen = function(...) stop("hämtade grenen"))
  expect_identical(vapply(vad_skickas(m$a)$kartor, function(k) k$id, ""), "ny-1")
})

test_that("grundkopian skickas inte men uppdateras efter en skickning", {
  m <- skickamiljo()
  pages <- raknare_pages()
  lagg_karta(m$a, "ny-1")
  skicka_allt(m$a)
  expect_false(".fiskkartor-grund.json" %in% git("-C", m$bar, "ls-tree", "-r", "--name-only", "data"))
  expect_identical(readLines(file.path(m$a$data, ".fiskkartor-grund.json")),
                   git("-C", m$bar, "show", "data:katalog/katalog.json"))
  expect_false(".fiskkartor-grund.json" %in% .filer_i(m$a$data))
  local_mocked_bindings(.poster_pa_grenen = function(...) stop("hämtade grenen"))
  expect_length(vad_skickas(m$a)$kartor, 0)
})

# Dataträd som hämtades med en äldre version av hamta_data() saknar grundfilerna.
utan_grund <- function(inst) unlink(file.path(inst$data, c(".fiskkartor-grund", ".fiskkartor-grund.json")))

GAMMALT_TRAD <- paste("Dataträdet hämtades med en äldre version av verktyget och skiljer sig från grenen data.",
                      "Börja om från deras version.")

test_that("ett dataträd utan grund som är likadant som grenen får en grund och inget hinder", {
  m <- skickamiljo()
  pages <- raknare_pages()
  utan_grund(m$a)
  v <- vad_skickas(m$a)
  expect_identical(v$hinder, character(0))
  expect_length(v$kartor, 0)
  expect_identical(.las_grund(m$a$data), git("-C", m$bar, "rev-parse", "data"))
  expect_identical(readLines(file.path(m$a$data, ".fiskkartor-grund.json")),
                   git("-C", m$bar, "show", "data:katalog/katalog.json"))
  lagg_karta(m$a, "ny-1")
  expect_no_warning(skicka_allt(m$a))
  expect_match(git("-C", m$bar, "show", "data:katalog/katalog.json"), "ny-1", fixed = TRUE, all = FALSE)
})

test_that("ett dataträd utan grund som skiljer sig från grenen ger ett hinder och skickar inget", {
  m <- skickamiljo()
  pages <- raknare_pages()
  lagg_karta(m$b, "fran-b")
  skicka_allt(m$b)
  data_efter_b <- git("-C", m$bar, "rev-parse", "data")
  main_efter_b <- git("-C", m$bar, "rev-parse", "main")
  utan_grund(m$a)
  lagg_karta(m$a, "fran-a")
  expect_true(GAMMALT_TRAD %in% vad_skickas(m$a)$hinder)
  expect_null(.las_grund(m$a$data))
  expect_error(skicka_allt(m$a), GAMMALT_TRAD, fixed = TRUE)
  expect_identical(git("-C", m$bar, "rev-parse", "data"), data_efter_b)
  expect_identical(git("-C", m$bar, "rev-parse", "main"), main_efter_b)
  expect_false(any(grepl("fran-a", git("-C", m$bar, "show", "data:katalog/katalog.json"))))
})

test_that("en egen push som dog innan grunden skrevs ger inget hinder, och det som publicerats efter syns", {
  m <- skickamiljo()
  pages <- raknare_pages()
  lagg_karta(m$a, "ny-1", katalog = FALSE)
  verklig <- .git
  with_mocked_bindings(
    tryCatch(skicka_allt(m$a), doden = function(e) NULL),
    .git = function(args, mapp = NULL, natverk = FALSE, tidsgrans = 0) {
      ut <- verklig(args, mapp, natverk, tidsgrans)
      if (identical(args[1], "push")) stop(structure(class = c("doden", "condition"), list(message = "dog", call = NULL)))
      ut
    })
  expect_match(git("-C", m$bar, "show", "data:katalog/katalog.json"), "ny-1", fixed = TRUE, all = FALSE)
  expect_false(identical(.las_grund(m$a$data), git("-C", m$bar, "rev-parse", "data")))
  lagg_karta(m$a, "efter-1", katalog = FALSE)
  v <- vad_skickas(m$a)
  expect_identical(v$hinder, character(0))
  expect_identical(vapply(v$kartor, function(k) k$id, ""), "efter-1")
  expect_identical(.las_grund(m$a$data), git("-C", m$bar, "rev-parse", "data"))
  expect_no_error(skicka_allt(m$a))
  expect_match(git("-C", m$bar, "show", "data:katalog/katalog.json"), "efter-1", fixed = TRUE, all = FALSE)
})

test_that("borja_om utan egna ändringar kopierar inget", {
  m <- skickamiljo()
  res <- borja_om(m$a)
  expect_null(res$fil)
  expect_null(res$mapp)
  expect_identical(res$kopior, character(0))
  expect_false(dir.exists(file.path(dirname(m$a$data), "mina-andringar")))
})

test_that("ett fel efter återställningen nämner mappen med de egna ändringarna", {
  m <- skickamiljo()
  lagg_karta(m$a, "egen-1")
  local_mocked_bindings(hamta_data = function(remote, mapp, gren = "data") stop("Nätverket försvann.", call. = FALSE))
  mapp <- file.path(dirname(m$a$data), "mina-andringar")
  fel <- tryCatch(borja_om(m$a), error = conditionMessage)
  expect_match(fel, "Nätverket försvann.", fixed = TRUE)
  expect_match(fel, sprintf("Dina ändringar är sparade i %s.", mapp), fixed = TRUE)
  expect_identical(las_katalog(Sys.glob(file.path(mapp, "*.xlsx")))$id, "egen-1")
})

test_that("borja_om vägrar ett dataträd i repot", {
  m <- skickamiljo()
  inst <- m$a
  inst$data <- file.path(inst$repo, "_data")
  head <- git("-C", inst$repo, "rev-parse", "HEAD")
  expect_error(borja_om(inst), "Dataträdet får inte ligga i repot.", fixed = TRUE)
  expect_identical(git("-C", inst$repo, "rev-parse", "HEAD"), head)
  expect_false(dir.exists(file.path(inst$repo, "mina-andringar")))
})

test_that("silhuetter.json på en enda lång rad räknas inte som ändrad, också när git:s utskrift delas", {
  m <- main_repo()
  silh <- stats::setNames(lapply(1:60, function(i) list(d = strrep("M0 0L1 1", 60), w = i)), paste0("Art", 1:60))
  json <- as.character(jsonlite::toJSON(silh, auto_unbox = TRUE))
  expect_gt(nchar(json, "bytes"), 20000)
  writeLines(json, file.path(m$klon, .SILHUETTJSON))
  git("-C", m$klon, "commit", "--quiet", "-am", "silhuetter")
  # Som system2(stdout = TRUE) på Windows: rader som är längre än 8095 byte delas.
  riktig <- .git_utfall
  testthat::local_mocked_bindings(.git_utfall = function(...) {
    r <- riktig(...)
    r$utskrift <- unlist(lapply(r$utskrift, function(x) {
      b <- charToRaw(x)
      if (length(b) <= 8095) return(x)
      vapply(split(b, ceiling(seq_along(b) / 8095)), rawToChar, "")
    }))
    r
  })
  expect_identical(.silhuettnamn_som_skiljer(m$klon, "HEAD"), character(0))
  expect_identical(.silhuettnamn_som_skiljer(m$klon, "origin/main"), names(silh))
  # En ändrad silhuett syns fortfarande.
  silh$Art7$w <- 99
  writeLines(as.character(jsonlite::toJSON(silh, auto_unbox = TRUE)), file.path(m$klon, .SILHUETTJSON))
  expect_identical(.silhuettnamn_som_skiljer(m$klon, "HEAD"), "Art7")
})
