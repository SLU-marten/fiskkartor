# Säker Git på main i användarens lokala klon. Verktyget committar bara katalogfilerna och
# silhuettfilerna, aldrig något annat, och kör aldrig `git add -A`.

KATALOG_FILER <- c("katalog/katalog.xlsx", "katalog/katalog.csv")
SILHUETT_FILER <- file.path("webb/src/assets/arter",
                            c("silhuetter.json", "monster-sidhuvud.svg", "monster-meny.svg"))

# Tolkar utskriften från `git push --dry-run`. TRUE: pushen gick eller avvisades för att main ligger
# före. FALSE: GitHub nekade kontot som Git är inloggat med. NA annars (till exempel inget nätverk eller
# ingen inloggning). Attributen: "meddelande" (svensk text, eller git:s utskrift när den är okänd),
# "inloggning" ("saknas" när en inloggning behövs, "nekad" när kontot inte får skicka) och "konto"
# (kontot GitHub nekade, när utskriften säger det).
.tolka_push <- function(utskrift, ok, tidsgrans = FALSE) {
  if (isTRUE(ok)) return(TRUE)
  if (isTRUE(tidsgrans)) return(structure(NA, meddelande = .svarar_inte_text()))
  text <- paste(utskrift, collapse = "\n")
  # Adresser och sökvägar (raden "To <adress>" och allt inom citattecken) tolkas inte: en mapp vars namn
  # råkar innehålla 403 eller denied är ingen nekad inloggning.
  text <- gsub("'[^'\n]*'", "''", gsub("(^|\n)To [^\n]*", "\\1", text))
  # SSH utan nyckel ("Permission denied (publickey)") är ingen behörighetsfråga: inloggningen saknas.
  if (grepl("Authentication failed|could not read Username|terminal prompts disabled|interactivity has been disabled|publickey|Host key verification failed",
            text, ignore.case = TRUE)) {
    return(structure(NA, meddelande = .MEDDELANDE_INTE_INLOGGAD, inloggning = "saknas"))
  }
  if (grepl("\\b403\\b|Permission|denied|not allowed", text, ignore.case = TRUE)) {
    konto <- regmatches(text, regexec("denied to ([^ .\n]+)", text))[[1]]
    konto <- if (length(konto) == 2) konto[2] else NA_character_
    return(structure(FALSE, meddelande = .skrivratt_text(konto), inloggning = "nekad", konto = konto))
  }
  if (grepl("non-fast-forward|fetch first|rejected", text, ignore.case = TRUE)) return(TRUE)
  structure(NA, meddelande = text)
}

# Repot är publikt, så git fetch fungerar utan inloggning. En push (också --dry-run) kräver inloggning;
# knappen Logga in på GitHub (logga_in_github()) öppnar Git Credential Manager:s inloggningsfönster.
.MEDDELANDE_INTE_INLOGGAD <- paste("Git är inte inloggat mot GitHub på den här datorn, så du kan inte skicka till",
                                   "webbplatsen. Tryck på Logga in på GitHub.")

# Inloggningen (Git Credential Manager) öppnas i datorns standardwebbläsare och godkänner det
# GitHub-konto som är inloggat där, oavsett vilken webbläsare verktyget visas i.
.skrivratt_text <- function(konto = NA_character_) {
  okant <- is.na(konto) || !nzchar(konto)
  sprintf(paste("%s Tryck på Logga in med ett annat konto. Inloggningen öppnas i datorns standardwebbläsare:",
                "är du inloggad på GitHub%s där, logga först ut från GitHub i den webbläsaren (eller byt konto",
                "där). Har du inget konto som får skicka, be Mårten lägga till ditt konto som medarbetare på",
                "GitHub-repot SLU-marten/fiskkartor."),
          if (okant) "GitHub-kontot som Git är inloggat med får inte skicka till fiskkartor."
          else sprintf("Git är inloggat på GitHub som %s, som inte får skicka till fiskkartor.", konto),
          if (okant) " med fel konto" else paste(" som", konto))
}

# En SSH-adress till GitHub som HTTPS-adress (NA när adressen inte är en SSH-adress till GitHub).
# Med HTTPS sköter Git Credential Manager inloggningen i ett fönster; SSH kräver en nyckel.
.https_adress <- function(url) {
  m <- regmatches(url, regexec("^(?:ssh://)?git@github\\.com[:/](.+?)(?:\\.git)?/?$", url, perl = TRUE))[[1]]
  if (length(m) == 2) sprintf("https://github.com/%s.git", m[2]) else NA_character_
}

