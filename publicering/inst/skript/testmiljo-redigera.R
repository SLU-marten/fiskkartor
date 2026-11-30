# Testmiljö för redigeringsverktyget: används av testet från början till slut (webb/tests/redigera/hela.spec.ts)
# och går att köra för hand för att prova verktyget utan riktiga data. Kör från repots rot, med UTF-8:
#   LANG=C.UTF-8 Rscript publicering/inst/skript/testmiljo-redigera.R <mapp> <port>
#
# <mapp> ska vara ny eller tom. Skriptet
# - installerar paketet ur publicering/ i <mapp>/bibliotek (bakgrundsjobben laddar det därifrån, som hos
#   användarna), så att testet kör koden i repot och inte en äldre installerad kopia;
# - bygger testmiljön med redigeringsmiljo() ur tests/testthat/helper-redigera.R: <mapp>/origin.git (bart, med
#   main och grenen data), <mapp>/repo (klonen med katalogen), <mapp>/filrot (två testraster; "NMK Trål/Gädda
#   uppväxt.tif" har NFD-namn på disken), <mapp>/data (dataträdet), <mapp>/installningar.json och <mapp>/cache;
# - startar redigera(port, oppna = FALSE, installningsfil = "<mapp>/installningar.json",
#   cachemapp = "<mapp>/cache") och skriver adressen med nyckel till <mapp>/adress.txt.
#
# Användarens egna inställningar, cache, repo och dataträd rörs aldrig: R:s användarmappar pekas om till
# <mapp>/r-config, r-cache och r-data (de ska förbli tomma), git läser inte användarens globala inställningar,
# GitHub-nycklarna tas bort ur miljön, och gh byts mot en attrapp som bara skriver sina argument till
# <mapp>/gh-anrop.txt. Origin är en lokal mapp, så inget når GitHub. Allt ärvs av bakgrundsjobben.
# Stoppa servern med Ctrl+C.

stoppa <- function(...) {
  cat("\n", paste0(...), "\n", sep = "", file = stderr())
  quit(save = "no", status = 1)
}

argument <- commandArgs(trailingOnly = TRUE)
if (length(argument) != 2) stoppa("Ange mappen och porten: Rscript testmiljo-redigera.R <mapp> <port>")
port <- suppressWarnings(as.integer(argument[2]))
if (is.na(port) || port < 1024 || port > 65535) stoppa("Porten måste vara ett tal mellan 1024 och 65535.")
if (!isTRUE(l10n_info()[["UTF-8"]])) stoppa("Kör skriptet med UTF-8, till exempel LANG=C.UTF-8.")

# Repots publicering/ ligger två nivåer ovanför skriptet (publicering/inst/skript/).
skriptfil <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])
if (is.na(skriptfil)) stoppa("Skriptet måste köras med Rscript.")
kalla <- normalizePath(file.path(dirname(normalizePath(skriptfil, winslash = "/")), "..", ".."),
                       winslash = "/", mustWork = FALSE)
hjalpfil <- file.path(kalla, "tests", "testthat", "helper-redigera.R")
if (!file.exists(file.path(kalla, "DESCRIPTION")) || !file.exists(hjalpfil)) {
  stoppa("Hittar inte publicering/tests/testthat/helper-redigera.R. Kör skriptet ur repot, inte ur ett installerat paket.")
}

mapp <- argument[1]
if (dir.exists(mapp) && length(list.files(mapp, all.files = TRUE, no.. = TRUE)) > 0) {
  stoppa("Mappen ", mapp, " är inte tom. Ange en ny eller tom mapp.")
}
dir.create(mapp, recursive = TRUE, showWarnings = FALSE)
mapp <- normalizePath(mapp, winslash = "/")

