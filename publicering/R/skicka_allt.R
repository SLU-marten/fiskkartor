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
  text <- .git_show_text(arbets, "FETCH_HEAD:katalog/katalog.json")
  if (is.null(text)) return(list())
  .poster_ur_json(text)
}

.data_flyttad_text <- function(gren) {
  sprintf("Någon annan har skickat till grenen %s sedan dataträdet hämtades. Börja om från deras version.", gren)
}

# Grenens sha på `remote`, "" när grenen saknas, NULL när GitHub inte nås.
.data_nu <- function(remote, gren = "data") {
  tryCatch({
    ut <- .git(c("ls-remote", "--heads", remote, paste0("refs/heads/", gren)), natverk = TRUE,
               tidsgrans = .NATVERK_TIDSGRANS)
    if (length(ut)) strsplit(ut[1], "[[:space:]]+")[[1]][1] else ""
  }, error = function(e) NULL)
}

.gammalt_trad_text <- function(gren) {
  sprintf("Dataträdet hämtades med en äldre version av verktyget och skiljer sig från grenen %s. Börja om från deras version.",
          gren)
}

.NAS_INTE <- "Kunde inte nå GitHub, så inget skickades. Kontrollera nätverket och försök igen."

# Sant när filerna i `mapp` (utom grundfilerna) är exakt grenens filer: samma sökvägar och samma
# blob-sha:or. Hämtar grenen i ett tillfälligt git-bibliotek, som skicka_data().
.lika_grenen <- function(mapp, remote, gren = "data") {
  arbets <- tempfile("jamfor")
  on.exit(unlink(arbets, recursive = TRUE, force = TRUE), add = TRUE)
  .git(c("init", "--quiet", arbets))
  .git(c("fetch", "--quiet", "--depth", "1", remote, gren), arbets, natverk = TRUE)
  trad <- normalizePath(mapp, winslash = "/")
  .git(c("--work-tree", trad, "-c", "core.autocrlf=false", "add", "--all", "--", .utan_grundfiler()), arbets)
  pa_grenen <- .blobbar_trad(arbets, "FETCH_HEAD")
  lokalt <- .blobbar_index(arbets, trad)
  setequal(names(pa_grenen), names(lokalt)) && all(pa_grenen[names(lokalt)] == lokalt)
}

# Ordnar grunden innan dataträdet jämförs med grenen (`nu` är grenens sha, se .data_nu): en egen push
# som aldrig hann skriva grunden avgörs (.avgor_vantande), och ett dataträd utan grund (hämtat med en
# äldre version av hamta_data()) får en, en gång, om det är exakt likadant som grenen (eller grenen inte
# finns). Skiljer det sig går det inte att veta vad som är ens eget: då blir det ett hinder, och grunden
# skrivs inte. Ger hindret, eller character(0).
.ordna_grund <- function(mapp, remote, nu, gren = "data") {
  if (is.null(nu)) return(.NAS_INTE)
  .avgor_vantande(mapp, nu)
  if (!is.null(.las_grund(mapp))) return(character(0))
  if (nzchar(nu)) {
    lika <- tryCatch(.lika_grenen(mapp, remote, gren), error = function(e) NULL)
    if (is.null(lika)) return(.NAS_INTE)
    if (!lika) return(.gammalt_trad_text(gren))
    writeLines(nu, file.path(mapp, .GRUNDFIL))
    .skriv_grundjson(mapp)
  } else {
    writeLines(character(0), file.path(mapp, .GRUNDFIL))
    unlink(file.path(mapp, .GRUNDJSON))
  }
  character(0)
}

# Hinder för att skicka dataträdet. Tomt när inget hindrar. `nu` är grenens sha (se .data_nu).
# Ordnar grunden först (.ordna_grund).
.hinder_data <- function(inst, nu, remote, gren = "data") {
  if (is.null(inst$data) || !nzchar(inst$data) || !dir.exists(inst$data)) {
    return("Dataträdet finns inte. Ange en datamapp i inställningarna.")
  }
  hinder <- .ordna_grund(inst$data, remote, nu, gren)
  if (length(hinder)) return(hinder)
  if (!identical(.las_grund(inst$data), nu)) return(.data_flyttad_text(gren))
  character(0)
}