#' Loggar in på GitHub för repot utan terminal: byter en SSH-adress till HTTPS, glömmer en sparad
#' inloggning som GitHub nekade (`glom = TRUE`), och kör `git push --dry-run` med Git Credential
#' Managers inloggningsfönster tillåtet (högst tio minuter). Svarar med kan_pusha som git_lage().
logga_in_github <- function(repo, glom = FALSE) {
  url <- .git(c("config", "--get", "remote.origin.url"), repo)[1]
  https <- .https_adress(url)
  if (!is.na(https)) .git(c("remote", "set-url", "origin", https), repo)
  if (isTRUE(glom)) {
    .git_utfall(c("credential", "reject"), repo, indata = c("protocol=https", "host=github.com", ""))
  }
  push <- .git_utfall(c("push", "--dry-run", "origin", "HEAD:refs/heads/main"), repo,
                      miljo = c(GIT_TERMINAL_PROMPT = "0", GCM_INTERACTIVE = "auto"), tidsgrans = 600)
  list(kan_pusha = .tolka_push(push$utskrift, push$ok, push$tidsgrans), bytt_till_https = !is.na(https))
}

# Ändrade, köade och ospårade filer som relativa sökvägar.
.andrade_filer <- function(repo) {
  rader <- .git(c("-c", "core.quotepath=off", "status", "--porcelain", "--untracked-files=all"), repo)
  rader <- rader[nzchar(rader)]
  sub("^.* -> ", "", substring(rader, 4))
}

#' Läget i repot: aktuell gren, om allt är rent, ändrade filer utöver katalogen och silhuetterna,
#' filer som en hämtning inte kunde byta ut (ofardiga; byts ut här om det går nu), antal commits före
#' och efter origin/main (efter `git fetch`) och om användaren får pusha.
git_lage <- function(repo) {
  gren <- tryCatch(.git(c("rev-parse", "--abbrev-ref", "HEAD"), repo)[1], error = function(e) NA_character_)
  ofardiga <- tryCatch(.gor_klart_uppdatering(repo), error = function(e) .las_ofardiga(repo)$sokvag)
  alla <- .andrade_filer(repo)
  andrade <- setdiff(alla, c(KATALOG_FILER, SILHUETT_FILER, ofardiga))
  .git_utfall(c("fetch", "--quiet", "origin"), repo, natverk = TRUE, tidsgrans = .NATVERK_TIDSGRANS)
  fore <- efter <- NA_integer_
  tal <- .git_utfall(c("rev-list", "--left-right", "--count", "HEAD...origin/main"), repo)
  if (tal$ok) {
    d <- as.integer(strsplit(trimws(tal$utskrift[1]), "[[:space:]]+")[[1]])
    fore <- d[1]
    efter <- d[2]
  }
  push <- .git_utfall(c("push", "--dry-run", "origin", "HEAD:refs/heads/main"), repo, natverk = TRUE,
                      tidsgrans = .NATVERK_TIDSGRANS)
  list(gren = gren, ren = length(alla) == 0, andrade = andrade, ofardiga = ofardiga, fore = fore, efter = efter,
       kan_pusha = .tolka_push(push$utskrift, push$ok, push$tidsgrans))
}

# ---- Hämta main ----------------------------------------------------------------------------------
# Byter Git ut en fil som ett annat program har öppen (Excel med katalogen, eller på Windows ett
# program som läser filen), stannar `git merge` halvvägs: de andra filerna är nya, men HEAD står kvar
# och `git pull` vägrar sedan, eftersom filerna ser ändrade ut. hamta_main() klarar det läget och gör
# klart uppdateringen. Filer som inte gick att byta ut sparas i .git/fiskkartor-uppdatering (sökväg,
# tabb och filens gamla innehålls-id per rad), och nästa hamta_main() eller git_lage() byter ut dem.

.uppdateringsfil <- function(repo) {
  p <- .git(c("rev-parse", "--git-path", "fiskkartor-uppdatering"), repo)[1]
  if (.ar_absolut(p)) p else file.path(repo, p)
}

