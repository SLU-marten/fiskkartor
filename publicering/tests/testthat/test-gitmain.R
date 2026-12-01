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
  # En sökväg med 403 eller denied i namnet (som en slumpad tempmapp) är ingen nekad inloggning.
  for (mapp in c("C:/Temp/Rtmp1/file1d4038c2/bar", "D:/Permission denied/bar")) {
    expect_true(.tolka_push(c(sprintf("To %s", mapp), " ! [rejected]        HEAD -> main (fetch first)",
                              sprintf("error: failed to push some refs to '%s'", mapp)), FALSE))
  }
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
  expect_error(skicka_main(m$klon, "x"), "Logga in med ett annat konto")
  expect_identical(git("-C", m$klon, "rev-parse", "HEAD"), fore)
})

test_that("hindret för fel konto säger vilket konto och var inloggningen sker", {
  kan <- .tolka_push("remote: Permission to SLU-marten/fiskkartor.git denied to redisland11.", FALSE)
  h <- .hinder_lage(list(gren = "main", andrade = character(0), efter = 0L, kan_pusha = kan))
  expect_identical(h, paste(
    "Git är inloggat på GitHub som redisland11, som inte får skicka till fiskkartor. Tryck på Logga in med ett",
    "annat konto. Inloggningen öppnas i datorns standardwebbläsare: är du inloggad på GitHub som redisland11 där,",
    "logga först ut från GitHub i den webbläsaren (eller byt konto där). Har du inget konto som får skicka, be",
    "Mårten lägga till ditt konto som medarbetare på GitHub-repot SLU-marten/fiskkartor. Inget skickades."))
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

# ---- En hämtning som stannade halvvägs ------------------------------------------------------------
# Som när `git merge` inte kunde byta ut en fil som ett annat program hade öppen: filerna i `nya` har
# fått innehållet från origin/main, men HEAD och indexet står kvar.
halvvags <- function(klon, nya) {
  git("-C", klon, "fetch", "--quiet", "origin")
  for (f in nya) skriv_fil(klon, f, git("-C", klon, "show", paste0("origin/main:", f)))
}

# main_repo() med verktyg/start.R och verktyg/bort.R, och en kollega som sedan har skickat en ny
# README, en ny start.R, den nya filen verktyg/ny.R och tagit bort bort.R (plus `mer`, en funktion som
# får göra fler ändringar innan kollegan skickar).
halvvags_miljo <- function(mer = function(k) NULL) {
  m <- main_repo()
  skriv_fil(m$klon, "verktyg/start.R", "gammal start")
  skriv_fil(m$klon, "verktyg/bort.R", "tas bort")
  git("-C", m$klon, "add", "-A")
  git("-C", m$klon, "commit", "--quiet", "-m", "verktyg")
  git("-C", m$klon, "push", "--quiet", "origin", "main")
  k2 <- klona_till(m$bar, "annan")
  skriv_fil(k2, "README.md", "ny")
  skriv_fil(k2, "verktyg/start.R", "ny start")
  skriv_fil(k2, "verktyg/ny.R", "ny fil")
  git("-C", k2, "rm", "--quiet", "verktyg/bort.R")
  mer(k2)
  git("-C", k2, "add", "-A")
  git("-C", k2, "commit", "--quiet", "-m", "nytt")
  git("-C", k2, "push", "--quiet", "origin", "main")
  m
}

test_that("hamta_main gör klart en hämtning som stannade halvvägs och behåller egna ändringar", {
  m <- halvvags_miljo()
  halvvags(m$klon, c("README.md", "verktyg/ny.R"))
  skriv_fil(m$klon, "katalog/katalog.xlsx", "egen")
  # Så här fastnade git pull förut.
  expect_true(is.na(git("-C", m$klon, "pull", "--ff-only", "--quiet", "origin", "main")))
  expect_identical(hamta_main(m$klon), "")
  expect_identical(git("-C", m$klon, "rev-parse", "HEAD"), git("-C", m$bar, "rev-parse", "main"))
  expect_identical(readLines(file.path(m$klon, "README.md")), "ny")
  expect_identical(readLines(file.path(m$klon, "verktyg", "start.R")), "ny start")
  expect_identical(readLines(file.path(m$klon, "verktyg", "ny.R")), "ny fil")
  expect_false(file.exists(file.path(m$klon, "verktyg", "bort.R")))
  expect_identical(readLines(file.path(m$klon, "katalog", "katalog.xlsx")), "egen")
  expect_identical(git("-C", m$klon, "status", "--porcelain"), " M katalog/katalog.xlsx")
  expect_identical(hamta_main(m$klon), "")
})

test_that("hamta_main rör ingenting när en fil som main ändrade också är ändrad här", {
  m <- halvvags_miljo()
  halvvags(m$klon, "README.md")
  skriv_fil(m$klon, "verktyg/start.R", "egen start")
  head <- git("-C", m$klon, "rev-parse", "HEAD")
  expect_identical(hamta_main(m$klon),
                   "verktyg/start.R är ändrad på den här datorn och har också ändrats på GitHub, så main hämtades inte. Be Mårten om hjälp.")
  expect_identical(git("-C", m$klon, "rev-parse", "HEAD"), head)
  expect_identical(readLines(file.path(m$klon, "verktyg", "start.R")), "egen start")
  expect_identical(readLines(file.path(m$klon, "README.md")), "ny")
  # En egen ändring i katalogen, som main också ändrade, pekar på Börja om.
  m <- halvvags_miljo(function(k) skriv_fil(k, "katalog/katalog.xlsx", "deras"))
  halvvags(m$klon, "README.md")
  skriv_fil(m$klon, "katalog/katalog.xlsx", "min")
  expect_identical(hamta_main(m$klon),
                   "Dina egna ändringar krockar med det som hämtades från main. Börja om från deras version under Skicka till webbplatsen.")
})

test_that("en fil som inte gick att byta ut byts ut senare och hindrar skickning så länge", {
  m <- halvvags_miljo(function(k) skriv_fil(k, "katalog/katalog.xlsx", "deras"))
  halvvags(m$klon, "README.md")
  riktig <- .bara_ut
  # Excel har katalogen öppen: den går inte att byta ut.
  last <- function(repo, sokvagar, ta_bort = character(0)) riktig(repo, setdiff(sokvagar, "katalog/katalog.xlsx"), ta_bort)
  local({
    testthat::local_mocked_bindings(.bara_ut = last)
    expect_identical(hamta_main(m$klon), paste(
      "Det nya från GitHub är hämtat, men katalog/katalog.xlsx har inte bytts ut mot den nya versionen från",
      "GitHub, eftersom ett annat program har filen öppen (till exempel Excel). Stäng programmet och försök igen."))
    expect_identical(git("-C", m$klon, "rev-parse", "HEAD"), git("-C", m$bar, "rev-parse", "main"))
    expect_identical(readLines(file.path(m$klon, "katalog", "katalog.xlsx")), "a")
    l <- git_lage(m$klon)
    expect_identical(l$ofardiga, "katalog/katalog.xlsx")
    expect_match(.hinder_lage(l), "katalog/katalog.xlsx har inte bytts ut", fixed = TRUE, all = FALSE)
    expect_error(skicka_main(m$klon, "x"), "katalog/katalog.xlsx har inte bytts ut", fixed = TRUE)
  })
  # Excel är stängt: nästa kontroll byter ut filen.
  l <- git_lage(m$klon)
  expect_identical(l$ofardiga, character(0))
  expect_length(.hinder_lage(l), 0)
  expect_identical(readLines(file.path(m$klon, "katalog", "katalog.xlsx")), "deras")
  expect_false(file.exists(.uppdateringsfil(m$klon)))
  expect_identical(git("-C", m$klon, "status", "--porcelain"), character(0))
})

test_that("en fil som inte gick att byta ut men sedan ändrades lämnas som den är", {
  m <- halvvags_miljo()
  halvvags(m$klon, "README.md")
  riktig <- .bara_ut
  local({
    testthat::local_mocked_bindings(.bara_ut = function(repo, sokvagar, ta_bort = character(0)) {
      riktig(repo, setdiff(sokvagar, "verktyg/start.R"), ta_bort)
    })
    expect_match(hamta_main(m$klon), "verktyg/start.R har inte bytts ut", fixed = TRUE)
  })
  skriv_fil(m$klon, "verktyg/start.R", "egen start")
  expect_identical(hamta_main(m$klon), "")
  expect_identical(readLines(file.path(m$klon, "verktyg", "start.R")), "egen start")
  expect_false(file.exists(.uppdateringsfil(m$klon)))
  expect_identical(git_lage(m$klon)$andrade, "verktyg/start.R")
})

test_that("en fil som inte går att läsa räknas som gammal och byts ut när den går att läsa igen", {
  m <- halvvags_miljo(function(k) skriv_fil(k, "katalog/katalog.xlsx", "deras"))
  halvvags(m$klon, "README.md")
  riktig_hash <- .hash_filer
  riktig_ut <- .bara_ut
  local({
    testthat::local_mocked_bindings(
      .hash_filer = function(repo, sokvagar) {
        h <- riktig_hash(repo, sokvagar)
        h[names(h) == "katalog/katalog.xlsx"] <- .OLASBAR
        h
      },
      .bara_ut = function(repo, sokvagar, ta_bort = character(0)) {
        riktig_ut(repo, setdiff(sokvagar, "katalog/katalog.xlsx"), ta_bort)
      })
    expect_match(hamta_main(m$klon), "katalog/katalog.xlsx har inte bytts ut", fixed = TRUE)
    expect_identical(git_lage(m$klon)$ofardiga, "katalog/katalog.xlsx")
  })
  expect_identical(git_lage(m$klon)$ofardiga, character(0))
  expect_identical(readLines(file.path(m$klon, "katalog", "katalog.xlsx")), "deras")
})
