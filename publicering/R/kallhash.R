# Cachen för källfilernas sha256. Källfilerna ligger på en gemensam disk och kan vara hundratals MB,
# så hashen räknas bara om när filens storlek eller ändringstid har ändrats sedan förra gången.

# Cachemappen för verktyget. Tester skickar en egen `cache =` och rör aldrig användarens riktiga cache.
.cachemapp <- function() tools::R_user_dir("fiskkartor", "cache")

.cachefil <- function(cachemapp = .cachemapp()) file.path(cachemapp, "kallhash.json")

.sha256_fil <- function(fil) digest::digest(file = fil, algo = "sha256")

# Läser cachen. En cache som inte går att läsa räknas som tom, så att den byggs upp på nytt.
.las_kallhash <- function(cache) {
  if (!file.exists(cache)) return(list())
  tryCatch(jsonlite::fromJSON(cache, simplifyVector = FALSE), error = function(e) list())
}

# En post är giltig om storlek och ändringstid är de samma som vid hashningen.
.giltig_kallpost <- function(post, bytes, mtime) {
  is.list(post) && isTRUE(as.numeric(post$bytes) == bytes) && identical(post$mtime, mtime)
}

#' Ger sha256 för varje fil i `filer` (absoluta sökvägar), som en namngiven character-vektor. En fil som
#' saknas ger NA och får ingen post i cachen. Med `bara_cache = TRUE` räknas ingenting: en fil utan giltig
#' post ger NA (kartlistan startar sedan jobbet `hasha` för dem).
kallhash <- function(filer, cache = .cachefil(), bara_cache = FALSE) {
  stopifnot(is.character(filer))
  poster <- .las_kallhash(cache)
  nya <- list()
  res <- character(length(filer))
  for (i in seq_along(filer)) {
    fil <- filer[[i]]
    nyckel <- normalizePath(fil, winslash = "/", mustWork = FALSE)
    info <- file.info(fil)
    if (is.na(info$size)) {
      res[[i]] <- NA_character_
      next
    }
    bytes <- as.numeric(info$size)
    mtime <- sprintf("%.6f", as.numeric(info$mtime))
    post <- poster[[nyckel]]
    if (.giltig_kallpost(post, bytes, mtime)) {
      res[[i]] <- post$sha256
      next
    }
    if (bara_cache) {
      res[[i]] <- NA_character_
      next
    }
    sha <- .sha256_fil(fil)
    poster[[nyckel]] <- nya[[nyckel]] <- list(bytes = bytes, mtime = mtime, sha256 = sha)
    res[[i]] <- sha
  }
  if (length(nya)) {
    # Läs cachen på nytt precis före skrivningen och lägg bara till det som räknats här: andra
    # processer (jobbet hasha, förhandsvisningar, miniatyrer) kan ha skrivit poster medan filerna lästes.
    poster <- .las_kallhash(cache)
    poster[names(nya)] <- nya
    dir.create(dirname(cache), recursive = TRUE, showWarnings = FALSE)
    .skriv_atomiskt(function(tmp) writeLines(as.character(
      jsonlite::toJSON(poster, auto_unbox = TRUE, pretty = TRUE, digits = NA)), tmp), cache)
  }
  names(res) <- filer
  res
}
