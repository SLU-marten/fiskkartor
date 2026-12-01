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
  # SSH utan nyckel ("Permission denied (publickey)") är ingen behörighetsfråga: inloggningen saknas.
  if (grepl("Authentication failed|could not read Username|terminal prompts disabled|interactivity has been disabled|publickey|Host key verification failed",
            text, ignore.case = TRUE)) {
    return(structure(NA, meddelande = .MEDDELANDE_INTE_INLOGGAD, inloggning = "saknas"))
  }
  if (grepl("403|Permission|denied|not allowed", text, ignore.case = TRUE)) {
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

.skrivratt_text <- function(konto = NA_character_) {
  if (is.na(konto) || !nzchar(konto)) {
    return(paste("GitHub-kontot som Git är inloggat med får inte skicka till fiskkartor. Logga in med ett annat",
                 "konto, eller be Mårten lägga till ditt konto som medarbetare på GitHub-repot SLU-marten/fiskkartor."))
  }
  sprintf(paste("Git är inloggat på GitHub som %s, som inte får skicka till fiskkartor. Logga in med ett annat",
                "konto, eller be Mårten lägga till %s som medarbetare på GitHub-repot SLU-marten/fiskkartor."), konto, konto)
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
#' antal commits före och efter origin/main (efter `git fetch`) och om användaren får pusha.
git_lage <- function(repo) {
  gren <- tryCatch(.git(c("rev-parse", "--abbrev-ref", "HEAD"), repo)[1], error = function(e) NA_character_)
  alla <- .andrade_filer(repo)
  andrade <- setdiff(alla, c(KATALOG_FILER, SILHUETT_FILER))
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
  list(gren = gren, ren = length(alla) == 0, andrade = andrade, fore = fore, efter = efter,
       kan_pusha = .tolka_push(push$utskrift, push$ok, push$tidsgrans))
}

#' Hämtar main med `git pull --ff-only`. Ger "" om det gick, annars en svensk förklaring.
hamta_main <- function(repo) {
  gren <- tryCatch(.git(c("rev-parse", "--abbrev-ref", "HEAD"), repo)[1], error = function(e) NA_character_)
  if (!identical(gren, "main")) {
    return(sprintf("Repot står på grenen %s, inte på main. Byt till main för att hämta andras ändringar.",
                   if (is.na(gren)) "okänd" else gren))
  }
  r <- .git_utfall(c("pull", "--ff-only", "--quiet", "origin", "main"), repo, natverk = TRUE,
                   tidsgrans = .NATVERK_TIDSGRANS)
  if (r$ok) return("")
  if (r$tidsgrans) {
    return(paste(.svarar_inte_text(), "Main hämtades inte, men du kan arbeta som vanligt och skicka när nätet fungerar igen."))
  }
  text <- paste(r$utskrift, collapse = "\n")
  if (grepl("overwritten|local changes|uncommitted", text, ignore.case = TRUE)) {
    return("Dina egna ändringar krockar med det som hämtades från main. Börja om från deras version under Skicka till webbplatsen.")
  }
  if (grepl("fast-forward|diverg", text, ignore.case = TRUE)) {
    return("Dina egna commits på main krockar med andras ändringar, så main kan inte hämtas automatiskt. Be Mårten om hjälp.")
  }
  if (grepl("resolve host|unable to access|could not read|Connection|timed out", text, ignore.case = TRUE)) {
    return(sprintf("Kunde inte nå GitHub, så main hämtades inte:\n%s", text))
  }
  sprintf("Kunde inte hämta main:\n%s", text)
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
  if (isTRUE(lage$efter > 0)) {
    hinder <- c(hinder, "Någon annan har skickat till main. Börja om från deras version.")
  }
  if (is.na(lage$efter) || !isTRUE(lage$kan_pusha)) {
    if (identical(lage$kan_pusha, FALSE)) {
      hinder <- c(hinder, "Du har inte skrivrättigheter till fiskkartor på GitHub. Be Mårten lägga till dig som medarbetare. Inget skickades.")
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
