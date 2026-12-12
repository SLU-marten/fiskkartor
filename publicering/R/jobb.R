# Bakgrundsjobb: allt långsamt körs i en egen R-process (httpuv kör R i en enda tråd) som
# rapporterar förlopp i <mapp>/<id>/status.json (formen Jobb: id, typ, tillstand, andel,
# meddelande, resultat). Övriga filer i jobbmappen: arg.json, startad, pid, avbryt, stdout.log, stderr.log.

.jobbmapp <- function(cachemapp = .cachemapp()) file.path(cachemapp, "jobb")

.ANDRANDE_JOBB <- c("publicera", "skicka", "borja_om", "hamta_data")

.rscript <- function() {
  namn <- if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript"
  f <- file.path(R.home("bin"), namn)
  if (file.exists(f)) return(f)
  # Debian och Ubuntu lägger Rscript utanför R.home("bin")
  Sys.which("Rscript")[[1]]
}

.jobbtyp <- function(typ) {
  f <- JOBBTYPER[[typ]]
  if (is.null(f)) stop("Okänd jobbtyp: ", typ, call. = FALSE)
  f
}

# Sekunder som avbryt_jobb väntar på att jobbet själv stannar innan processen dödas.
.avbrytfrist <- function() 5

.nu <- function() format(Sys.time(), "%Y-%m-%dT%H:%M:%OS3", tz = "UTC")

.json_jobb <- function(x, sokvag) {
  .skriv_atomiskt(function(tmp) {
    jsonlite::write_json(x, tmp, auto_unbox = TRUE, null = "null", na = "null", digits = NA,
                         force = TRUE)
  }, sokvag)
}

.skriv_status <- function(dir, typ, tillstand, andel = NULL, meddelande = "", resultat = NULL) {
  .json_jobb(list(id = basename(dir), typ = typ, tillstand = tillstand,
                  andel = if (is.null(andel)) NULL else as.numeric(andel),
                  meddelande = meddelande, resultat = resultat),
             file.path(dir, "status.json"))
}

# Vila (sekunder) mellan omförsök när status.json är låst (på Windows kan omdöpningen krocka
# med att servern läser filen).
.statusvila <- function() 0.05

# Skriver status med omförsök och kastar aldrig; ger TRUE om skrivningen lyckades.
.skriv_status_forsok <- function(..., forsok = 5) {
  for (i in seq_len(forsok)) {
    ok <- tryCatch({ .skriv_status(...); TRUE }, error = function(e) FALSE)
    if (ok) return(TRUE)
    Sys.sleep(.statusvila())
  }
  FALSE
}

# Skriver ett R-stränglitteral med allt utanför ASCII som \U{...}, så att sökvägar med
# svenska tecken överlever en Rscript -e på Windows oavsett teckentabell.
.rlitteral <- function(x) {
  tecken <- utf8ToInt(enc2utf8(x))
  delar <- vapply(tecken, function(k) {
    if (k == 34L) "\\\""
    else if (k == 92L) "\\\\"
    else if (k < 32L || k > 126L) sprintf("\\U{%x}", k)
    else intToUtf8(k)
  }, "")
  paste0("\"", paste(delar, collapse = ""), "\"")
}

.paket_installerat <- function() {
  system.file(package = "fiskkartor") != "" &&
    !(requireNamespace("pkgload", quietly = TRUE) && pkgload::is_dev_package("fiskkartor"))
}

# Processen skriver sin pid innan paketet läses in. Att läsa in paketet kan ta lång tid när många jobb
# startar samtidigt (särskilt med pkgload::load_all på Windows), och ett jobb utan pid efter 60 s räknas
# som dött (jobb_lage), så att de första filerna i en ny omgång annars kunde få "Jobbets process
# stannade oväntat" fast processen bara höll på att starta.
.jobbuttryck <- function(fil) {
  fil <- normalizePath(fil, winslash = "/", mustWork = FALSE)
  pid <- sprintf("writeLines(as.character(Sys.getpid()), %s)", .rlitteral(file.path(dirname(fil), "pid")))
  fil <- .rlitteral(fil)
  if (.paket_installerat()) {
    sprintf("%s; library(fiskkartor); fiskkartor:::kor_jobb(%s)", pid, fil)
  } else {
    kalla <- .rlitteral(normalizePath(getNamespaceInfo("fiskkartor", "path"), winslash = "/",
                                      mustWork = FALSE))
    sprintf("%s; pkgload::load_all(%s, quiet = TRUE); kor_jobb(%s)", pid, kalla, fil)
  }
}

