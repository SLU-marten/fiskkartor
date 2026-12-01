test_that("skicka_main skickar bara katalogen och silhuetterna", {
  m <- main_repo()
  skriv_fil(m$klon, "README.md", "ändrad")
  expect_error(skicka_main(m$klon, "x"), "Andra filer är ändrade: README.md", fixed = TRUE)
  git("-C", m$klon, "checkout", "--quiet", "--", "README.md")
  expect_false(skicka_main(m$klon, "x")$skickat)
  skriv_fil(m$klon, "katalog/katalog.xlsx", "b")
  u <- skicka_main(m$klon, "katalog: ändring")
  expect_true(u$skickat)
  expect_identical(git("-C", m$bar, "rev-parse", "main"), u$sha)
  expect_identical(git("-C", m$bar, "show", "--name-only", "--format=", "main"), "katalog/katalog.xlsx")
})

test_that("skicka_main stoppar när main ligger före", {
  m <- main_repo()
  k2 <- klona_till(m$bar, "annan")
  skriv_fil(k2, "katalog/katalog.csv", "z")
  git("-C", k2, "commit", "--quiet", "-am", "annan")
  git("-C", k2, "push", "--quiet", "origin", "main")
  skriv_fil(m$klon, "katalog/katalog.xlsx", "b")
  expect_error(skicka_main(m$klon, "x"), "Någon annan har skickat till main", fixed = TRUE)
})

test_that("skicka_main stoppar på en annan gren", {
  m <- main_repo()
  git("-C", m$klon, "checkout", "--quiet", "-b", "data")
  skriv_fil(m$klon, "katalog/katalog.xlsx", "b")
  expect_error(skicka_main(m$klon, "x"), "main")
  expect_identical(git("-C", m$bar, "rev-parse", "main"), git("-C", m$klon, "rev-parse", "origin/main"))
})

test_that("hamta_main förklarar en krock", {
  m <- main_repo()
  expect_identical(hamta_main(m$klon), "")
  k2 <- klona_till(m$bar, "annan")
  skriv_fil(k2, "README.md", "annan")
  git("-C", k2, "commit", "--quiet", "-am", "annan")
  git("-C", k2, "push", "--quiet", "origin", "main")
  expect_identical(hamta_main(m$klon), "")
  expect_identical(git("-C", m$klon, "show", "HEAD:README.md"), "annan")
  # Egen commit på README.md och en ny commit hos andra: kan inte snabbspolas.
  skriv_fil(m$klon, "README.md", "egen")
  git("-C", m$klon, "commit", "--quiet", "-am", "egen")
  skriv_fil(k2, "README.md", "annan2")
  git("-C", k2, "commit", "--quiet", "-am", "annan2")
  git("-C", k2, "push", "--quiet", "origin", "main")
  expect_match(hamta_main(m$klon), "krock|egna", ignore.case = TRUE)
  git("-C", m$klon, "checkout", "--quiet", "-b", "data")
  expect_match(hamta_main(m$klon), "main")
})

test_that("kan_pusha är TRUE när main bara ligger före", {
  m <- main_repo()
  k2 <- klona_till(m$bar, "annan")
  skriv_fil(k2, "katalog/katalog.csv", "z")
  git("-C", k2, "commit", "--quiet", "-am", "annan")
  git("-C", k2, "push", "--quiet", "origin", "main")
  l <- git_lage(m$klon)
  expect_identical(l$gren, "main")
  expect_identical(l$efter, 1L)
  expect_identical(l$fore, 0L)
  expect_true(l$kan_pusha)
  expect_true(l$ren)
  expect_identical(l$andrade, character(0))
})

test_that("git_lage listar andra ändrade filer", {
  m <- main_repo()
  skriv_fil(m$klon, "README.md", "ändrad")
  skriv_fil(m$klon, "katalog/katalog.xlsx", "b")
  skriv_fil(m$klon, "ny.txt", "n")
  l <- git_lage(m$klon)
  expect_setequal(l$andrade, c("README.md", "ny.txt"))
  expect_false(l$ren)
})

