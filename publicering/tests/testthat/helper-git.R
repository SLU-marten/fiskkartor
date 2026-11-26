git <- function(...) {
  ut <- suppressWarnings(system2("git", c(...), stdout = TRUE, stderr = TRUE))
  if (!is.null(attr(ut, "status"))) return(NA_character_)
  ut
}

bar_repo <- function() {
  skip_if(!nzchar(Sys.which("git")), "git saknas")
  r <- tempfile("bar")
  dir.create(r)
  git("init", "--bare", "--quiet", r)
  r
}

# Klonar ett bart repo och ställer in identitet.
klona_till <- function(bar, namn = "klon") {
  k <- tempfile(namn)
  git("clone", "--quiet", bar, k)
  git("-C", k, "config", "user.name", "Test")
  git("-C", k, "config", "user.email", "test@example.org")
  git("-C", k, "config", "commit.gpgsign", "false")
  k
}

skriv_fil <- function(repo, rel, text = "x") {
  f <- file.path(repo, rel)
  dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE)
  writeLines(text, f)
  invisible(f)
}

# Ett bart repo med grenen main och en första commit (katalog, silhuett och README), plus en klon.
# Ger list(bar, klon).
main_repo <- function() {
  bar <- bar_repo()
  git("-C", bar, "symbolic-ref", "HEAD", "refs/heads/main")
  k <- klona_till(bar)
  git("-C", k, "checkout", "--quiet", "-b", "main")
  skriv_fil(k, "katalog/katalog.xlsx", "a")
  skriv_fil(k, "katalog/katalog.csv", "a")
  skriv_fil(k, "webb/src/assets/arter/silhuetter.json", "{}")
  skriv_fil(k, "README.md", "r")
  git("-C", k, "add", "-A")
  git("-C", k, "commit", "--quiet", "-m", "start")
  git("-C", k, "push", "--quiet", "-u", "origin", "main")
  list(bar = bar, klon = k)
}

# Skriver katalog/katalog.json i ett dataträd med de givna kartorna (id = titel) och en liten fil per karta.
skriv_katalogjson <- function(data, kartor) {
  poster <- lapply(names(kartor), function(id) list(id = id, titel = kartor[[id]], aktuellVersion = 1L))
  f <- file.path(data, "katalog", "katalog.json")
  dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE)
  jsonlite::write_json(list(schemaVersion = 1L, kartor = poster), f, auto_unbox = TRUE, pretty = TRUE)
  for (id in names(kartor)) skriv_fil(data, file.path("kartor", "p", id, "v1", "visning.tif"), id)
  invisible(f)
}

# Lägger en karta i dataträdet (som publicera() gör) och, om `katalog = TRUE`, en rad i katalogen.
lagg_karta <- function(inst, id, titel = paste("Karta", id), katalog = TRUE) {
  f <- file.path(inst$data, "katalog", "katalog.json")
  kartor <- jsonlite::read_json(f, simplifyVector = FALSE)$kartor
  nu <- stats::setNames(vapply(kartor, function(k) k$titel, ""), vapply(kartor, function(k) k$id, ""))
  skriv_katalogjson(inst$data, c(as.list(nu), stats::setNames(list(titel), id)))
  if (katalog) {
    x <- file.path(inst$repo, "katalog", "katalog.xlsx")
    skriv_katalog(rbind(las_katalog(x)[, KATALOG_KOLUMNER], testrad(id = id, titel = titel)), x)
    exportera_csv(x)
  }
  invisible(id)
}

# Ett bart repo med grenerna main (katalog med kartan a-1, silhuetter) och data (kartan a-1), plus två
# kloner A och B med varsitt dataträd. Ger list(bar, a, b), där a och b är inställningar
# (repo, filrot, data) i samma form som verktyget använder.
skickamiljo <- function() {
  bar <- bar_repo()
  git("-C", bar, "symbolic-ref", "HEAD", "refs/heads/main")
  k <- klona_till(bar)
  git("-C", k, "checkout", "--quiet", "-b", "main")
  x <- file.path(k, "katalog", "katalog.xlsx")
  dir.create(dirname(x), recursive = TRUE)
  skriv_katalog(testrad(id = "a-1", titel = "Karta a-1"), x)
  exportera_csv(x)
  skriv_fil(k, "webb/src/assets/arter/silhuetter.json", "{\"Torsk\":{\"w\":1}}")
  skriv_fil(k, "README.md", "r")
  git("-C", k, "add", "-A")
  git("-C", k, "commit", "--quiet", "-m", "start")
  git("-C", k, "push", "--quiet", "-u", "origin", "main")
  start <- tempfile("start")
  skriv_katalogjson(start, list("a-1" = "Karta a-1"))
  skicka_data(start, bar, starta_pages = FALSE)
  inst <- function(repo) {
    d <- file.path(tempfile("arbete"), "data")
    hamta_data(bar, d)
    list(repo = repo, filrot = tempdir(), data = d)
  }
  list(bar = bar, a = inst(k), b = inst(klona_till(bar, "klonb")))
}
