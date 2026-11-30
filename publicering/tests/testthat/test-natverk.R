# Tidsgränsen för de korta nätverksanropen (.NATVERK_TIDSGRANS): servern är enkeltrådad, så ett
# anrop som hänger skulle låsa verktyget.

test_that(".git_utfall ger upp efter tidsgränsen och hoppar sedan över korta nätverksanrop", {
  port <- httpuv::randomPort()
  s <- serverSocket(port)  # tar emot anslutningen men svarar aldrig
  on.exit(close(s), add = TRUE)
  withr::local_envvar(NO_PROXY = "127.0.0.1", no_proxy = "127.0.0.1", HTTP_PROXY = "", http_proxy = "")
  url <- sprintf("http://127.0.0.1:%d/repo.git", port)
  .natverk_nollstall()
  on.exit(.natverk_nollstall(), add = TRUE)

  t0 <- Sys.time()
  r <- .git_utfall(c("ls-remote", url), natverk = TRUE, tidsgrans = 2)
  expect_false(r$ok)
  expect_true(r$tidsgrans)
  expect_lt(as.numeric(difftime(Sys.time(), t0, units = "secs")), 15)

  t1 <- Sys.time()
  r2 <- .git_utfall(c("ls-remote", url), natverk = TRUE, tidsgrans = 2)
  expect_true(r2$tidsgrans)
  expect_lt(as.numeric(difftime(Sys.time(), t1, units = "secs")), 1)
  expect_error(.git(c("ls-remote", url), natverk = TRUE, tidsgrans = 2), "GitHub svarade inte inom", fixed = TRUE)
})

test_that("hamta_main, git_lage och .data_nu säger att GitHub inte svarar", {
  m <- main_repo()
  .natverk_nollstall()
  on.exit(.natverk_nollstall(), add = TRUE)
  .natverk$svarar_inte <- TRUE
  expect_match(hamta_main(m$klon), "GitHub svarade inte inom", fixed = TRUE)
  l <- git_lage(m$klon)
  expect_true(is.na(l$kan_pusha))
  expect_match(attr(l$kan_pusha, "meddelande"), "GitHub svarade inte inom", fixed = TRUE)
  expect_null(.data_nu(m$bar))
  # Lokala anrop påverkas inte.
  expect_identical(l$gren, "main")
  .natverk_nollstall()
  expect_identical(hamta_main(m$klon), "")
  expect_identical(.data_nu(m$bar), "")
})