.las_ofardiga <- function(repo) {
  fil <- .uppdateringsfil(repo)
  rader <- if (file.exists(fil)) readLines(fil, warn = FALSE, encoding = "UTF-8") else character(0)
  rader <- rader[grepl("\t", rader, fixed = TRUE)]
  flik <- regexpr("\t", rader, fixed = TRUE)
  data.frame(sokvag = substring(rader, 1, flik - 1), blob = substring(rader, flik + 1), stringsAsFactors = FALSE)
}

.skriv_ofardiga <- function(repo, ofardiga) {
  fil <- .uppdateringsfil(repo)
  if (!nrow(ofardiga)) {
    unlink(fil)
  } else {
    writeLines(enc2utf8(paste(ofardiga$sokvag, ofardiga$blob, sep = "\t")), fil, useBytes = TRUE)
  }
  invisible(NULL)
}

# Sant där a och b är samma innehålls-id. Saknas en fil (NA) jämförs den som "" (filen finns inte).
.lika_blob <- function(a, b) {
  a[is.na(a)] <- ""
  b[is.na(b)] <- ""
  a == b
}

# Innehålls-id för filerna i arbetskopian, räknat som Git gör (med radslut och filter enligt
# .gitattributes). NA för filer som saknas och .OLASBAR för filer som inte går att läsa (ett annat
# program har dem låsta).
.OLASBAR <- "?"
.hash_filer <- function(repo, sokvagar) {
  ut <- stats::setNames(rep(NA_character_, length(sokvagar)), sokvagar)
  helt <- file.path(repo, sokvagar)
  finns <- file.exists(helt) & !dir.exists(helt)
  if (any(finns)) {
    r <- .git_utfall(c("hash-object", "--stdin-paths"), repo, indata = sokvagar[finns])
    ut[finns] <- if (r$ok && length(r$utskrift) == sum(finns)) r$utskrift else {
      vapply(sokvagar[finns], function(f) {
        e <- .git_utfall(c("hash-object", "--", f), repo)
        if (e$ok && length(e$utskrift) == 1) e$utskrift else .OLASBAR
      }, "")
    }
  }
  ut
}

# Innehålls-id för alla filer i en commit, med sökvägen som namn.
.blobbar <- function(repo, ref) {
  rader <- .git(c("-c", "core.quotepath=off", "ls-tree", "-r", "--full-tree", ref), repo)
  rader <- rader[nzchar(rader)]
  flik <- regexpr("\t", rader, fixed = TRUE)
  meta <- strsplit(substring(rader, 1, flik - 1), " ", fixed = TRUE)
  stats::setNames(vapply(meta, function(m) m[3], ""), substring(rader, flik + 1))
}

# Hämtar sökvägarna från indexet (eller tar bort dem när de inte finns där), i omgångar så att
# kommandoraden inte blir för lång på Windows. Fel ignoreras: det som inte gick att byta ut syns när
# filerna räknas om.
.bara_ut <- function(repo, sokvagar, ta_bort = character(0)) {
  for (del in split(sokvagar, ceiling(seq_along(sokvagar) / 50))) {
    .git_utfall(c("--literal-pathspecs", "checkout", "--", del), repo)
  }
  if (length(ta_bort)) suppressWarnings(file.remove(file.path(repo, ta_bort)))
  invisible(NULL)
}

# Byter ut filerna som en tidigare hämtning inte kunde byta ut, om de fortfarande har sitt gamla
# innehåll. En fil som någon har ändrat sedan dess lämnas som den är. Ger filerna som är kvar.
.gor_klart_uppdatering <- function(repo) {
  ofardiga <- .las_ofardiga(repo)
  if (!nrow(ofardiga)) return(character(0))
  gammal <- function() {
    nu <- .hash_filer(repo, ofardiga$sokvag)
    .lika_blob(nu, ofardiga$blob) | nu %in% .OLASBAR
  }
  ofardiga <- ofardiga[gammal(), , drop = FALSE]
  if (nrow(ofardiga)) {
    i_head <- ofardiga$sokvag %in% names(.blobbar(repo, "HEAD"))
    .bara_ut(repo, ofardiga$sokvag[i_head], ta_bort = ofardiga$sokvag[!i_head])
    ofardiga <- ofardiga[gammal(), , drop = FALSE]
  }
  .skriv_ofardiga(repo, ofardiga)
  ofardiga$sokvag
}

