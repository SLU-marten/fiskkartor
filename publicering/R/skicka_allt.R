# Skicka allt: dataträdet till grenen data (utan Pages-bygge) och sedan katalogen och silhuetterna
# till main (som bygger sajten en gång). Och "börja om": spara de egna raderna och hämta andras version.

.SILHUETTJSON <- "webb/src/assets/arter/silhuetter.json"

.remote_av <- function(repo) .git(c("remote", "get-url", "origin"), repo)[1]

# Katalogens poster (id -> post) ur en katalog.json, eller tom lista när filen saknas.
.poster_ur_json <- function(text) {
  k <- tryCatch(jsonlite::fromJSON(paste(text, collapse = "\n"), simplifyVector = FALSE)$kartor,
                error = function(e) list())
  ids <- vapply(k, function(p) as.character(p$id)[1], "")
  stats::setNames(k, ids)
}

# katalog/katalog.json på grenen `gren` i `remote`, läst utan att röra något: ett tillfälligt tomt
# git-bibliotek hämtar grenen. Tom lista när grenen saknas.
.poster_pa_grenen <- function(remote, gren) {
  if (!.gren_finns(remote, gren)) return(list())
  arbets <- tempfile("las")
  on.exit(unlink(arbets, recursive = TRUE, force = TRUE), add = TRUE)
  .git(c("init", "--quiet", arbets))
  .git(c("fetch", "--quiet", "--depth", "1", remote, gren), arbets, natverk = TRUE)
  r <- .git_utfall(c("show", "FETCH_HEAD:katalog/katalog.json"), arbets)
  if (!r$ok) return(list())
  .poster_ur_json(r$utskrift)
}

.data_flyttad_text <- function(gren) {
  sprintf("Någon annan har skickat till grenen %s sedan dataträdet hämtades. Börja om från deras version.", gren)
}

# Hinder för att skicka dataträdet. Tomt när inget hindrar.
.hinder_data <- function(inst, remote, gren = "data") {
  if (is.null(inst$data) || !nzchar(inst$data) || !dir.exists(inst$data)) {
    return("Dataträdet finns inte. Ange en datamapp i inställningarna.")
  }
  grund <- .las_grund(inst$data)
  nu <- tryCatch({
    ut <- .git(c("ls-remote", "--heads", remote, paste0("refs/heads/", gren)), natverk = TRUE)
    if (length(ut)) strsplit(ut[1], "[[:space:]]+")[[1]][1] else ""
  }, error = function(e) NULL)
  if (is.null(nu)) return("Kunde inte nå GitHub, så inget skickades. Kontrollera nätverket och försök igen.")
  if (!is.null(grund) && !identical(grund, nu)) return(.data_flyttad_text(gren))
  character(0)
}

# Filer i `filer` som skiljer sig från (eller saknas på) origin/main.
.skilda_filer_mot_main <- function(repo, filer) {
  filer <- filer[file.exists(file.path(repo, filer))]
  pa_main <- .git_utfall(c("ls-tree", "--name-only", "origin/main", "--", filer), repo)$utskrift
  nya <- setdiff(filer, pa_main)
  gamla <- intersect(filer, pa_main)
  andrade <- if (length(gamla)) {
    .git(c("-c", "core.quotepath=off", "diff", "--name-only", "origin/main", "--", gamla), repo)
  } else character(0)
  c(nya, andrade)
}

.silhuettnamn_som_skiljer <- function(repo) {
  lokal <- file.path(repo, .SILHUETTJSON)
  if (!file.exists(lokal)) return(character(0))
  nu <- tryCatch(jsonlite::read_json(lokal, simplifyVector = FALSE), error = function(e) list())
  r <- .git_utfall(c("show", paste0("origin/main:", .SILHUETTJSON)), repo)
  fore <- if (r$ok) tryCatch(jsonlite::fromJSON(paste(r$utskrift, collapse = "\n"), simplifyVector = FALSE),
                             error = function(e) list()) else list()
  namn <- names(nu)
  namn[!vapply(namn, function(n) n %in% names(fore) && identical(nu[[n]], fore[[n]]), TRUE)]
}

