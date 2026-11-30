# Ett dataträd med filer. `filer` är en namngiven lista: relativ sökväg = innehåll.
datatrad <- function(filer) {
  mapp <- tempfile("data")
  for (namn in names(filer)) {
    f <- file.path(mapp, namn)
    dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE)
    writeLines(filer[[namn]], f)
  }
  mapp
}

# Ett dataträd från datatrad() saknar grund, som ett träd hämtat med en äldre version av hamta_data().
# skicka_data() varnar då (testas i "ett dataträd utan grund fungerar som förut, men skicka_data varnar");
# testerna av andra regler tystar just den varningen.
skicka_gammalt <- function(...) suppressWarnings(skicka_data(...), classes = "fiskkartor_utan_grund")

gles_fil <- function(f, mb) {
  dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE)
  con <- file(f, "wb")
  seek(con, mb * 2^20 - 1, rw = "write")
  writeBin(as.raw(0), con)
  close(con)
}

test_that("datagrenen har alltid exakt en commit med senaste innehållet", {
  bar <- bar_repo()
  tif <- list("kartor/p/a/v1/visning.tif" = "tif v1")
  skicka_gammalt(datatrad(c(list("katalog/katalog.json" = "{\"kartor\": [1]}"), tif)), bar)
  skicka_gammalt(datatrad(c(list("katalog/katalog.json" = "{\"kartor\": [2]}"), tif)), bar)
  expect_identical(git("-C", bar, "rev-list", "--count", "data"), "1")
  expect_identical(git("-C", bar, "show", "data:katalog/katalog.json"), "{\"kartor\": [2]}")
})

test_that("skicka_data vägrar ta bort publicerade kartfiler som saknas lokalt", {
  bar <- bar_repo()
  skicka_gammalt(datatrad(list("katalog/katalog.json" = "{}", "kartor/p/a/v1/visning.tif" = "tif")), bar)
  fore <- git("-C", bar, "rev-parse", "data")
  fel <- tryCatch(skicka_gammalt(datatrad(list("katalog/katalog.json" = "{}")), bar), error = conditionMessage)
  expect_match(fel, "kartor/p/a/v1/visning.tif", fixed = TRUE)
  expect_match(fel, "hamta_data", fixed = TRUE)
  expect_identical(git("-C", bar, "rev-parse", "data"), fore)
})

test_that("tillat_borttag = TRUE skickar ändå", {
  bar <- bar_repo()
  skicka_gammalt(datatrad(list("katalog/katalog.json" = "{}", "kartor/p/a/v1/visning.tif" = "tif")), bar)
  skicka_gammalt(datatrad(list("katalog/katalog.json" = "{}")), bar, tillat_borttag = TRUE)
  expect_identical(git("-C", bar, "ls-tree", "-r", "--name-only", "data"), "katalog/katalog.json")
})

test_that("hamta_data hämtar filerna utan .git-mapp", {
  bar <- bar_repo()
  skicka_data(datatrad(list("katalog/katalog.json" = "{\"a\": 1}", "kartor/p/a/v1/visning.tif" = "tif")), bar)
  mapp <- tempfile("hamtad")
  hamta_data(bar, mapp)
  expect_identical(readLines(file.path(mapp, "katalog", "katalog.json")), "{\"a\": 1}")
  expect_true(file.exists(file.path(mapp, "kartor", "p", "a", "v1", "visning.tif")))
  expect_false(dir.exists(file.path(mapp, ".git")))
})

test_that("hamta_data ger en tom mapp när grenen inte finns och vägrar en mapp med innehåll", {
  bar <- bar_repo()
  mapp <- tempfile("ny")
  hamta_data(bar, mapp)
  expect_true(dir.exists(mapp))
  expect_length(.filer_i(mapp), 0)
  expect_identical(.las_grund(mapp), "")
  full <- datatrad(list("x.txt" = "x"))
  expect_error(hamta_data(bar, full), "inte tom")
})

