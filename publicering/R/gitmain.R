# Säker Git på main i användarens lokala klon. Verktyget committar bara katalogfilerna och
# silhuettfilerna, aldrig något annat, och kör aldrig `git add -A`.

KATALOG_FILER <- c("katalog/katalog.xlsx", "katalog/katalog.csv")
SILHUETT_FILER <- file.path("webb/src/assets/arter",
                            c("silhuetter.json", "monster-sidhuvud.svg", "monster-meny.svg"))

# Tolkar utskriften från `git push --dry-run`. TRUE: pushen gick eller avvisades för att main ligger
# före. FALSE: bara behörighetsfel. NA annars (till exempel inget nätverk); utskriften följer med som
# attributet "meddelande".
.tolka_push <- function(utskrift, ok, tidsgrans = FALSE) {
  if (isTRUE(ok)) return(TRUE)
  if (isTRUE(tidsgrans)) return(structure(NA, meddelande = .svarar_inte_text()))
  text <- paste(utskrift, collapse = "\n")
  if (grepl("Authentication failed|could not read Username|terminal prompts disabled", text, ignore.case = TRUE)) {
    return(structure(NA, meddelande = .MEDDELANDE_INTE_INLOGGAD))
  }
  if (grepl("403|Permission|denied|not allowed", text, ignore.case = TRUE)) return(FALSE)
  if (grepl("non-fast-forward|fetch first|rejected", text, ignore.case = TRUE)) return(TRUE)
  structure(NA, meddelande = text)
}

# Repot är publikt, så git fetch fungerar utan inloggning och loggar aldrig in. En push (också --dry-run)
# kräver inloggning, och då öppnar Git Credential Manager ett inloggningsfönster.
.MEDDELANDE_INTE_INLOGGAD <- paste("Git är inte inloggat mot GitHub på den här datorn, så du kan inte skicka.",
                                   "Öppna repomappen i en terminal (Git Bash på Windows), kör",
                                   "git push --dry-run origin main och logga in i fönstret som öppnas.")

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
