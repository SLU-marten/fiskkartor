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