# Grenens poster. Läser grundkopian när dataträdet är hämtat från samma commit som grenen står på nu;
# bara annars (eller när kopian saknas) hämtas grenen.
.poster_grenen <- function(inst, remote, nu) {
  if (is.null(nu) || !nzchar(nu)) return(list())
  kopia <- file.path(inst$data, .GRUNDJSON)
  if (identical(.las_grund(inst$data), nu) && file.exists(kopia)) {
    return(.poster_ur_json(readLines(kopia, warn = FALSE, encoding = "UTF-8")))
  }
  tryCatch(.poster_pa_grenen(remote, "data"), error = function(e) list())
}

# Filer i `filer` som skiljer sig från (eller saknas på) origin/main.
.skilda_filer_mot_main <- function(repo, filer, ref = "origin/main") {
  filer <- filer[file.exists(file.path(repo, filer))]
  pa_main <- .git_utfall(c("-c", "core.quotepath=off", "ls-tree", "--name-only", ref, "--", filer), repo)$utskrift
  nya <- setdiff(filer, pa_main)
  gamla <- intersect(filer, pa_main)
  andrade <- if (length(gamla)) {
    .git(c("-c", "core.quotepath=off", "diff", "--name-only", ref, "--", gamla), repo)
  } else character(0)
  c(nya, andrade)
}

# Artnamn vars silhuett i silhuetter.json är ny eller ändrad mot `ref` (utan nätverk).
.silhuettnamn_som_skiljer <- function(repo, ref = "origin/main") {
  lokal <- file.path(repo, .SILHUETTJSON)
  if (!file.exists(lokal)) return(character(0))
  nu <- tryCatch(jsonlite::read_json(lokal, simplifyVector = FALSE), error = function(e) list())
  text <- .git_show_text(repo, paste0(ref, ":", .SILHUETTJSON))
  fore <- if (is.null(text)) list() else {
    tryCatch(jsonlite::fromJSON(paste(text, collapse = "\n"), simplifyVector = FALSE), error = function(e) list())
  }
  namn <- names(nu)
  namn[!vapply(namn, function(n) n %in% names(fore) && identical(nu[[n]], fore[[n]]), TRUE)]
}

#' Vad som skickas nu och vad som hindrar det. Ändrar ingenting i repot eller i dataträdet, utom
#' grundfilerna (.ordna_grund). `kartor`: kartor vars post i dataträdets katalog.json skiljer sig från
#' (eller saknas i) grenen data; `borttagna`: kartor på grenen data som är borttagna ur dataträdets
#' katalog.json (de försvinner från webbplatsen); `katalog`: katalogfilerna skiljer sig från origin/main; `silhuetter`:
#' artnamn med ny eller ändrad silhuett; `hinder`: svenska texter från förkontrollerna; `kan_pusha`:
#' som i git_lage().
vad_skickas <- function(inst) {
  remote <- .remote_av(inst$repo)
  nu <- .data_nu(remote)
  lage <- git_lage(inst$repo)
  hinder <- c(.hinder_data(inst, nu, remote), .hinder_lage(lage))
  lokala <- if (!is.null(inst$data) && nzchar(inst$data) &&
                file.exists(file.path(inst$data, "katalog", "katalog.json"))) {
    .poster_ur_json(readLines(file.path(inst$data, "katalog", "katalog.json"), warn = FALSE, encoding = "UTF-8"))
  } else list()
  pa_grenen <- .poster_grenen(inst, remote, nu)
  nya <- names(lokala)[!vapply(names(lokala), function(id) id %in% names(pa_grenen) &&
                                 identical(lokala[[id]], pa_grenen[[id]]), TRUE)]
  kartor <- lapply(nya, function(id) list(id = id, titel = as.character(lokala[[id]]$titel %||% "")[1]))
  borttagna <- lapply(setdiff(names(pa_grenen), names(lokala)),
                      function(id) list(id = id, titel = as.character(pa_grenen[[id]]$titel %||% "")[1]))
  list(kartor = unname(kartor), borttagna = unname(borttagna),
       katalog = length(.skilda_filer_mot_main(inst$repo, KATALOG_FILER)) > 0,
       silhuetter = .silhuettnamn_som_skiljer(inst$repo),
       hinder = unique(hinder), kan_pusha = lage$kan_pusha)
}

