# Dataträdet ligger på en egen gren (standard "data") med exakt en commit, som GitHub Pages-flödet
# lägger under /data/. Publicerade kartfiler tas aldrig bort av misstag: skicka_data() vägrar
# om en .tif som redan finns på grenen saknas lokalt.

.MB <- 2^20

# Längsta tid i sekunder för de korta nätverksanropen (fetch och pull av main, ls-remote, push
# --dry-run), som körs vid start och när Skicka-dialogen öppnas. Servern är enkeltrådad: ett anrop som
# hänger (tåg, svagt wifi, en VPN som strular) skulle annars låsa hela verktyget utan förklaring.
.NATVERK_TIDSGRANS <- 30

.svarar_inte_text <- function() sprintf("GitHub svarade inte inom %d sekunder.", .NATVERK_TIDSGRANS)

# Efter en timeout hoppas övriga anrop med tidsgräns över tills .natverk_nollstall() körs (vid start och
# i början av varje anrop till servern), så att ett nät som inte svarar kostar en tidsgräns, inte flera.
.natverk <- new.env(parent = emptyenv())
.natverk$svarar_inte <- FALSE
.natverk_nollstall <- function() {
  .natverk$svarar_inte <- FALSE
  invisible(NULL)
}

# Kör git och ger list(ok, utskrift, tidsgrans) utan att stoppa. Med `natverk = TRUE` sätts
# GIT_TERMINAL_PROMPT=0 och GCM_INTERACTIVE=never under anropet, så att en saknad inloggning ger fel
# direkt i stället för att vänta på inmatning (verktygets server är enkeltrådad). Lagrade inloggningar
# fungerar som vanligt. Med `tidsgrans` (sekunder, 0 = ingen) avbryts git efter den tiden, och då blir
# `tidsgrans` TRUE.
# `miljo` sätter fler miljövariabler under anropet (går före natverk), och `indata` skickas till git:s stdin.
.git_utfall <- function(args, mapp = NULL, natverk = FALSE, tidsgrans = 0, miljo = NULL, indata = NULL) {
  if (!nzchar(Sys.which("git"))) stop("Hittar inte git. Installera Git och försök igen.", call. = FALSE)
  if (tidsgrans > 0 && isTRUE(.natverk$svarar_inte)) {
    return(list(ok = FALSE, utskrift = "fatal: GitHub did not answer earlier; skipped", tidsgrans = TRUE))
  }
  # Utskriften tolkas av koden, så git körs alltid med engelska meddelanden (LC_ALL/LANGUAGE = C),
  # även på en dator med svensk git. Återställs efteråt.
  nya <- c(LC_ALL = "C", LANGUAGE = "C",
           if (natverk) c(GIT_TERMINAL_PROMPT = "0", GCM_INTERACTIVE = "never"))
  if (length(miljo)) nya[names(miljo)] <- miljo
  fore <- Sys.getenv(names(nya), unset = NA_character_)
  do.call(Sys.setenv, as.list(nya))
  on.exit({
    for (i in seq_along(nya)) {
      if (is.na(fore[[i]])) Sys.unsetenv(names(nya)[i]) else do.call(Sys.setenv, stats::setNames(list(fore[[i]]), names(nya)[i]))
    }
  }, add = TRUE)
  helt <- c(if (!is.null(mapp)) c("-C", mapp), args)
  ut <- suppressWarnings(if (is.null(indata)) {
    system2("git", shQuote(helt), stdout = TRUE, stderr = TRUE, timeout = tidsgrans)
  } else {
    system2("git", shQuote(helt), stdout = TRUE, stderr = TRUE, timeout = tidsgrans, input = indata)
  })
  status <- attr(ut, "status")
  if (tidsgrans > 0 && isTRUE(status == 124)) {
    .natverk$svarar_inte <- TRUE
    return(list(ok = FALSE, utskrift = c(as.character(ut), "fatal: timed out"), tidsgrans = TRUE))
  }
  list(ok = is.null(status), utskrift = as.character(ut), tidsgrans = FALSE)
}

