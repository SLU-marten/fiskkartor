# Verktygets inställningar per användare: repo (den lokala klonen), filrot (mappen som äldre kartors
# källfiler anges relativt till, får vara tom) och data (mappen med datagrenens träd).

.installningsfil <- function() {
  file.path(tools::R_user_dir("fiskkartor", "config"), "installningar.json")
}

#' Läser inställningarna. NULL om filen saknas eller är oläslig.
las_installningar <- function(fil = .installningsfil()) {
  if (!file.exists(fil)) return(NULL)
  j <- tryCatch(jsonlite::fromJSON(fil, simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(j) || is.null(j$repo)) return(NULL)
  list(repo = as.character(j$repo), filrot = if (is.null(j$filrot)) "" else as.character(j$filrot),
       data = if (is.null(j$data)) "" else as.character(j$data))
}

.DATA_I_REPOT <- paste("Dataträdet får inte ligga i repot. Välj en mapp utanför repot, till exempel bredvid det.",
                       "Verktyget hämtar dataträdet dit.")

# En sökväg normaliserad med "/", också när den inte finns: den närmaste mappen som finns normaliseras
# (symlänkar, som /tmp på macOS) och resten läggs till.
.normaliserad <- function(sokvag) {
  sokvag <- sub("(.)[/\\\\]+$", "\\1", sokvag)
  rest <- character(0)
  finns <- sokvag
  while (!file.exists(finns) && !identical(dirname(finns), finns)) {
    rest <- c(basename(finns), rest)
    finns <- dirname(finns)
  }
  do.call(file.path, as.list(c(normalizePath(finns, winslash = "/", mustWork = FALSE), rest)))
}

# Sant när dataträdet `data` är repot eller ligger i det. Efter "Börja om" hamnar dataträdets gamla kopia
# och mappen mina-andringar bredvid dataträdet, och i repot skulle de låsa Skicka (andra ändrade filer).
.data_i_repot <- function(repo, data) {
  if (is.null(data) || is.na(data) || !nzchar(data) || is.null(repo) || is.na(repo) || !nzchar(repo)) return(FALSE)
  r <- .normaliserad(repo)
  d <- .normaliserad(data)
  if (.Platform$OS.type == "windows") {
    r <- tolower(r)
    d <- tolower(d)
  }
  identical(r, d) || .ar_inom(r, d)
}

# En inklistrad sökväg utan blanksteg och citattecken runt (Utforskarens "Kopiera som sökväg" ger
# "C:\\a\\b"). Som .text_kolumn() för katalogens celler.
.utan_citat <- function(x) {
  if (is.null(x) || is.na(x)) return(x)
  trimws(sub("^[\"\u201c\u201d](.*)[\"\u201c\u201d]$", "\\1", trimws(x)))
}

#' Sparar inställningarna efter att ha kontrollerat att `repo` har katalog/katalog.xlsx, att `filrot`
#' (som får vara tom) finns och att `data` (som får saknas) inte ligger i repot. Citattecken runt
#' sökvägarna tas bort, och de sparas normaliserade med "/". `filrot` behövs bara för äldre kartor vars
#' källfiler katalogen anger relativt till den; nya filer väljs var som helst i filfönstret.
spara_installningar <- function(repo, filrot = "", data = "", fil = .installningsfil()) {
  repo <- .utan_citat(repo)
  filrot <- .utan_citat(filrot)
  if (is.null(filrot) || is.na(filrot)) filrot <- ""
  data <- .utan_citat(data)
  if (!dir.exists(repo) || !file.exists(file.path(repo, "katalog", "katalog.xlsx"))) {
    stop(sprintf("Repomappen %s har ingen katalog/katalog.xlsx. Välj mappen där du klonat fiskkartor.", repo),
         call. = FALSE)
  }
  if (nzchar(filrot) && !dir.exists(filrot)) {
    stop(sprintf("Mappen %s finns inte. Kontrollera att den gemensamma disken är ansluten, eller lämna rutan tom.",
                 filrot), call. = FALSE)
  }
  if (is.null(data) || is.na(data)) data <- ""
  if (.data_i_repot(repo, data)) stop(.DATA_I_REPOT, call. = FALSE)
  if (nzchar(data)) data <- .normaliserad(data)
  dir.create(dirname(fil), recursive = TRUE, showWarnings = FALSE)
  jsonlite::write_json(list(repo = normalizePath(repo, winslash = "/"),
                            filrot = if (nzchar(filrot)) normalizePath(filrot, winslash = "/") else "",
                            data = data),
                       fil, auto_unbox = TRUE, pretty = TRUE)
  invisible(las_installningar(fil))
}