#' Vad som skickas nu och vad som hindrar det. Ändrar ingenting i repot eller i dataträdet.
#' `kartor`: kartor vars post i dataträdets katalog.json skiljer sig från (eller saknas i) grenen data;
#' `katalog`: katalogfilerna skiljer sig från origin/main; `silhuetter`: artnamn med ny eller ändrad
#' silhuett; `hinder`: svenska texter från förkontrollerna.
vad_skickas <- function(inst) {
  remote <- .remote_av(inst$repo)
  hinder <- c(.hinder_data(inst, remote), .hinder_lage(git_lage(inst$repo)))
  lokala <- if (!is.null(inst$data) && nzchar(inst$data) &&
                file.exists(file.path(inst$data, "katalog", "katalog.json"))) {
    .poster_ur_json(readLines(file.path(inst$data, "katalog", "katalog.json"), warn = FALSE, encoding = "UTF-8"))
  } else list()
  pa_grenen <- tryCatch(.poster_pa_grenen(remote, "data"), error = function(e) list())
  nya <- names(lokala)[!vapply(names(lokala), function(id) id %in% names(pa_grenen) &&
                                 identical(lokala[[id]], pa_grenen[[id]]), TRUE)]
  kartor <- lapply(nya, function(id) list(id = id, titel = as.character(lokala[[id]]$titel %||% "")[1]))
  list(kartor = unname(kartor),
       katalog = length(.skilda_filer_mot_main(inst$repo, KATALOG_FILER)) > 0,
       silhuetter = .silhuettnamn_som_skiljer(inst$repo),
       hinder = unique(hinder))
}

`%||%` <- function(a, b) if (is.null(a)) b else a

#' Skickar allt i rätt ordning: förkontroll, dataträdet till grenen data (utan Pages-bygge), sedan
#' katalogen och silhuetterna till main. Skickas inget till main startas Pages-bygget här. Misslyckas
#' main går det att försöka igen: dataträdet skickas då inte om. Ger list(data, main, bygge).
skicka_allt <- function(inst, framsteg = function(andel, text) NULL) {
  remote <- .remote_av(inst$repo)
  framsteg(0.05, "Kontrollerar att inget hindrar")
  hinder <- c(.hinder_data(inst, remote), .hinder_lage(git_lage(inst$repo)))
  if (length(hinder)) stop(hinder[1], call. = FALSE)

  tid <- format(Sys.time(), "%Y-%m-%d %H:%M")
  framsteg(0.15, "Skickar dataträdet till grenen data")
  sha <- skicka_data(inst$data, remote, meddelande = paste("data:", tid), starta_pages = FALSE)

  framsteg(0.75, "Skickar katalogen till main")
  main <- tryCatch(skicka_main(inst$repo, paste("katalog:", tid)), error = function(e) e)
  if (inherits(main, "error")) {
    stop(paste("Dataträdet är skickat men inte katalogen. Webbplatsen har inte ändrats. Försök igen.",
               conditionMessage(main), sep = "\n"), call. = FALSE)
  }
  bygge <- FALSE
  if (!isTRUE(main$skickat)) {
    framsteg(0.9, "Startar publiceringen av webbplatsen")
    bygge <- isTRUE(.starta_pages(remote))
  }
  framsteg(1, "Klart")
  list(data = sha, main = main, bygge = bygge)
}

# Skriver `git show <ref>` (binärt) till en fil. TRUE om det gick.
.git_till_fil <- function(repo, ref, till) {
  status <- suppressWarnings(system2("git", shQuote(c("-C", repo, "show", ref)), stdout = till, stderr = FALSE))
  identical(as.integer(status), 0L) && file.exists(till) && file.size(till) > 0
}

