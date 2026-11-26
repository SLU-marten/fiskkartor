# Verktygets inställningar per användare: repo (den lokala klonen), filrot (den gemensamma disken
# med kartfilerna) och data (mappen med datagrenens träd).

.installningsfil <- function() {
  file.path(tools::R_user_dir("fiskkartor", "config"), "installningar.json")
}

#' Läser inställningarna. NULL om filen saknas eller är oläslig.
las_installningar <- function(fil = .installningsfil()) {
  if (!file.exists(fil)) return(NULL)
  j <- tryCatch(jsonlite::fromJSON(fil, simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(j) || is.null(j$repo) || is.null(j$filrot)) return(NULL)
  list(repo = as.character(j$repo), filrot = as.character(j$filrot),
       data = if (is.null(j$data)) "" else as.character(j$data))
}

#' Sparar inställningarna efter att ha kontrollerat att `repo` har katalog/katalog.xlsx och att
#' `filrot` finns. `data` får saknas. Sökvägarna sparas normaliserade med "/".
spara_installningar <- function(repo, filrot, data = "", fil = .installningsfil()) {
  if (!dir.exists(repo) || !file.exists(file.path(repo, "katalog", "katalog.xlsx"))) {
    stop(sprintf("Repomappen %s har ingen katalog/katalog.xlsx. Välj mappen där du klonat fiskkartor.", repo),
         call. = FALSE)
  }
  if (!dir.exists(filrot)) {
    stop(sprintf("Filmappen %s finns inte. Kontrollera att den gemensamma disken är ansluten.", filrot),
         call. = FALSE)
  }
  if (is.null(data) || is.na(data)) data <- ""
  if (nzchar(data)) data <- normalizePath(data, winslash = "/", mustWork = FALSE)
  dir.create(dirname(fil), recursive = TRUE, showWarnings = FALSE)
  jsonlite::write_json(list(repo = normalizePath(repo, winslash = "/"),
                            filrot = normalizePath(filrot, winslash = "/"), data = data),
                       fil, auto_unbox = TRUE, pretty = TRUE)
  invisible(las_installningar(fil))
}
