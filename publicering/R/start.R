# Hjälpfunktioner för startskriptet verktyg/starta-redigering.R. Skriptet läser in den här filen med
# source() innan paketet är installerat, så filen får bara innehålla funktionsdefinitioner och bara
# använda basR (och digest, som skriptet installerar först).

.installationsstamp <- function() {
  file.path(tools::R_user_dir("fiskkartor", "cache"), "installerad.txt")
}

# sha256 av DESCRIPTION, NAMESPACE, R/* och inst/** (inte tests), oberoende av tidsstämplar.
.paketets_hash <- function(kalla = "publicering") {
  filer <- c(
    file.path(kalla, c("DESCRIPTION", "NAMESPACE")),
    list.files(file.path(kalla, "R"), full.names = TRUE, recursive = TRUE),
    list.files(file.path(kalla, "inst"), full.names = TRUE, recursive = TRUE)
  )
  filer <- filer[file.exists(filer)]
  rel <- substring(normalizePath(filer, winslash = "/"), nchar(normalizePath(kalla, winslash = "/")) + 2)
  ordning <- order(rel, method = "radix")
  rel <- rel[ordning]
  filer <- filer[ordning]
  hashar <- vapply(filer, function(f) digest::digest(file = f, algo = "sha256"), character(1))
  digest::digest(paste(rel, hashar, sep = " ", collapse = "\n"), algo = "sha256", serialize = FALSE)
}

.fiskkartor_installerat <- function(paket = "fiskkartor") length(find.package(paket, quiet = TRUE)) > 0

# Stampeln har tre rader: paketets hash, biblioteket paketet installerades i och R-versionen. En ny
# R-version har ett eget, tomt bibliotek och ska ge en ny installation trots att hashen stämmer.
.stampel_nu <- function(kalla, bibliotek) {
  c(.paketets_hash(kalla), normalizePath(bibliotek, winslash = "/", mustWork = FALSE),
    paste(R.version$major, R.version$minor, sep = "."))
}

# Sant om paketet saknas, eller om koden i repot, biblioteket eller R-versionen skiljer sig från det
# som installerades senast.
.behover_installeras <- function(kalla = "publicering", stamp = .installationsstamp(),
                                 installerat = .fiskkartor_installerat(), bibliotek = .libPaths()[1]) {
  if (!isTRUE(installerat) || !file.exists(stamp)) return(TRUE)
  sparad <- trimws(readLines(stamp, warn = FALSE))
  !identical(sparad, .stampel_nu(kalla, bibliotek))
}

# Anropas efter en lyckad installation.
.spara_installerad <- function(kalla = "publicering", stamp = .installationsstamp(),
                               bibliotek = .libPaths()[1]) {
  dir.create(dirname(stamp), recursive = TRUE, showWarnings = FALSE)
  writeLines(.stampel_nu(kalla, bibliotek), stamp)
  invisible(stamp)
}

# En avbruten installation lämnar 00LOCK-<mapp> kvar i biblioteket, och då vägrar R installera igen.
.ta_bort_last <- function(bibliotek, mapp = "publicering") {
  last <- file.path(bibliotek, paste0("00LOCK-", mapp))
  dir.exists(last) && unlink(last, recursive = TRUE) == 0
}

.bibliotek_skrivbart <- function(bibliotek) file.access(bibliotek, 2) == 0

# CRAN-paket ur Depends och Imports i DESCRIPTION som inte är installerade.
.saknade_paket <- function(kalla = "publicering",
                           finns = function(p) nzchar(system.file(package = p))) {
  d <- read.dcf(file.path(kalla, "DESCRIPTION"), fields = c("Depends", "Imports"))
  paket <- trimws(unlist(strsplit(paste(stats::na.omit(as.vector(d)), collapse = ","), ",")))
  paket <- trimws(sub("\\(.*$", "", paket))
  paket <- setdiff(paket[nzchar(paket)], c("R", rownames(utils::installed.packages(priority = "base"))))
  paket[!vapply(paket, finns, logical(1))]
}