# Kör git och stoppa med git:s egen utskrift vid fel (eller .svarar_inte_text() efter tidsgränsen).
.git <- function(args, mapp = NULL, natverk = FALSE, tidsgrans = 0) {
  r <- .git_utfall(args, mapp, natverk, tidsgrans)
  if (r$tidsgrans) stop(.svarar_inte_text(), call. = FALSE)
  if (!r$ok) {
    stop(sprintf("git %s misslyckades:\n%s", args[1], paste(r$utskrift, collapse = "\n")), call. = FALSE)
  }
  r$utskrift
}

.gren_finns <- function(remote, gren) {
  length(.git(c("ls-remote", "--heads", remote, paste0("refs/heads/", gren)))) > 0
}

# Fil i dataträdets rot med sha:n för den commit trädet hämtades från (tom om grenen inte fanns).
# Den skickas aldrig och räknas inte som en datafil.
.GRUNDFIL <- ".fiskkartor-grund"

# Kopia av grenens katalog/katalog.json från samma tidpunkt som grunden. vad_skickas() jämför mot den
# i stället för att hämta hela grenen. Skickas aldrig och räknas inte som en datafil.
.GRUNDJSON <- ".fiskkartor-grund.json"

# Sha:n för en commit som skicka_data() har gjort och håller på att pusha, och katalog.json som den
# skickas. Dör processen under pushen (som kan gå klart ändå) känns grenens nya läge igen som den egna
# pushen (.avgor_vantande). Skickas aldrig och räknas inte som datafiler.
.GRUNDVANTAR <- ".fiskkartor-grund-vantar"
.GRUNDVANTARJSON <- ".fiskkartor-grund-vantar.json"

# Alla verktygets filer i dataträdets rot, som aldrig skickas och aldrig räknas som datafiler.
.GRUNDFILER <- c(.GRUNDFIL, .GRUNDJSON, .GRUNDVANTAR, .GRUNDVANTARJSON)

# Lägger en kopia av trädets katalog/katalog.json som grundkopia (eller tar bort kopian när den saknas).
.skriv_grundjson <- function(mapp) {
  kalla <- file.path(mapp, "katalog", "katalog.json")
  mal <- file.path(mapp, .GRUNDJSON)
  if (file.exists(kalla)) file.copy(kalla, mal, overwrite = TRUE) else unlink(mal)
  invisible(NULL)
}

# Grundens sha, "" om grenen inte fanns när trädet hämtades, NULL om filen saknas.
.las_grund <- function(mapp) {
  f <- file.path(mapp, .GRUNDFIL)
  if (!file.exists(f)) return(NULL)
  rader <- trimws(readLines(f, warn = FALSE))
  if (length(rader)) rader[1] else ""
}

# Avgör en väntande push (.GRUNDVANTAR) mot grenens sha `nu`: står grenen på den väntande commiten gick
# den egna pushen fram, och grunden (med katalog.json som den skickades) flyttas dit. En väntande commit
# som grenen inte står på lämnas kvar: pushen kan fortfarande pågå i ett jobb, och nästa skickning
# skriver över filen. `nu` NULL (GitHub nås inte) eller "" ändrar inget.
.avgor_vantande <- function(mapp, nu) {
  f <- file.path(mapp, .GRUNDVANTAR)
  if (is.null(nu) || !nzchar(nu) || !file.exists(f)) return(invisible(FALSE))
  vantar <- trimws(readLines(f, warn = FALSE))
  if (!length(vantar) || !identical(vantar[1], nu)) return(invisible(FALSE))
  writeLines(nu, file.path(mapp, .GRUNDFIL))
  json <- file.path(mapp, .GRUNDVANTARJSON)
  if (file.exists(json)) file.copy(json, file.path(mapp, .GRUNDJSON), overwrite = TRUE) else unlink(file.path(mapp, .GRUNDJSON))
  unlink(file.path(mapp, c(.GRUNDVANTAR, .GRUNDVANTARJSON)))
  invisible(TRUE)
}

# Alla filer i mappen som relativa sökvägar med "/", utan .git och grundfilerna.
.filer_i <- function(mapp) {
  f <- list.files(mapp, recursive = TRUE, all.files = TRUE, no.. = TRUE)
  f[!grepl("(^|/)\\.git(/|$)", f) & !f %in% .GRUNDFILER]
}

# Pathspecs som håller grundfilerna utanför `git add`.
.utan_grundfiler <- function() paste0(":(top,exclude)", .GRUNDFILER)

