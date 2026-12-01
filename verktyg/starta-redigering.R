# Startskript för redigeringsverktyget. Körs av "Redigera fiskkartor.bat" och "redigera.command" med
# Rscript. Installerar saknade CRAN-paket (efter en fråga), installerar paketet fiskkartor från repots
# mapp publicering/ när koden har ändrats, och kör sedan fiskkartor::redigera().
# Funktionerna i publicering/R/start.R läses in härifrån, så att de finns före första installationen.

fel_och_sluta <- function(...) {
  cat("\n", paste0(...), "\n", sep = "", file = stderr())
  quit(save = "no", status = 1)
}

# Repots rot är mappen ovanför verktyg/, vilken mapp skriptet än körs från. Startfilen på Windows läser
# in skriptet med source() och säger var det ligger i FISKKARTOR_START: med Rscript <fil> håller R filen
# öppen så länge verktyget kör, och då kan Windows inte byta ut den när verktyget hämtar en ny version.
skriptfil <- Sys.getenv("FISKKARTOR_START")
if (!nzchar(skriptfil)) skriptfil <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])
if (is.na(skriptfil) || !file.exists(skriptfil)) fel_och_sluta("Startskriptet måste köras med Rscript.")
repo <- normalizePath(file.path(dirname(normalizePath(skriptfil, winslash = "/")), ".."),
                      winslash = "/", mustWork = TRUE)
kalla <- file.path(repo, "publicering")
if (!file.exists(file.path(kalla, "DESCRIPTION"))) {
  fel_och_sluta("Hittar inte mappen publicering i ", repo, ". Kör startfilen från fiskkartor-mappen.")
}
source(file.path(kalla, "R", "start.R"), encoding = "UTF-8")

# Användarens egen paketmapp (som R själv skapar den) om den saknas.
anvandarmapp <- Sys.getenv("R_LIBS_USER")
if (nzchar(anvandarmapp)) {
  dir.create(anvandarmapp, recursive = TRUE, showWarnings = FALSE)
  .libPaths(anvandarmapp)
}
bibliotek <- .libPaths()[1]

# Ett svar från konsolen. Rscript är inte interaktivt, så frågan läses från stdin; tomt (stdin stängd)
# räknas som nej.
fraga_ja <- function(text) {
  cat(text, " (j/n): ", sep = "")
  flush(stdout())
  inmatning <- file("stdin")
  on.exit(close(inmatning))
  svar <- tryCatch(readLines(inmatning, n = 1, warn = FALSE), error = function(e) character())
  length(svar) == 1 && grepl("^\\s*(j|ja|y|yes)\\s*$", svar, ignore.case = TRUE)
}

saknas <- .saknade_paket(kalla)
if (length(saknas) > 0) {
  cat("Följande R-paket saknas och behövs: ", paste(saknas, collapse = ", "), "\n", sep = "")
  if (!fraga_ja("Får de installeras från CRAN?")) {
    fel_och_sluta("Paketen ", paste(saknas, collapse = ", "), " saknas. Installera dem och försök igen, ",
                  "eller starta om och svara j på frågan.")
  }
  # Färdiga binärpaket på Windows och macOS: utan Rtools går det inte att kompilera terra och sf.
  options(install.packages.compile.from.source = "never")
  if (is.null(getOption("repos")) || identical(unname(getOption("repos")["CRAN"]), "@CRAN@")) {
    options(repos = c(CRAN = "https://cloud.r-project.org"))
  }
  typ <- if (.Platform$OS.type == "windows" || Sys.info()[["sysname"]] == "Darwin") "binary" else getOption("pkgType")
  tryCatch(
    utils::install.packages(saknas, lib = bibliotek, type = typ, dependencies = c("Depends", "Imports")),
    error = function(e) fel_och_sluta("Kunde inte installera ", paste(saknas, collapse = ", "), ": ",
                                      conditionMessage(e))
  )
  kvar <- .saknade_paket(kalla)
  if (length(kvar) > 0) {
    fel_och_sluta("Installationen av ", paste(kvar, collapse = ", "), " lyckades inte. ",
                  "Kontrollera internetanslutningen och försök igen.")
  }
}

if (.behover_installeras(kalla, bibliotek = bibliotek)) {
  if (!.bibliotek_skrivbart(bibliotek)) {
    fel_och_sluta("Det går inte att skriva i R:s paketmapp ", bibliotek, ". Be en administratör om hjälp ",
                  "eller installera R för bara dig själv.")
  }
  last <- .ta_bort_last(bibliotek)
  if (identical(last, "pagar")) {
    fel_och_sluta("Verktyget installeras redan i ett annat fönster. Vänta tills det är klart och försök igen.")
  }
  if (identical(last, "borttagen")) {
    cat("En tidigare installation avbröts. Städar upp och försöker igen.\n")
  }
  cat("Installerar redigeringsverktyget (det tar en stund) ...\n")
  # Ingen kompilerad kod, så Rtools behövs inte.
  status <- system2(file.path(R.home("bin"), "R"),
                    c("CMD", "INSTALL", "--no-multiarch",
                      shQuote(paste0("--library=", bibliotek)), shQuote(kalla)))
  if (!identical(status, 0L)) {
    fel_och_sluta("Installationen av redigeringsverktyget misslyckades (se meddelandena ovan).")
  }
  .spara_installerad(kalla, bibliotek = bibliotek)
}

tryCatch(
  fiskkartor::redigera(oppna = TRUE, repo = repo),
  error = function(e) fel_och_sluta("Redigeringsverktyget stannade: ", conditionMessage(e))
)