.ofardig_text <- function(filer) {
  sprintf(paste("%s har inte bytts ut mot den nya versionen från GitHub, eftersom ett annat program har",
                "filen öppen (till exempel Excel). Stäng programmet och försök igen."),
          paste(filer, collapse = ", "))
}

.ar_forfader <- function(repo, a, b) .git_utfall(c("merge-base", "--is-ancestor", a, b), repo)$ok

# Gör klart en hämtning som `git merge` inte kunde avsluta. Jämför varje fil som skiljer HEAD och
# `mal` med båda versionerna: filer som redan är nya eller fortfarande gamla är verktygets egna, en
# fil med annat innehåll är användarens egen ändring, och då rörs ingenting. Annars flyttas HEAD och
# indexet till `mal` (arbetskopian rörs inte) och de gamla filerna byts ut.
.gor_klart_hamtning <- function(repo, head, mal, utskrift) {
  andrade <- .git(c("-c", "core.quotepath=off", "diff", "--name-only", "--no-renames", head, mal), repo)
  andrade <- andrade[nzchar(andrade)]
  gamla <- unname(.blobbar(repo, head)[andrade])
  nya <- unname(.blobbar(repo, mal)[andrade])
  nu <- unname(.hash_filer(repo, andrade))
  olasbar <- nu %in% .OLASBAR
  egna <- andrade[!is.na(nu) & !olasbar & !.lika_blob(nu, gamla) & !.lika_blob(nu, nya)]
  if (length(egna)) {
    if (all(egna %in% c(KATALOG_FILER, SILHUETT_FILER))) {
      return("Dina egna ändringar krockar med det som hämtades från main. Börja om från deras version under Skicka till webbplatsen.")
    }
    return(sprintf(paste("%s är %s på den här datorn och har också ändrats på GitHub, så main hämtades",
                         "inte. Be Mårten om hjälp."),
                   paste(egna, collapse = ", "), if (length(egna) == 1) "ändrad" else "ändrade"))
  }
  r <- .git_utfall(c("reset", "--quiet", "--mixed", mal), repo)
  if (!r$ok) return(sprintf("Kunde inte hämta main:\n%s", paste(c(utskrift, r$utskrift), collapse = "\n")))
  byt <- !.lika_blob(nu, nya)
  .bara_ut(repo, andrade[byt & !is.na(nya)], ta_bort = andrade[byt & is.na(nya) & !is.na(nu)])
  # En oläsbar fil räknas som gammal: den byts ut när programmet som har den låst är stängt.
  efter <- unname(.hash_filer(repo, andrade))
  kvar <- !.lika_blob(efter, nya)
  if (!any(kvar)) return("")
  ofardiga <- rbind(.las_ofardiga(repo),
                    data.frame(sokvag = andrade[kvar], blob = ifelse(is.na(gamla[kvar]), "", gamla[kvar]),
                               stringsAsFactors = FALSE))
  .skriv_ofardiga(repo, ofardiga[!duplicated(ofardiga$sokvag, fromLast = TRUE), , drop = FALSE])
  paste("Det nya från GitHub är hämtat, men", .ofardig_text(andrade[kvar]))
}

#' Hämtar main (`git fetch` och `git merge --ff-only`) och gör klart en hämtning som stannade halvvägs.
#' Ger "" om det gick, annars en svensk förklaring.
hamta_main <- function(repo) {
  gren <- tryCatch(.git(c("rev-parse", "--abbrev-ref", "HEAD"), repo)[1], error = function(e) NA_character_)
  if (!identical(gren, "main")) {
    return(sprintf("Repot står på grenen %s, inte på main. Byt till main för att hämta andras ändringar.",
                   if (is.na(gren)) "okänd" else gren))
  }
  tryCatch(.gor_klart_uppdatering(repo), error = function(e) NULL)
  r <- .git_utfall(c("fetch", "--quiet", "origin", "main"), repo, natverk = TRUE, tidsgrans = .NATVERK_TIDSGRANS)
  if (r$tidsgrans) {
    return(paste(.svarar_inte_text(), "Main hämtades inte, men du kan arbeta som vanligt och skicka när nätet fungerar igen."))
  }
  if (!r$ok) {
    text <- paste(r$utskrift, collapse = "\n")
    if (grepl("resolve host|unable to access|could not read|Connection|timed out", text, ignore.case = TRUE)) {
      return(sprintf("Kunde inte nå GitHub, så main hämtades inte:\n%s", text))
    }
    return(sprintf("Kunde inte hämta main:\n%s", text))
  }
  mal <- .git(c("rev-parse", "--verify", "FETCH_HEAD"), repo)[1]
  head <- .git(c("rev-parse", "--verify", "HEAD"), repo)[1]
  if (identical(head, mal) || .ar_forfader(repo, mal, head)) return("")
  if (!.ar_forfader(repo, head, mal)) {
    return("Dina egna commits på main krockar med andras ändringar, så main kan inte hämtas automatiskt. Be Mårten om hjälp.")
  }
  m <- .git_utfall(c("merge", "--ff-only", "--quiet", mal), repo)
  if (m$ok) return("")
  .gor_klart_hamtning(repo, head, mal, m$utskrift)
}