test_that(".tolka_push skiljer behörighet från krock", {
  expect_false(.tolka_push("remote: Permission to SLU-marten/fiskkartor.git denied to x.", FALSE))
  r <- .tolka_push(c("remote: Permission to SLU-marten/fiskkartor.git denied to redisland11.",
                     "fatal: unable to access 'https://github.com/SLU-marten/fiskkartor.git/': The requested URL returned error: 403"), FALSE)
  expect_false(r)
  expect_equal(attr(r, "inloggning"), "nekad")
  expect_equal(attr(r, "konto"), "redisland11")
  expect_match(attr(r, "meddelande"), "inloggat på GitHub som redisland11, som inte får skicka", fixed = TRUE)
  # SSH utan nyckel är en saknad inloggning, inte en fråga om skrivrätt.
  r <- .tolka_push(c("git@github.com: Permission denied (publickey).", "fatal: Could not read from remote repository."), FALSE)
  expect_true(is.na(r))
  expect_equal(attr(r, "inloggning"), "saknas")
  expect_false(.tolka_push("fatal: unable to access: The requested URL returned error: 403", FALSE))
  for (u in c("remote: Authentication failed for 'https://github.com/x.git'",
              "fatal: could not read Username for 'https://github.com': terminal prompts disabled")) {
    r <- .tolka_push(u, FALSE)
    expect_true(is.na(r))
    expect_match(attr(r, "meddelande"), "inte inloggat", fixed = TRUE)
  }
  expect_true(.tolka_push(" ! [rejected]        main -> main (fetch first)", FALSE))
  expect_true(.tolka_push("! [rejected] main -> main (non-fast-forward)", FALSE))
  expect_true(.tolka_push("Everything up-to-date", TRUE))
  expect_true(is.na(.tolka_push("fatal: Could not resolve host: github.com", FALSE)))
})

test_that("skicka_main stoppar utan commit när hämtningen misslyckas", {
  m <- main_repo()
  git("-C", m$klon, "remote", "set-url", "origin", file.path(tempdir(), "finns-inte-alls"))
  skriv_fil(m$klon, "katalog/katalog.xlsx", "b")
  fore <- git("-C", m$klon, "rev-parse", "HEAD")
  expect_error(skicka_main(m$klon, "x"), "Kunde inte nå GitHub")
  expect_identical(git("-C", m$klon, "rev-parse", "HEAD"), fore)
})

test_that("skicka_main stoppar utan commit när skrivrättighet saknas", {
  m <- main_repo()
  skriv_fil(m$klon, "katalog/katalog.xlsx", "b")
  fore <- git("-C", m$klon, "rev-parse", "HEAD")
  testthat::local_mocked_bindings(
    git_lage = function(repo) list(gren = "main", ren = FALSE, andrade = character(0),
                                   fore = 0L, efter = 0L, kan_pusha = FALSE))
  expect_error(skicka_main(m$klon, "x"), "Be Mårten")
  expect_identical(git("-C", m$klon, "rev-parse", "HEAD"), fore)
})

test_that("stoppen före commit lämnar HEAD orörd", {
  m <- main_repo()
  fore <- git("-C", m$klon, "rev-parse", "HEAD")
  skriv_fil(m$klon, "katalog/katalog.xlsx", "b")
  skriv_fil(m$klon, "README.md", "ändrad")
  expect_error(skicka_main(m$klon, "x"), "Andra filer")
  git("-C", m$klon, "checkout", "--quiet", "--", "README.md")
  git("-C", m$klon, "checkout", "--quiet", "-b", "data")
  expect_error(skicka_main(m$klon, "x"), "main")
  git("-C", m$klon, "checkout", "--quiet", "main")
  expect_identical(git("-C", m$klon, "rev-parse", "HEAD"), fore)
})

test_that("en kvarlämnad lokal commit skickas vid nästa försök", {
  m <- main_repo()
  skriv_fil(m$klon, "katalog/katalog.xlsx", "b")
  git("-C", m$klon, "commit", "--quiet", "-am", "kvar")
  expect_identical(git_lage(m$klon)$fore, 1L)
  u <- skicka_main(m$klon, "x")
  expect_true(u$skickat)
  expect_identical(git("-C", m$bar, "rev-parse", "main"), git("-C", m$klon, "rev-parse", "HEAD"))
  expect_identical(u$sha, git("-C", m$bar, "rev-parse", "main"))
  expect_false(skicka_main(m$klon, "x")$skickat)
})