test_that("kontrollera_storlek namnger en fil över 100 MB", {
  mapp <- tempfile("stor")
  gles_fil(file.path(mapp, "kartor", "p", "a", "v1", "radata.tif"), 101)
  fel <- kontrollera_storlek(mapp)
  expect_match(fel, "kartor/p/a/v1/radata.tif", fixed = TRUE, all = FALSE)
  expect_match(fel, "100 MB", fixed = TRUE, all = FALSE)
  expect_identical(kontrollera_storlek(datatrad(list("a.txt" = "a"))), character(0))
})

test_that("kontrollera_storlek stoppar ett för stort dataträd", {
  mapp <- tempfile("total")
  for (i in 1:3) gles_fil(file.path(mapp, sprintf("f%d.tif", i)), 90)
  expect_match(kontrollera_storlek(mapp, max_total_mb = 250), "250 MB", fixed = TRUE, all = FALSE)
})

test_that("skicka_data stoppar på för stora filer och lämnar repot orört", {
  bar <- bar_repo()
  mapp <- tempfile("stor")
  gles_fil(file.path(mapp, "kartor", "p", "a", "v1", "radata.tif"), 101)
  expect_error(skicka_data(mapp, bar), "100 MB")
  expect_true(is.na(git("-C", bar, "rev-parse", "--verify", "--quiet", "data")))
})

test_that("skicka_data vägrar skriva över en publicerad kartfil med nytt innehåll", {
  bar <- bar_repo()
  skicka_gammalt(datatrad(list("katalog/katalog.json" = "{}", "kartor/p/a/v1/visning.tif" = "tif A")), bar)
  fore <- git("-C", bar, "rev-parse", "data")
  fel <- tryCatch(skicka_gammalt(datatrad(list("katalog/katalog.json" = "{}", "kartor/p/a/v1/visning.tif" = "tif B")), bar),
                  error = conditionMessage)
  expect_match(fel, "kartor/p/a/v1/visning.tif", fixed = TRUE)
  expect_match(fel, "hamta_data", fixed = TRUE)
  expect_identical(git("-C", bar, "rev-parse", "data"), fore)
})

test_that("en samtidig publicering skrivs inte över", {
  skip_on_os("windows")
  bar <- bar_repo()
  skicka_gammalt(datatrad(list("katalog/katalog.json" = "{}", "kartor/p/a/v1/visning.tif" = "tif")), bar)
  # En post-commit-krok låter "någon annan" publicera mellan kontrollen och pushen.
  krokar <- tempfile("krokar")
  dir.create(krokar)
  markor <- tempfile("markor")
  krok <- file.path(krokar, "post-commit")
  writeLines(c("#!/bin/sh",
               "unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX",
               sprintf("[ -e '%s' ] && exit 0", markor),
               sprintf("touch '%s'", markor),
               sprintf("ny=$(git --git-dir='%s' commit-tree 'data^{tree}' -p data -m annan)", bar),
               sprintf("git --git-dir='%s' update-ref refs/heads/data \"$ny\"", bar)), krok)
  Sys.chmod(krok, "755")
  withr::local_envvar(GIT_CONFIG_COUNT = "1", GIT_CONFIG_KEY_0 = "core.hooksPath", GIT_CONFIG_VALUE_0 = krokar)
  fel <- tryCatch(skicka_gammalt(datatrad(list("katalog/katalog.json" = "{\"ny\": 1}", "kartor/p/a/v1/visning.tif" = "tif")), bar),
                  error = conditionMessage)
  expect_match(fel, "samtidigt")
  expect_identical(git("-C", bar, "log", "-1", "--format=%s", "data"), "annan")
})