#' Kontrollerar GitHubs gränser: ingen fil över `max_fil_mb` och hela trädet under `max_total_mb`.
#' Ger svenska meddelanden, eller `character(0)`.
kontrollera_storlek <- function(mapp, max_fil_mb = 100, max_total_mb = 950) {
  filer <- .filer_i(mapp)
  storlek <- file.size(file.path(mapp, filer))
  stora <- storlek > max_fil_mb * .MB
  fel <- sprintf("%s är %.0f MB, men en fil får vara högst %s MB på GitHub",
                 filer[stora], storlek[stora] / .MB, max_fil_mb)
  total <- sum(storlek)
  if (total > max_total_mb * .MB) {
    fel <- c(fel, sprintf("Dataträdet är %.0f MB, men får vara högst %s MB (GitHub Pages tillåter 1 GB)",
                          total / .MB, max_total_mb))
  }
  fel
}

#' Hämtar datagrenen till en ny eller tom mapp, utan git-historik. Kör den innan publicera()
#' på en ny dator, så att tidigare versioner finns kvar när du skickar.
hamta_data <- function(remote, mapp, gren = "data") {
  if (dir.exists(mapp) && length(list.files(mapp, all.files = TRUE, no.. = TRUE)) > 0) {
    stop(sprintf("Mappen %s finns redan och är inte tom. Välj en ny mapp eller töm den först.", mapp),
         call. = FALSE)
  }
  if (!.gren_finns(remote, gren)) {
    dir.create(mapp, recursive = TRUE, showWarnings = FALSE)
    message(sprintf("Grenen %s finns inte ännu i %s. Börjar med en tom mapp.", gren, remote))
    writeLines(character(0), file.path(mapp, .GRUNDFIL))
    return(invisible(mapp))
  }
  .git(c("-c", "core.autocrlf=false", "clone", "--quiet", "--depth", "1", "--single-branch",
         "--branch", gren, remote, mapp))
  writeLines(.git(c("rev-parse", "HEAD"), mapp), file.path(mapp, .GRUNDFIL))
  .skriv_grundjson(mapp)
  unlink(file.path(mapp, ".git"), recursive = TRUE, force = TRUE)
  invisible(mapp)
}

# owner/repo för en GitHub-adress, annars NULL.
.github_repo <- function(remote) {
  m <- regmatches(remote, regexec("github\\.com[:/]([^/]+)/([^/]+?)(\\.git)?/?$", remote))[[1]]
  if (length(m) == 0) NULL else paste(m[2], m[3], sep = "/")
}

# Startar Pages-flödet på main. En push till datagrenen startar inget flöde, eftersom grenen
# saknar arbetsflödesfiler. Kräver gh, eller en token i GITHUB_PAT/GITHUB_TOKEN och curl.
.starta_pages <- function(remote) {
  repo <- .github_repo(remote)
  if (is.null(repo)) return(invisible(FALSE))
  sida <- sprintf("https://github.com/%s/actions/workflows/pages.yml", repo)
  ok <- FALSE
  if (nzchar(Sys.which("gh"))) {
    ut <- suppressWarnings(system2("gh", c("workflow", "run", "pages.yml", "--repo", repo, "--ref", "main"),
                                   stdout = TRUE, stderr = TRUE))
    ok <- is.null(attr(ut, "status"))
  }
  token <- Sys.getenv("GITHUB_PAT", Sys.getenv("GITHUB_TOKEN"))
  if (!ok && nzchar(token) && nzchar(Sys.which("curl"))) {
    huvud <- tempfile()
    on.exit(unlink(huvud), add = TRUE)
    writeLines(c(paste("Authorization: Bearer", token), "Accept: application/vnd.github+json"), huvud)
    kod <- suppressWarnings(system2("curl", c(
      "-s", "-o", if (.Platform$OS.type == "windows") "NUL" else "/dev/null", "-w", "%{http_code}",
      "-X", "POST", "-H", paste0("@", huvud),
      sprintf("https://api.github.com/repos/%s/actions/workflows/pages.yml/dispatches", repo),
      "-d", shQuote("{\"ref\":\"main\"}")), stdout = TRUE, stderr = TRUE))
    ok <- identical(kod, "204")
  }
  if (ok) {
    message(sprintf("Startade publiceringen på GitHub Pages: %s", sida))
  } else {
    message(sprintf("Starta publiceringen själv: öppna %s och tryck på \"Run workflow\".", sida))
  }
  invisible(ok)
}

