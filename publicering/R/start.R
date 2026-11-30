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

# Söker bara i det bibliotek paketet installeras i (NULL: alla), så att en gammal kopia i något annat
# bibliotek inte döljer att paketet saknas här.
.fiskkartor_installerat <- function(paket = "fiskkartor", bibliotek = NULL) {
  length(find.package(paket, lib.loc = bibliotek, quiet = TRUE)) > 0
}

# Stampeln har tre rader: paketets hash, biblioteket paketet installerades i och R-versionen. En ny
# R-version har ett eget, tomt bibliotek och ska ge en ny installation trots att hashen stämmer.
.stampel_nu <- function(kalla, bibliotek) {
  c(.paketets_hash(kalla), normalizePath(bibliotek, winslash = "/", mustWork = FALSE),
    paste(R.version$major, R.version$minor, sep = "."))
}

# Sant om paketet saknas, eller om koden i repot, biblioteket eller R-versionen skiljer sig från det
# som installerades senast.
.behover_installeras <- function(kalla = "publicering", stamp = .installationsstamp(),
                                 installerat = .fiskkartor_installerat(bibliotek = bibliotek),
                                 bibliotek = .libPaths()[1]) {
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
# Ett nytt lås hör till en installation som pågår i ett annat fönster och lämnas kvar. Svar:
# "ingen" (inget lås), "borttagen" (gammalt lås) eller "pagar" (nytt lås).
.ta_bort_last <- function(bibliotek, mapp = "publicering", aldre_an = 600) {
  last <- file.path(bibliotek, paste0("00LOCK-", mapp))
  if (!dir.exists(last)) return("ingen")
  alder <- as.numeric(difftime(Sys.time(), file.mtime(last), units = "secs"))
  if (is.na(alder) || alder < aldre_an) return("pagar")
  unlink(last, recursive = TRUE)
  if (dir.exists(last)) "pagar" else "borttagen"
}

# Provar som install.packages: skapa och ta bort en mapp med eget namn (file.access ljuger på
# nätverksdiskar och i omdirigerade AppData-mappar på Windows).
.bibliotek_skrivbart <- function(bibliotek) {
  prov <- file.path(bibliotek, paste0("_fiskkartor_prov_", Sys.getpid()))
  lyckades <- suppressWarnings(dir.create(prov, showWarnings = FALSE))
  if (lyckades) unlink(prov, recursive = TRUE)
  lyckades
}

# CRAN-paket ur Depends och Imports i DESCRIPTION som inte är installerade.
.saknade_paket <- function(kalla = "publicering",
                           finns = function(p) nzchar(system.file(package = p))) {
  d <- read.dcf(file.path(kalla, "DESCRIPTION"), fields = c("Depends", "Imports"))
  paket <- trimws(unlist(strsplit(paste(stats::na.omit(as.vector(d)), collapse = ","), ",")))
  paket <- trimws(sub("\\(.*$", "", paket))
  paket <- setdiff(paket[nzchar(paket)], c("R", rownames(utils::installed.packages(priority = "base"))))
  paket[!vapply(paket, finns, logical(1))]
}