test_that("visningskopior (*_3006.tif) får bytas, originalen skyddas som förut", {
  bar <- bar_repo()
  skicka_gammalt(datatrad(list("katalog/katalog.json" = "{}", "kartor/p/a/v1/visning.tif" = "tif A",
                            "kartor/p/a/v1/visning_3006.tif" = "kopia A")), bar)
  expect_no_error(skicka_gammalt(datatrad(list("katalog/katalog.json" = "{}", "kartor/p/a/v1/visning.tif" = "tif A",
                                            "kartor/p/a/v1/visning_3006.tif" = "kopia B")), bar))
  expect_identical(git("-C", bar, "show", "data:kartor/p/a/v1/visning_3006.tif"), "kopia B")
  fel <- tryCatch(skicka_gammalt(datatrad(list("katalog/katalog.json" = "{}", "kartor/p/a/v1/visning.tif" = "tif B",
                                            "kartor/p/a/v1/visning_3006.tif" = "kopia B")), bar),
                  error = conditionMessage)
  expect_match(fel, "kartor/p/a/v1/visning.tif", fixed = TRUE)
})

test_that("en kollegas textändring skrivs inte över", {
  bar <- bar_repo()
  skicka_data(datatrad(list("katalog/katalog.json" = "{\"a\": 1}", "anteckning.txt" = "ett")), bar)
  a <- file.path(tempfile("a"), "data")
  b <- file.path(tempfile("b"), "data")
  hamta_data(bar, a)
  hamta_data(bar, b)
  writeLines("{\"a\": 2}", file.path(b, "katalog/katalog.json"))
  skicka_data(b, bar)
  writeLines("tva", file.path(a, "anteckning.txt"))
  fel <- tryCatch(skicka_data(a, bar), error = conditionMessage)
  expect_match(fel, "Någon annan har skickat till grenen data sedan dataträdet hämtades.", fixed = TRUE)
  expect_identical(git("-C", bar, "show", "data:katalog/katalog.json"), "{\"a\": 2}")
})

test_that("grunden följer med egna sändningar", {
  bar <- bar_repo()
  skicka_data(datatrad(list("katalog/katalog.json" = "{}")), bar)
  a <- file.path(tempfile("a"), "data")
  hamta_data(bar, a)
  writeLines("ett", file.path(a, "x.txt"))
  expect_no_error(skicka_data(a, bar))
  writeLines("tva", file.path(a, "x.txt"))
  expect_no_error(skicka_data(a, bar))
  expect_identical(.las_grund(a), git("-C", bar, "rev-parse", "data"))
})

test_that("grunden skickas inte", {
  bar <- bar_repo()
  skicka_data(datatrad(list("katalog/katalog.json" = "{}")), bar)
  a <- file.path(tempfile("a"), "data")
  hamta_data(bar, a)
  expect_true(file.exists(file.path(a, ".fiskkartor-grund")))
  writeLines("ett", file.path(a, "x.txt"))
  skicka_data(a, bar)
  expect_false(".fiskkartor-grund" %in% git("-C", bar, "ls-tree", "-r", "--name-only", "data"))
})

test_that("grunden räknas inte i kontrollera_storlek", {
  mapp <- datatrad(list("a.txt" = "a"))
  writeLines("abc", file.path(mapp, ".fiskkartor-grund"))
  expect_false(".fiskkartor-grund" %in% .filer_i(mapp))
})

test_that("utan ändringar skickas ingenting", {
  bar <- bar_repo()
  mapp <- datatrad(list("katalog/katalog.json" = "{}"))
  forsta <- skicka_data(mapp, bar)
  expect_true(attr(forsta, "skickat"))
  andra <- skicka_data(mapp, bar)
  expect_false(attr(andra, "skickat"))
  expect_identical(git("-C", bar, "rev-list", "--count", "data"), "1")
  expect_identical(git("-C", bar, "rev-parse", "data"), as.character(forsta))
  expect_identical(as.character(andra), as.character(forsta))
})

test_that("starta_pages = FALSE startar inget bygge", {
  local_mocked_bindings(.starta_pages = function(...) stop("anropad"))
  bar <- bar_repo()
  expect_no_error(skicka_data(datatrad(list("katalog/katalog.json" = "{}")), bar, starta_pages = FALSE))
})