# Filer i publicerade versionsmappar skrivs aldrig om och tas aldrig bort. Undantag: visningskopiorna
# (*_3006.tif). De laddas aldrig ned eller citeras och får göras om (skriv_om_visningskopior()).
.VERSIONSFIL <- "^kartor/.+/v[0-9]+/[^/]+$"
.VISNINGSKOPIA <- "_3006\\.tif$"

# Sökväg -> blob-id för filer i ett träd (FETCH_HEAD) eller i indexet.
.blobbar_trad <- function(arbets, ref) {
  rader <- .git(c("-c", "core.quotepath=off", "ls-tree", "-r", ref), arbets)
  stats::setNames(sub("^\\S+ \\S+ (\\S+)\t.*$", "\\1", rader), sub("^[^\t]*\t", "", rader))
}
.blobbar_index <- function(arbets, trad) {
  rader <- .git(c("--work-tree", trad, "-c", "core.quotepath=off", "ls-files", "-s"), arbets)
  stats::setNames(sub("^\\S+ (\\S+) \\S+\t.*$", "\\1", rader), sub("^[^\t]*\t", "", rader))
}

.lista <- function(rubrik, filer) {
  c(rubrik, utils::head(filer, 20), if (length(filer) > 20) sprintf("... och %d till", length(filer) - 20))
}