# Raderna i `lokal` som är nya eller skiljer sig från samma id i `grund`.
.egna_rader <- function(lokal, grund) {
  skild <- vapply(seq_len(nrow(lokal)), function(i) {
    id <- lokal$id[i]
    p <- if (is.na(id)) integer(0) else which(grund$id == id)
    length(p) == 0 || !.rad_lika(lokal[i, , drop = FALSE], grund[p[1], , drop = FALSE])
  }, TRUE)
  which(skild)
}

#' Börja om från kollegans version: sparar raderna som är nya eller ändrade jämfört med origin/main i
#' `<dirname(inst$data)>/mina-andringar/mina-andringar-<tid>.xlsx`, återställer katalog- och
#' silhuettfilerna till origin/main, hämtar main, döper om dataträdet till `<data>-gammal-<tid>` och
#' hämtar grenen data på nytt. Ger sökvägen till Excelfilen.
borja_om <- function(inst) {
  repo <- inst$repo
  remote <- .remote_av(repo)
  gren <- tryCatch(.git(c("rev-parse", "--abbrev-ref", "HEAD"), repo)[1], error = function(e) NA_character_)
  if (!identical(gren, "main")) {
    stop(sprintf("Repot står på grenen %s, inte på main. Byt till main för att börja om.",
                 if (is.na(gren)) "okänd" else gren), call. = FALSE)
  }
  hamtat <- .git_utfall(c("fetch", "--quiet", "origin"), repo, natverk = TRUE)
  if (!hamtat$ok) {
    stop(paste(c("Kunde inte nå GitHub, så inget ändrades. Kontrollera nätverket och försök igen.", hamtat$utskrift),
               collapse = "\n"), call. = FALSE)
  }

  # 1. Spara de egna raderna.
  lokal <- las_katalog(file.path(repo, KATALOG_FILER[1]))
  grundfil <- tempfile(fileext = ".xlsx")
  on.exit(unlink(grundfil), add = TRUE)
  egna <- if (.git_till_fil(repo, paste0("origin/main:", KATALOG_FILER[1]), grundfil)) {
    .egna_rader(lokal, las_katalog(grundfil))
  } else seq_len(nrow(lokal))
  rader <- lokal[egna, , drop = FALSE]
  ratext <- attr(lokal, "ratext")
  tab <- .katalogtabell(rader, list(visas = ratext$visas[egna], ar = ratext$ar[egna]))
  mapp <- file.path(dirname(inst$data), "mina-andringar")
  dir.create(mapp, recursive = TRUE, showWarnings = FALSE)
  tid <- format(Sys.time(), "%Y-%m-%d-%H%M")
  fil <- file.path(mapp, sprintf("mina-andringar-%s.xlsx", tid))
  n <- 1L
  while (file.exists(fil)) {
    n <- n + 1L
    fil <- file.path(mapp, sprintf("mina-andringar-%s-%d.xlsx", tid, n))
  }
  .skriv_atomiskt(function(tmp) writexl::write_xlsx(list(katalog = tab), tmp), fil)

  # 2. Återställ katalog- och silhuettfilerna till origin/main och hämta main.
  pa_main <- .git(c("ls-tree", "--name-only", "origin/main", "--", KATALOG_FILER, SILHUETT_FILER), repo)
  if (length(pa_main)) .git(c("checkout", "origin/main", "--", pa_main), repo)
  fel <- hamta_main(repo)
  if (nzchar(fel)) stop(fel, call. = FALSE)

  # 3. Gammal datamapp åt sidan, ny från grenen data.
  gammal <- paste0(sub("/+$", "", inst$data), "-gammal-", format(Sys.time(), "%Y%m%d-%H%M%S"))
  if (dir.exists(inst$data) && !file.rename(inst$data, gammal)) {
    stop(sprintf("Kunde inte döpa om %s. Stäng program som använder mappen och försök igen.", inst$data),
         call. = FALSE)
  }
  hamta_data(remote, inst$data)
  fil
}