test_that("ett dataträd utan grund fungerar som förut, men skicka_data varnar", {
  bar <- bar_repo()
  expect_no_warning(skicka_data(datatrad(list("x.txt" = "1")), bar))
  expect_warning(skicka_data(datatrad(list("x.txt" = "2")), bar),
                 paste("Dataträdet saknar skydd mot att skriva över andras ändringar (det hämtades med en äldre",
                       "version). Hämta det på nytt med hamta_data()."), fixed = TRUE)
  expect_identical(git("-C", bar, "show", "data:x.txt"), "2")
})

# Låter processen "dö" direkt efter att git push har gått klart: ett villkor som inte är ett fel, så att
# skicka_data() inte fångar det och ingen kod efter pushen körs.
dor_efter_push <- function(uttryck) {
  verklig <- .git
  with_mocked_bindings(
    tryCatch(uttryck, doden = function(e) invisible(NULL)),
    .git = function(args, mapp = NULL, natverk = FALSE, tidsgrans = 0) {
      ut <- verklig(args, mapp, natverk, tidsgrans)
      if (identical(args[1], "push")) stop(structure(class = c("doden", "condition"), list(message = "dog", call = NULL)))
      ut
    })
}

test_that("skicka_data skriver commiten som väntande före pushen och tar bort den efteråt", {
  bar <- bar_repo()
  skicka_data(datatrad(list("katalog/katalog.json" = "{}")), bar)
  a <- file.path(tempfile("a"), "data")
  hamta_data(bar, a)
  writeLines("ett", file.path(a, "x.txt"))
  vantar <- file.path(a, ".fiskkartor-grund-vantar")
  vid_push <- NA_character_
  verklig <- .git
  sha <- with_mocked_bindings(skicka_data(a, bar), .git = function(args, mapp = NULL, natverk = FALSE, tidsgrans = 0) {
    if (identical(args[1], "push") && file.exists(vantar)) vid_push <<- readLines(vantar)[1]
    verklig(args, mapp, natverk, tidsgrans)
  })
  expect_identical(vid_push, as.character(sha))
  expect_false(file.exists(vantar))
  expect_false(any(grepl("vantar", git("-C", bar, "ls-tree", "-r", "--name-only", "data"))))
  expect_false(any(grepl("vantar", .filer_i(a))))
})

test_that("en egen push som aldrig fick skriva grunden räknas som egen", {
  bar <- bar_repo()
  skicka_data(datatrad(list("katalog/katalog.json" = "{}")), bar)
  a <- file.path(tempfile("a"), "data")
  hamta_data(bar, a)
  fore <- .las_grund(a)
  writeLines("{\"kartor\": [1]}", file.path(a, "katalog", "katalog.json"))
  dor_efter_push(skicka_data(a, bar))
  # Pushen gick fram men grunden hann inte skrivas.
  pushad <- git("-C", bar, "rev-parse", "data")
  expect_false(identical(pushad, fore))
  expect_identical(.las_grund(a), fore)
  writeLines("{\"kartor\": [1, 2]}", file.path(a, "katalog", "katalog.json"))
  expect_no_error(skicka_data(a, bar))
  expect_identical(git("-C", bar, "show", "data:katalog/katalog.json"), "{\"kartor\": [1, 2]}")
  expect_identical(.las_grund(a), git("-C", bar, "rev-parse", "data"))
  expect_false(file.exists(file.path(a, ".fiskkartor-grund-vantar")))
})

test_that("en väntande push som inte kom fram hindrar inget och tas bort vid nästa skickning", {
  bar <- bar_repo()
  skicka_data(datatrad(list("katalog/katalog.json" = "{}")), bar)
  a <- file.path(tempfile("a"), "data")
  hamta_data(bar, a)
  writeLines("ett", file.path(a, "x.txt"))
  writeLines(strrep("0", 40), file.path(a, ".fiskkartor-grund-vantar"))
  expect_no_error(skicka_data(a, bar))
  expect_identical(git("-C", bar, "show", "data:x.txt"), "ett")
  expect_false(file.exists(file.path(a, ".fiskkartor-grund-vantar")))
})