#' Skickar dataträdet som en enda commit till datagrenen (force-push) och startar Pages-flödet.
#' Stoppar om en fil är för stor, om en publicerad kartfil på grenen saknas i `mapp` eller har
#' annat innehåll där (då har mappen inte hämtats med hamta_data()), eller om någon annan har
#' publicerat sedan kontrollen. Om mappen hämtats med hamta_data() stoppar den också när grenen har
#' flyttats sedan dess, så att en kollegas ändringar inte skrivs över; en mapp utan grund (hämtad med en
#' äldre version) skickas som förut, med en varning. Är trädet identiskt med grenens skickas ingenting.
#' Returnerar commitens sha osynligt, med attributet `skickat`. `starta_pages = FALSE` hoppar över start
#' av Pages-flödet. `borttagna_mappar`: kartmappar (kartor/<projekt>/<id>) för kartor som har tagits
#' bort med flit; deras publicerade filer får saknas.
skicka_data <- function(mapp, remote, gren = "data",
                        meddelande = paste("data:", format(Sys.time(), "%Y-%m-%d %H:%M")),
                        tillat_borttag = FALSE, starta_pages = TRUE, borttagna_mappar = character(0)) {
  fel <- kontrollera_storlek(mapp)
  if (length(fel)) stop(paste(c("Kan inte skicka dataträdet:", fel), collapse = "\n"), call. = FALSE)

  arbets <- tempfile("skicka")
  on.exit(unlink(arbets, recursive = TRUE, force = TRUE), add = TRUE)
  .git(c("init", "--quiet", arbets))
  trad <- normalizePath(mapp, winslash = "/")
  .git(c("--work-tree", trad, "-c", "core.autocrlf=false", "add", "--all", "--", .utan_grundfiler()), arbets)

  # Förväntat läge på grenen när vi pushar: tomt om grenen inte finns.
  forvantad <- ""
  if (.gren_finns(remote, gren)) {
    .git(c("fetch", "--quiet", "--depth", "1", remote, gren), arbets)
    forvantad <- .git(c("rev-parse", "FETCH_HEAD"), arbets)
    .avgor_vantande(mapp, forvantad)
    grund <- .las_grund(mapp)
    if (is.null(grund)) {
      warning(structure(class = c("fiskkartor_utan_grund", "warning", "condition"), list(
        message = paste("Dataträdet saknar skydd mot att skriva över andras ändringar (det hämtades med en äldre",
                        "version). Hämta det på nytt med hamta_data()."),
        call = NULL)))
    }
    if (!is.null(grund) && !identical(grund, forvantad)) {
      stop(sprintf("Någon annan har skickat till grenen %s sedan dataträdet hämtades. Inget skickades. Hämta dataträdet på nytt med hamta_data() och gör ändringarna igen.", gren),
           call. = FALSE)
    }
    pa_grenen <- .blobbar_trad(arbets, "FETCH_HEAD")
    lokalt <- .blobbar_index(arbets, trad)
    publicerade <- grep(.VERSIONSFIL, names(pa_grenen), value = TRUE)
    publicerade <- publicerade[!grepl(.VISNINGSKOPIA, publicerade)]
    saknas <- setdiff(publicerade, names(lokalt))
    if (length(borttagna_mappar)) {
      saknas <- saknas[!vapply(saknas, function(f) any(startsWith(f, paste0(borttagna_mappar, "/"))), TRUE)]
    }
    finns <- intersect(publicerade, names(lokalt))
    andrade <- finns[pa_grenen[finns] != lokalt[finns]]
    if (length(andrade) || (length(saknas) && !tillat_borttag)) {
      stop(paste(c(
        if (length(andrade)) .lista(sprintf("%d publicerade kartfiler har annat innehåll i %s än på grenen %s:",
                                            length(andrade), mapp, gren), andrade),
        if (length(saknas) && !tillat_borttag) .lista(sprintf("%d publicerade kartfiler på grenen %s saknas i %s:",
                                                              length(saknas), gren, mapp), saknas),
        "En publicerad fil skrivs aldrig om. Kör hamta_data() i en ny mapp och publicera sedan i den mappen."),
        collapse = "\n"), call. = FALSE)
    }
  }

  # Identiskt med grenens träd: inget att skicka, så att ett nytt försök är ofarligt.
  if (nzchar(forvantad) &&
      identical(.git(c("write-tree"), arbets), .git(c("rev-parse", "FETCH_HEAD^{tree}"), arbets))) {
    message(sprintf("Inga ändringar att skicka till %s.", gren))
    .skriv_grundjson(mapp)
    return(invisible(structure(forvantad, skickat = FALSE)))
  }

  namn <- tryCatch(.git(c("config", "user.name"), arbets), error = function(e) character(0))
  epost <- tryCatch(.git(c("config", "user.email"), arbets), error = function(e) character(0))
  identitet <- c(if (!length(namn)) c("-c", "user.name=fiskkartor"),
                 if (!length(epost)) c("-c", "user.email=SLU-Aqua-fiskkartor@slu.se"))
  .git(c(identitet, "--work-tree", trad, "commit", "--quiet", "-m", meddelande), arbets)
  sha <- .git(c("rev-parse", "HEAD"), arbets)
  # Commiten står som väntande medan den pushas (se .GRUNDVANTAR).
  vantande <- file.path(mapp, c(.GRUNDVANTAR, .GRUNDVANTARJSON))
  writeLines(sha, vantande[1])
  kalla <- file.path(mapp, "katalog", "katalog.json")
  if (file.exists(kalla)) file.copy(kalla, vantande[2], overwrite = TRUE) else unlink(vantande[2])
  # --force-with-lease: pushen misslyckas om grenen har ändrats sedan kontrollen ovan.
  lease <- sprintf("--force-with-lease=refs/heads/%s:%s", gren, forvantad)
  pushad <- tryCatch(.git(c("push", "--quiet", lease, remote, paste0("HEAD:refs/heads/", gren)), arbets),
                     error = function(e) e)
  if (inherits(pushad, "error")) {
    unlink(vantande)
    stop(paste(c(sprintf(paste("Grenen %s har ändrats sedan kontrollen, troligen för att någon annan publicerade",
                               "samtidigt. Inget skickades. Kör hamta_data() i en ny mapp och publicera igen."), gren),
                 conditionMessage(pushad)), collapse = "\n"), call. = FALSE)
  }
  writeLines(sha, file.path(mapp, .GRUNDFIL))
  if (file.exists(vantande[2])) file.copy(vantande[2], file.path(mapp, .GRUNDJSON), overwrite = TRUE) else .skriv_grundjson(mapp)
  unlink(vantande)
  antal <- length(.filer_i(mapp))
  message(sprintf("Skickade %d %s till %s (%s).", antal, if (antal == 1) "fil" else "filer", gren, substr(sha, 1, 7)))
  if (starta_pages) .starta_pages(remote)
  invisible(structure(sha, skickat = TRUE))
}