test_that(".git_utfall kör git med LC_ALL och LANGUAGE satta till C och återställer dem", {
  skip_on_os("windows")
  withr::local_envvar(LC_ALL = "C.UTF-8", LANGUAGE = "sv")
  r <- .git_utfall(c("-c", "alias.milj=!echo $LC_ALL/$LANGUAGE", "milj"))
  expect_identical(r$utskrift, "C/C")
  expect_identical(Sys.getenv("LC_ALL"), "C.UTF-8")
  expect_identical(Sys.getenv("LANGUAGE"), "sv")
})

test_that("Excels låsfil och systemfiler från macOS och Windows räknas inte som andra ändrade filer", {
  ignorera <- test_path("..", "..", "..", ".gitignore")
  skip_if_not(file.exists(ignorera), "repots .gitignore finns inte här")
  m <- main_repo()
  file.copy(ignorera, file.path(m$klon, ".gitignore"))
  git("-C", m$klon, "add", ".gitignore")
  git("-C", m$klon, "commit", "--quiet", "-m", "gitignore")
  git("-C", m$klon, "push", "--quiet", "origin", "main")
  skriv_fil(m$klon, "katalog/~$katalog.xlsx", "lås")
  skriv_fil(m$klon, "katalog/.DS_Store", "x")
  skriv_fil(m$klon, "webb/Thumbs.db", "x")
  skriv_fil(m$klon, "katalog/desktop.ini", "x")
  l <- git_lage(m$klon)
  expect_identical(l$andrade, character(0))
  expect_true(l$ren)
})

test_that("main-hindret och startens krock pekar på Börja om från deras version", {
  expect_identical(.hinder_lage(list(gren = "main", andrade = character(0), efter = 1L, kan_pusha = TRUE)),
                   "Någon annan har skickat till main. Börja om från deras version.")
  m <- main_repo()
  k2 <- klona_till(m$bar, "annan")
  skriv_fil(k2, "katalog/katalog.xlsx", "deras")
  git("-C", k2, "commit", "--quiet", "-am", "deras")
  git("-C", k2, "push", "--quiet", "origin", "main")
  skriv_fil(m$klon, "katalog/katalog.xlsx", "min")
  expect_identical(hamta_main(m$klon),
                   "Dina egna ändringar krockar med det som hämtades från main. Börja om från deras version under Skicka till webbplatsen.")
})

test_that(".https_adress gör om SSH-adresser till GitHub", {
  expect_equal(.https_adress("git@github.com:SLU-marten/fiskkartor.git"), "https://github.com/SLU-marten/fiskkartor.git")
  expect_equal(.https_adress("ssh://git@github.com/SLU-marten/fiskkartor"), "https://github.com/SLU-marten/fiskkartor.git")
  expect_true(is.na(.https_adress("https://github.com/SLU-marten/fiskkartor.git")))
  expect_true(is.na(.https_adress("/tmp/origin.git")))
})

test_that("logga_in_github byter SSH till HTTPS, glömmer en nekad inloggning och tillåter inloggningsfönstret", {
  m <- main_repo()
  git("-C", m$klon, "remote", "set-url", "origin", "git@github.com:SLU-marten/fiskkartor.git")
  anrop <- list()
  riktig <- .git_utfall
  testthat::local_mocked_bindings(.git_utfall = function(args, mapp = NULL, natverk = FALSE, tidsgrans = 0, miljo = NULL, indata = NULL) {
    if (args[1] %in% c("remote", "config")) return(riktig(args, mapp))
    anrop[[length(anrop) + 1]] <<- list(args = args, miljo = miljo, indata = indata, tidsgrans = tidsgrans)
    if (identical(args[1], "push")) list(ok = TRUE, utskrift = "Everything up-to-date", tidsgrans = FALSE)
    else list(ok = TRUE, utskrift = character(0), tidsgrans = FALSE)
  })
  r <- logga_in_github(m$klon, glom = TRUE)
  expect_true(r$kan_pusha)
  expect_true(r$bytt_till_https)
  expect_equal(trimws(system2("git", c("-C", m$klon, "config", "--get", "remote.origin.url"), stdout = TRUE)),
               "https://github.com/SLU-marten/fiskkartor.git")
  expect_equal(anrop[[1]]$args, c("credential", "reject"))
  expect_equal(anrop[[1]]$indata, c("protocol=https", "host=github.com", ""))
  expect_equal(anrop[[2]]$args[1:2], c("push", "--dry-run"))
  expect_equal(anrop[[2]]$miljo[["GCM_INTERACTIVE"]], "auto")
  expect_equal(anrop[[2]]$tidsgrans, 600)
})