.starta_process <- function(fil, dir) {
  system2(.rscript(), c("-e", shQuote(.jobbuttryck(fil))), wait = FALSE,
          stdout = file.path(dir, "stdout.log"), stderr = file.path(dir, "stderr.log"))
  invisible(NULL)
}

# Sant när processen `pid` lever och är en R-process. Ett dött jobbs pid kan ha återanvänts av en annan
# process (vanligt på Windows, och efter en omstart av datorn): då ska jobbet inte räknas som pågående,
# och avbryt_jobb() får inte döda den andra processen. På Windows är jobbets process Rterm.exe (som
# Rscript.exe startar) och på Linux och macOS R.
.lever <- function(pid) {
  pid <- as.integer(pid)
  if (is.na(pid)) return(FALSE)
  if (.Platform$OS.type == "windows") {
    ut <- tryCatch(suppressWarnings(system2("tasklist", c("/FI", sprintf("\"PID eq %d\"", pid), "/FO", "CSV", "/NH"),
                                            stdout = TRUE, stderr = FALSE)),
                   error = function(e) character())
    rader <- grep('^"', ut, value = TRUE)
    if (!length(rader)) return(FALSE)
    falt <- tryCatch(utils::read.csv(text = rader, header = FALSE, stringsAsFactors = FALSE,
                                     colClasses = "character"),
                     error = function(e) NULL)
    if (is.null(falt) || ncol(falt) < 2) return(FALSE)
    any(falt[[2]] == as.character(pid) & grepl("^R(term|script)?\\.exe$", falt[[1]], ignore.case = TRUE))
  } else {
    if (!isTRUE(tools::pskill(pid, 0L))) return(FALSE)
    if (!nzchar(Sys.which("ps"))) return(TRUE)
    namn <- tryCatch(suppressWarnings(system2("ps", c("-p", pid, "-o", "comm="), stdout = TRUE, stderr = FALSE)),
                     error = function(e) character())
    length(namn) > 0 && grepl("(^|/)R$", trimws(namn[1]))
  }
}

.doda <- function(pid) invisible(tools::pskill(as.integer(pid)))

.las_status <- function(dir) {
  fil <- file.path(dir, "status.json")
  for (forsok in 1:5) {  # på Windows kan en läsning krocka med en pågående omdöpning
    s <- tryCatch(jsonlite::read_json(fil, simplifyVector = FALSE), error = function(e) NULL)
    if (!is.null(s)) return(s)
    Sys.sleep(0.02)
  }
  NULL
}

.las_pid <- function(dir) {
  f <- file.path(dir, "pid")
  if (!file.exists(f)) return(NA_integer_)
  suppressWarnings(as.integer(readLines(f, n = 1L, warn = FALSE)))
}

.jobb_pagar <- function(mapp) {
  ids <- list.dirs(mapp, full.names = FALSE, recursive = FALSE)
  for (id in ids) {
    dir <- file.path(mapp, id)
    s <- tryCatch(jobb_lage(id, mapp), error = function(e) NULL)
    if (is.null(s)) {
      # Statusen gick inte att läsa (t.ex. låst av en pågående omdöpning): räkna jobbet som
      # pågående om det startades nyligen och processen inte är känd som död.
      pid <- .las_pid(dir)
      if (!is.na(pid) && !.lever(pid)) next
      startad <- tryCatch(as.POSIXct(readLines(file.path(dir, "startad"), n = 1L, warn = FALSE),
                                     format = "%Y-%m-%dT%H:%M:%OS", tz = "UTC"),
                          error = function(e) NA)
      if (is.na(startad) || as.numeric(difftime(Sys.time(), startad, units = "secs")) > 600) next
    } else if (!identical(s$tillstand, "pagar")) {
      next
    }
    j <- tryCatch(jsonlite::read_json(file.path(dir, "arg.json"), simplifyVector = FALSE),
                  error = function(e) NULL)
    if (is.null(j) || isTRUE(j$andrar)) return(TRUE)
  }
  FALSE
}

starta_jobb <- function(typ, arg, mapp = .jobbmapp(), andrar = typ %in% .ANDRANDE_JOBB) {
  dir.create(mapp, recursive = TRUE, showWarnings = FALSE)
  if (andrar && .jobb_pagar(mapp)) {
    stop(structure(class = c("fiskkartor_upptagen", "error", "condition"),
                   list(message = "Ett jobb pågår redan. Vänta tills det är klart.", call = NULL)))
  }
  id <- format(Sys.time(), "%Y%m%d-%H%M%S-", tz = "UTC")
  id <- paste0(id, paste(sample(c(letters, 0:9), 6, replace = TRUE), collapse = ""))
  dir <- file.path(mapp, id)
  dir.create(dir, recursive = TRUE)
  .json_jobb(list(typ = typ, arg = arg, andrar = andrar), file.path(dir, "arg.json"))
  writeLines(.nu(), file.path(dir, "startad"))
  .skriv_status(dir, typ, "pagar", NULL, "Startar")
  .starta_process(file.path(dir, "arg.json"), dir)
  id
}