`%||%` <- function(a, b) if (is.null(a)) b else a

# Kartmapparna (kartor/<projekt>/<id>) för kartor som finns i grundkopian av grenen men är borttagna
# ur dataträdets katalog.json (Ta bort i verktyget): deras publicerade filer får saknas när man skickar.
.borttagna_mappar <- function(inst) {
  f <- file.path(inst$data, "katalog", "katalog.json")
  if (!file.exists(f) || !file.exists(file.path(inst$data, .GRUNDJSON))) return(character(0))
  lokala <- .poster_ur_json(readLines(f, warn = FALSE, encoding = "UTF-8"))
  grund <- .grundposter(inst)
  m <- vapply(grund[setdiff(names(grund), names(lokala))], function(p) dirname(as.character(p$metadata %||% "")[1]), "")
  unname(m[grepl("^kartor/[^/]+/[^/]+$", m)])
}

#' Skickar allt i rätt ordning: förkontroll, dataträdet till grenen data (utan Pages-bygge), sedan
#' katalogen och silhuetterna till main. Skickas inget till main startas Pages-bygget här. Misslyckas
#' main går det att försöka igen: dataträdet skickas då inte om. Ger list(data, main, bygge).
skicka_allt <- function(inst, framsteg = function(andel, text) NULL) {
  remote <- .remote_av(inst$repo)
  framsteg(0.05, "Kontrollerar att inget hindrar")
  hinder <- c(.hinder_data(inst, .data_nu(remote), remote), .hinder_lage(git_lage(inst$repo)))
  if (length(hinder)) stop(hinder[1], call. = FALSE)

  tid <- format(Sys.time(), "%Y-%m-%d %H:%M")
  framsteg(0.15, "Skickar dataträdet till grenen data")
  sha <- skicka_data(inst$data, remote, meddelande = paste("data:", tid), starta_pages = FALSE,
                     borttagna_mappar = .borttagna_mappar(inst))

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

# Texten i `ref` (till exempel "HEAD:fil") som rader, eller NULL när den inte finns. Går via en fil:
# system2(stdout = TRUE) delar rader som är längre än 8095 byte på Windows, och silhuetter.json är en
# enda lång rad, så JSON:en gick sönder och alla silhuetter såg ändrade ut.
.git_show_text <- function(repo, ref) {
  tmp <- tempfile()
  on.exit(unlink(tmp), add = TRUE)
  if (!.git_till_fil(repo, ref, tmp)) return(NULL)
  readLines(tmp, warn = FALSE, encoding = "UTF-8")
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

# Döper om en mapp. Egen funktion så att tester kan låta det misslyckas.
.byt_namn <- function(fran, till) suppressWarnings(file.rename(fran, till))

#' Börja om från kollegans version. Ordning: förkontroller, säkerhetskopior i
#' `<dirname(inst$data)>/mina-andringar/` (raderna som är nya eller ändrade sedan den version du
#' började från, och ändrade silhuettfiler), dataträdet döps om till `<data>-gammal-<tid>`, sedan
#' återställs katalog- och silhuettfilerna och repot ställs på origin/main (bara verktygets egna
#' ej skickade commits försvinner, deras innehåll finns i kopiorna), main och grenen data hämtas.
#' Ger list(fil, mapp, kopior): Excelfilen med de egna raderna (NULL när inga rader behövde sparas),
#' mappen mina-andringar (NULL när inget kopierades) och alla kopierade filer. Ett fel efter
#' återställningen säger var kopiorna finns, eftersom de egna raderna då inte längre står i katalogen.
borja_om <- function(inst) {
  repo <- inst$repo
  remote <- .remote_av(repo)
  verktygsfiler <- c(KATALOG_FILER, SILHUETT_FILER)

  # (a) Förkontroller. Inget ändras förrän alla är godkända.
  if (.data_i_repot(repo, inst$data)) stop(.DATA_I_REPOT, call. = FALSE)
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
  andra <- git_lage(repo)$andrade
  egna_commits <- .git(c("-c", "core.quotepath=off", "diff", "--name-only", "origin/main...HEAD"), repo)
  andra <- unique(c(andra, setdiff(egna_commits[nzchar(egna_commits)], verktygsfiler)))
  if (length(andra)) {
    stop(sprintf("Du har egna ändringar i andra filer än katalogen och silhuetterna: %s. Verktyget flyttar aldrig dina egna ändringar. Spara eller släng dem först (eller be Mårten om hjälp) och försök igen.",
                 paste(andra, collapse = ", ")), call. = FALSE)
  }

  # (b) Kopior av de egna ändringarna, mot versionen du började från.
  bas <- .git(c("merge-base", "HEAD", "origin/main"), repo)[1]
  lokal <- las_katalog(file.path(repo, KATALOG_FILER[1]))
  grundfil <- tempfile(fileext = ".xlsx")
  on.exit(unlink(grundfil), add = TRUE)
  egna <- if (.git_till_fil(repo, paste0(bas, ":", KATALOG_FILER[1]), grundfil)) {
    .egna_rader(lokal, las_katalog(grundfil))
  } else seq_len(nrow(lokal))
  silhuetter <- .skilda_filer_mot_main(repo, SILHUETT_FILER, ref = bas)
  mapp <- file.path(dirname(inst$data), "mina-andringar")
  kopiera <- length(egna) > 0 || length(silhuetter) > 0
  fil <- NULL
  kopior <- character(0)
  if (kopiera) {
    dir.create(mapp, recursive = TRUE, showWarnings = FALSE)
    tid0 <- format(Sys.time(), "%Y-%m-%d-%H%M")
    tid <- tid0
    namn <- function(t) c(sprintf("mina-andringar-%s.xlsx", t),
                          sprintf("%s-%s.%s", tools::file_path_sans_ext(basename(silhuetter)), t,
                                  tools::file_ext(silhuetter)))
    n <- 1L
    while (any(file.exists(file.path(mapp, namn(tid))))) {
      n <- n + 1L
      tid <- sprintf("%s-%d", tid0, n)
    }
    if (length(egna)) {
      rader <- lokal[egna, , drop = FALSE]
      ratext <- attr(lokal, "ratext")
      tab <- .katalogtabell(rader, list(visas = ratext$visas[egna], ar = ratext$ar[egna]))
      fil <- file.path(mapp, namn(tid)[1])
      .skriv_atomiskt(function(tmp) writexl::write_xlsx(list(katalog = tab), tmp), fil)
      kopior <- fil
    }
    for (i in seq_along(silhuetter)) {
      till <- file.path(mapp, namn(tid)[1 + i])
      if (!file.copy(file.path(repo, silhuetter[i]), till)) {
        stop(sprintf("Kunde inte spara en kopia av %s, så inget ändrades.", silhuetter[i]), call. = FALSE)
      }
      kopior <- c(kopior, till)
    }
  }

  # (c) Dataträdet åt sidan. Misslyckas det är inget i repot ändrat.
  if (dir.exists(inst$data)) {
    gammal <- paste0(sub("/+$", "", inst$data), "-gammal-", format(Sys.time(), "%Y%m%d-%H%M%S"))
    if (!.byt_namn(inst$data, gammal)) {
      stop("Stäng program som har filer i dataträdet öppna, till exempel QGIS, och försök igen.", call. = FALSE)
    }
  }

  # (d) Släng de egna ändringarna i verktygets filer och ställ repot på origin/main, (e) hämta main och
  # (f) grenen data. Från och med (d) står de egna raderna bara i kopiorna, så ett fel säger var de finns.
  tryCatch({
    i_head <- .git(c("-c", "core.quotepath=off", "ls-tree", "-r", "--name-only", "HEAD", "--", verktygsfiler), repo)
    if (length(i_head)) .git(c("checkout", "HEAD", "--", i_head), repo)
    unlink(file.path(repo, setdiff(verktygsfiler, i_head)))
    .git(c("reset", "--keep", "--quiet", "origin/main"), repo)
    fel <- hamta_main(repo)
    if (nzchar(fel)) stop(fel, call. = FALSE)
    hamta_data(remote, inst$data)
  }, error = function(e) {
    stop(paste(c(conditionMessage(e), if (kopiera) sprintf("Dina ändringar är sparade i %s.", mapp)), collapse = "\n"),
         call. = FALSE)
  })
  list(fil = fil, mapp = if (kopiera) mapp else NULL, kopior = kopior)
}
