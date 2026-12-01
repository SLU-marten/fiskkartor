test_that(".mappsvar ger snedstreck framåt och tar bort avslutande snedstreck", {
  expect_identical(.mappsvar(NA_character_), NA_character_)
  expect_identical(.mappsvar(character(0)), NA_character_)
  expect_identical(.mappsvar("  "), NA_character_)
  expect_identical(.mappsvar("C:\\Github Projects\\fiskkartor"), "C:/Github Projects/fiskkartor")
  expect_identical(.mappsvar("/Users/mårten/Kartor/"), "/Users/mårten/Kartor")
  expect_identical(.mappsvar("C:\\"), "C:/")
  expect_identical(.mappsvar("/"), "/")
})

test_that("PowerShell-skriptet bär rubriken och startmappen som base64 av UTF-8 och är bara ASCII", {
  ps <- .mappdialog_ps("C:\\Användare\\Mårten\\Kartor", "Välj mappen för dataträdet.")
  expect_false(grepl("[^\\x01-\\x7F]", ps, perl = TRUE))
  b64 <- regmatches(ps, regexpr("FromBase64String\\('[^']+'\\)", ps))
  b64 <- sub("^FromBase64String\\('", "", sub("'\\)$", "", b64))
  inn <- rawToChar(jsonlite::base64_dec(b64))
  Encoding(inn) <- "UTF-8"
  j <- jsonlite::fromJSON(inn)
  expect_identical(j$rubrik, "Välj mappen för dataträdet.")
  expect_identical(j$start, "C:\\Användare\\Mårten\\Kartor")
  expect_match(.mappdialog_ps(NA_character_, "x"), "FolderBrowserDialog", fixed = TRUE)
})

test_that("valj_mapp säger ifrån där det inte finns någon mappdialog", {
  testthat::local_mocked_bindings(.mappdialog_finns = function() FALSE)
  expect_error(valj_mapp(), "bara på Windows och macOS")
})

test_that(".filsvar ger snedstreck framåt och hoppar över tomma rader", {
  expect_identical(.filsvar(character(0)), character(0))
  expect_identical(.filsvar(NA_character_), character(0))
  expect_identical(.filsvar(c("C:\\Kartor\\Torsk lek.tif", "", "  ", "\\\\server\\delad\\Gädda.tif")),
                   c("C:/Kartor/Torsk lek.tif", "//server/delad/Gädda.tif"))
  expect_identical(.filsvar(c("/Users/mårten/a.tif", "/Users/mårten/a.tif")), "/Users/mårten/a.tif")
})

test_that("filfönstrets PowerShell-skript väljer .tif, en eller flera, och är bara ASCII", {
  ps <- .fildialog_ps("C:\\Användare\\Mårten\\Kartor", "Välj de klassade filerna", TRUE)
  expect_false(grepl("[^\\x01-\\x7F]", ps, perl = TRUE))
  b64 <- regmatches(ps, regexpr("FromBase64String\\('[^']+'\\)", ps))
  b64 <- sub("^FromBase64String\\('", "", sub("'\\)$", "", b64))
  inn <- rawToChar(jsonlite::base64_dec(b64))
  Encoding(inn) <- "UTF-8"
  j <- jsonlite::fromJSON(inn)
  expect_identical(j$rubrik, "Välj de klassade filerna")
  expect_identical(j$start, "C:\\Användare\\Mårten\\Kartor")
  expect_true(j$flera)
  expect_false(jsonlite::fromJSON(rawToChar(jsonlite::base64_dec(sub("^.*FromBase64String\\('([^']+)'.*$", "\\1",
    grep("FromBase64String", strsplit(.fildialog_ps(NA_character_, "x", FALSE), "\n")[[1]], value = TRUE)))))$flera)
  expect_match(ps, "OpenFileDialog", fixed = TRUE)
  expect_match(ps, "*.tif;*.tiff", fixed = TRUE)
  expect_match(ps, "$d.Multiselect = [bool]$a.flera", fixed = TRUE)
  # Nätverksenheter skrivs om till serversökvägar.
  expect_match(ps, "Win32_LogicalDisk", fixed = TRUE)
})

test_that("valj_filer säger ifrån där det inte finns något filfönster", {
  testthat::local_mocked_bindings(.mappdialog_finns = function() FALSE)
  expect_error(valj_filer(), "bara på Windows och macOS")
})

test_that("PowerShell kan tolka filfönstrets skript (bara Windows; fönstret själv öppnas inte)", {
  skip_on_os(c("linux", "mac", "solaris"))
  ps <- .powershell()
  skip_if_not(nzchar(ps))
  for (skript in list(.fildialog_ps("C:\\Användare\\Mårten", "Välj filerna", TRUE), .fildialog_ps(NA_character_, "x", FALSE))) {
    koll <- paste0(
      "$e = $null; [System.Management.Automation.Language.Parser]::ParseInput([Text.Encoding]::UTF8.GetString(",
      "[Convert]::FromBase64String('", gsub("[\r\n]", "", jsonlite::base64_enc(charToRaw(skript))), "')), [ref]$null, [ref]$e) | Out-Null; ",
      "if ($e.Count) { $e | ForEach-Object { $_.Message }; exit 1 } else { 'ok' }"
    )
    kommando <- gsub("[\r\n]", "", jsonlite::base64_enc(iconv(koll, "UTF-8", "UTF-16LE", toRaw = TRUE)[[1]]))
    ut <- suppressWarnings(system2(ps, c("-NoProfile", "-NonInteractive", "-EncodedCommand", kommando), stdout = TRUE, stderr = TRUE))
    expect_identical(trimws(ut[length(ut)]), "ok")
  }
})

test_that("PowerShell kan tolka mappdialogens skript (bara Windows; dialogen själv öppnas inte)", {
  skip_on_os(c("linux", "mac", "solaris"))
  ps <- .powershell()
  skip_if_not(nzchar(ps))
  skript <- .mappdialog_ps("C:\\Användare\\Mårten", "Välj mappen för dataträdet.")
  koll <- paste0(
    "$e = $null; [System.Management.Automation.Language.Parser]::ParseInput([Text.Encoding]::UTF8.GetString(",
    "[Convert]::FromBase64String('", gsub("[\r\n]", "", jsonlite::base64_enc(charToRaw(skript))), "')), [ref]$null, [ref]$e) | Out-Null; ",
    "if ($e.Count) { $e | ForEach-Object { $_.Message }; exit 1 } else { 'ok' }"
  )
  kommando <- gsub("[\r\n]", "", jsonlite::base64_enc(iconv(koll, "UTF-8", "UTF-16LE", toRaw = TRUE)[[1]]))
  ut <- suppressWarnings(system2(ps, c("-NoProfile", "-NonInteractive", "-EncodedCommand", kommando), stdout = TRUE, stderr = TRUE))
  expect_identical(trimws(ut[length(ut)]), "ok")
})