# ---- Avskärmning från användarens filer och från GitHub ----------------------------------------
gitconfig <- file.path(mapp, "gitconfig")
invisible(file.create(gitconfig))
Sys.setenv(R_USER_CONFIG_DIR = file.path(mapp, "r-config"),
           R_USER_CACHE_DIR = file.path(mapp, "r-cache"),
           R_USER_DATA_DIR = file.path(mapp, "r-data"),
           GIT_CONFIG_GLOBAL = gitconfig,
           GIT_CONFIG_NOSYSTEM = "1",
           GIT_TERMINAL_PROMPT = "0")
Sys.unsetenv(c("GITHUB_PAT", "GITHUB_TOKEN", "GH_TOKEN"))
bin <- file.path(mapp, "bin")
dir.create(bin)
gh <- file.path(bin, "gh")
writeLines(c("#!/bin/sh", paste("echo \"$@\" >>", shQuote(file.path(mapp, "gh-anrop.txt"))), "exit 1"), gh)
Sys.chmod(gh, "755")
Sys.setenv(PATH = paste(bin, Sys.getenv("PATH"), sep = .Platform$path.sep))

# ---- Paketet ur repot, installerat i <mapp>/bibliotek ------------------------------------------
bibliotek <- file.path(mapp, "bibliotek")
dir.create(bibliotek)
logg <- file.path(mapp, "installation.log")
message("Installerar paketet i ", bibliotek, " ...")
status <- system2(file.path(R.home("bin"), "R"),
                  c("CMD", "INSTALL", "--no-multiarch", shQuote(paste0("--library=", bibliotek)), shQuote(kalla)),
                  stdout = logg, stderr = logg)
if (!identical(status, 0L)) stoppa("Installationen misslyckades:\n", paste(readLines(logg), collapse = "\n"))
tidigare <- Sys.getenv("R_LIBS")
Sys.setenv(R_LIBS = paste(c(bibliotek, if (nzchar(tidigare)) tidigare), collapse = .Platform$path.sep))
.libPaths(c(bibliotek, .libPaths()))
suppressPackageStartupMessages(library(fiskkartor, lib.loc = bibliotek))

# ---- Testmiljön --------------------------------------------------------------------------------
# Hjälpfilens funktioner körs i en miljö under paketets namnrymd, så att de når de interna funktionerna.
hjalp <- new.env(parent = asNamespace("fiskkartor"))
sys.source(hjalpfil, envir = hjalp, keep.source = FALSE)
message("Bygger testmiljön i ", mapp, " ...")
m <- hjalp$redigeringsmiljo(rot = mapp, port = port)
# Med REDIGERA_UTAN_GRUND=1 saknar dataträdet grundfilerna, som ett träd hämtat med en äldre version av
# hamta_data(). Verktyget ska då ge det en grund när det startar (trädet är likadant som grenen data).
if (identical(Sys.getenv("REDIGERA_UTAN_GRUND"), "1")) {
  unlink(file.path(m$data, c(".fiskkartor-grund", ".fiskkartor-grund.json")))
}
remote <- fiskkartor:::.remote_av(m$repo)
if (!is.null(fiskkartor:::.github_repo(remote))) stoppa("Testmiljöns origin pekar på GitHub (", remote, "). Avbryter.")

# ---- Servern -----------------------------------------------------------------------------------
# redigera() skriver adressen med nyckel som ett meddelande; den fångas och skrivs till adress.txt
# (först till en tillfällig fil, så att ingen läser en halv adress).
skriv_adress <- function(text) {
  adress <- regmatches(text, regexpr("http://127\\.0\\.0\\.1:[0-9]+/\\?nyckel=[0-9a-f]+", text))
  if (length(adress) != 1) return(invisible())
  tmp <- file.path(mapp, "adress.txt.tmp")
  writeLines(adress, tmp)
  file.rename(tmp, file.path(mapp, "adress.txt"))
}
withCallingHandlers(
  redigera(port = port, oppna = FALSE, installningsfil = m$installningsfil, cachemapp = m$cachemapp),
  message = function(h) skriv_adress(conditionMessage(h))
)