kor_jobb <- function(fil) {
  dir <- dirname(normalizePath(fil, winslash = "/", mustWork = TRUE))
  writeLines(as.character(Sys.getpid()), file.path(dir, "pid"))
  j <- jsonlite::read_json(fil, simplifyVector = FALSE)
  typ <- j$typ
  # Avbrutet innan processen hann starta: skriv inte över en sluttillstånd och kör inget.
  s0 <- .las_status(dir)
  if (!is.null(s0) && !identical(s0$tillstand, "pagar")) return(invisible(NULL))
  if (file.exists(file.path(dir, "avbryt"))) {
    .skriv_status_forsok(dir, typ, "avbrutet", NULL, "Avbrutet", forsok = 40)
    return(invisible(NULL))
  }
  # `resultat`: ett delresultat (till exempel de miniatyrer som är klara). Det står kvar i status.json
  # tills ett nytt delresultat eller slutresultatet ersätter det.
  delresultat <- NULL
  framsteg <- function(andel = NULL, text = "", resultat = NULL) {
    if (file.exists(file.path(dir, "avbryt"))) stop("avbrutet", call. = FALSE)
    if (!is.null(resultat)) delresultat <<- resultat
    .skriv_status_forsok(dir, typ, "pagar", andel, text, delresultat)  # förloppet är bästa möjliga
    invisible(NULL)
  }
  tryCatch({
    .skriv_status_forsok(dir, typ, "pagar", 0, "Startar")
    resultat <- .jobbtyp(typ)(j$arg, framsteg)
    .skriv_status_forsok(dir, typ, "klar", 1, "Klart", resultat, forsok = 40)
  }, error = function(e) {
    if (identical(conditionMessage(e), "avbrutet")) {
      .skriv_status_forsok(dir, typ, "avbrutet", NULL, "Avbrutet", forsok = 40)
    } else {
      .skriv_status_forsok(dir, typ, "fel", NULL, conditionMessage(e), forsok = 40)
    }
  })
  invisible(NULL)
}

jobb_lage <- function(id, mapp = .jobbmapp()) {
  dir <- file.path(mapp, id)
  s <- .las_status(dir)
  if (is.null(s)) stop("Jobbet finns inte: ", id, call. = FALSE)
  if (identical(s$tillstand, "pagar")) {
    pid <- .las_pid(dir)
    dott <- FALSE
    if (is.na(pid)) {
      startad <- tryCatch(as.POSIXct(readLines(file.path(dir, "startad"), n = 1L, warn = FALSE),
                                     format = "%Y-%m-%dT%H:%M:%OS", tz = "UTC"),
                          error = function(e) NA)
      dott <- !is.na(startad) && as.numeric(difftime(Sys.time(), startad, units = "secs")) > 60
    } else {
      dott <- !.lever(pid)
    }
    if (dott) {
      s2 <- .las_status(dir)  # jobbet kan ha hunnit bli klart precis innan processen försvann
      if (!is.null(s2) && !identical(s2$tillstand, "pagar")) {
        s <- s2
      } else {
        logg <- file.path(dir, "stderr.log")
        rader <- if (file.exists(logg)) readLines(logg, warn = FALSE, encoding = "UTF-8") else character()
        slut <- paste(utils::tail(rader, 20), collapse = "\n")
        text <- "Jobbets process stannade oväntat."
        if (nzchar(slut)) text <- paste0(text, "\n", slut)
        .skriv_status(dir, s$typ, "fel", NULL, text)
        s <- .las_status(dir)
      }
    }
  }
  s
}

avbryt_jobb <- function(id, mapp = .jobbmapp()) {
  dir <- file.path(mapp, id)
  file.create(file.path(dir, "avbryt"))
  slut <- Sys.time() + .avbrytfrist()
  s <- jobb_lage(id, mapp)
  while (identical(s$tillstand, "pagar") && Sys.time() < slut) {
    Sys.sleep(0.1)
    s <- jobb_lage(id, mapp)
  }
  if (identical(s$tillstand, "pagar")) {
    pid <- .las_pid(dir)
    # Bara en levande R-process som inte är servern själv: pid:en kan ha bytt ägare (se .lever).
    if (!is.na(pid) && pid != Sys.getpid() && .lever(pid)) .doda(pid)
    .skriv_status(dir, s$typ, "avbrutet", NULL, "Avbrutet")
    s <- jobb_lage(id, mapp)
  }
  s
}