# Svenska texter för det som hindrar en skickning till main, i den ordning de kontrolleras. Tomt när
# ingenting hindrar. Används av skicka_main() (som stoppar på den första) och vad_skickas().
.hinder_lage <- function(lage) {
  hinder <- character(0)
  if (!identical(lage$gren, "main")) {
    hinder <- c(hinder, sprintf("Repot står på grenen %s, inte på main. Byt till main och försök igen.",
                                if (is.na(lage$gren)) "okänd" else lage$gren))
  }
  if (length(lage$andrade)) {
    hinder <- c(hinder, sprintf("Andra filer är ändrade: %s. Verktyget skickar bara katalogen och silhuetterna. Spara eller släng de andra ändringarna först.",
                                paste(lage$andrade, collapse = ", ")))
  }
  if (length(lage$ofardiga)) hinder <- c(hinder, .ofardig_text(lage$ofardiga))
  if (isTRUE(lage$efter > 0)) {
    hinder <- c(hinder, "Någon annan har skickat till main. Börja om från deras version.")
  }
  if (is.na(lage$efter) || !isTRUE(lage$kan_pusha)) {
    if (isFALSE(lage$kan_pusha)) {
      hinder <- c(hinder, paste(attr(lage$kan_pusha, "meddelande") %||% .skrivratt_text(), "Inget skickades."))
    } else {
      mer <- attr(lage$kan_pusha, "meddelande")
      hinder <- c(hinder, paste(c("Kunde inte nå GitHub, så inget skickades. Kontrollera nätverket och försök igen.",
                                  if (!is.null(mer) && nzchar(mer)) mer), collapse = "\n"))
    }
  }
  hinder
}

#' Committar och pushar ändrade katalog- och silhuettfiler på main. Stoppar om repot står på en
#' annan gren, om andra filer är ändrade eller om någon annan har skickat till main. Ger
#' list(skickat, sha); `skickat = FALSE` när ingenting var ändrat.
skicka_main <- function(repo, meddelande) {
  lage <- git_lage(repo)
  hinder <- .hinder_lage(lage)
  if (length(hinder)) stop(hinder[1], call. = FALSE)
  andrade <- intersect(.andrade_filer(repo), c(KATALOG_FILER, SILHUETT_FILER))
  if (!length(andrade) && !isTRUE(lage$fore > 0)) {
    return(list(skickat = FALSE, sha = .git(c("rev-parse", "HEAD"), repo)[1]))
  }
  if (length(andrade)) {
    for (f in andrade) .git(c("add", "--", f), repo)
    namn <- tryCatch(.git(c("config", "user.name"), repo), error = function(e) character(0))
    epost <- tryCatch(.git(c("config", "user.email"), repo), error = function(e) character(0))
    identitet <- c(if (!length(namn)) c("-c", "user.name=fiskkartor"),
                   if (!length(epost)) c("-c", "user.email=SLU-Aqua-fiskkartor@slu.se"))
    .git(c(identitet, "commit", "--quiet", "-m", meddelande), repo)
  }
  sha <- .git(c("rev-parse", "HEAD"), repo)[1]
  pushad <- tryCatch(.git(c("push", "--quiet", "origin", "main"), repo, natverk = TRUE), error = function(e) e)
  if (inherits(pushad, "error")) {
    stop(paste(c("Kunde inte skicka till main. Ändringen är committad lokalt och skickas nästa gång du försöker.",
                 conditionMessage(pushad)), collapse = "\n"), call. = FALSE)
  }
  list(skickat = TRUE, sha = sha)
}
