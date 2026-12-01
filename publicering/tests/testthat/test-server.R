# Tester för den lokala servern: nyckel, kaka, Host-kontroll, filer och Range.

gor_req <- function(sokvag = "/", metod = "GET", query = "", kaka = NULL, host = "127.0.0.1:5555",
                    rubriker = list(), range = NULL) {
  req <- new.env()
  req$REQUEST_METHOD <- metod
  req$PATH_INFO <- sokvag
  req$QUERY_STRING <- query
  req$HTTP_HOST <- host
  if (!is.null(kaka)) req$HTTP_COOKIE <- kaka
  if (!is.null(range)) req$HTTP_RANGE <- range
  for (n in names(rubriker)) assign(n, rubriker[[n]], envir = req)
  req
}

# Ett läge med egna temp-mappar. Returnerar lista med lage, webbmapp och cachemapp.
testlage <- function(env = parent.frame()) {
  rot <- withr::local_tempdir(.local_envir = env)
  webbmapp <- file.path(rot, "webb")
  dir.create(file.path(webbmapp, "assets"), recursive = TRUE)
  writeLines("<html>redigera</html>", file.path(webbmapp, "redigera.html"))
  writeLines("console.log(1)", file.path(webbmapp, "assets", "app.js"))
  cachemapp <- file.path(rot, "cache")
  dir.create(cachemapp)
  lage <- .skapa_lage(port = 5555L, nyckel = "hemlig", installningsfil = file.path(rot, "inst.json"),
                      cachemapp = cachemapp, webbmapp = webbmapp)
  list(lage = lage, webbmapp = webbmapp, cachemapp = cachemapp, rot = rot)
}

kaka_ok <- "fiskkartor=hemlig"

header <- function(svar, namn) {
  h <- svar$headers
  i <- which(tolower(names(h)) == tolower(namn))
  if (length(i)) h[[i[1]]] else NULL
}

test_that("serva_fil svarar 206 med rätt byte", {
  f <- withr::local_tempfile(fileext = ".tif")
  bytes <- as.raw(sample(0:255, 5000, replace = TRUE))
  writeBin(bytes, f)

  s <- serva_fil(f, range = "bytes=100-199")
  expect_equal(s$status, 206L)
  expect_equal(header(s, "Content-Range"), "bytes 100-199/5000")
  expect_equal(header(s, "Accept-Ranges"), "bytes")
  expect_identical(s$body, bytes[101:200])

  for (r in c("bytes=4900-", "bytes=-100")) {
    s <- serva_fil(f, range = r)
    expect_equal(s$status, 206L)
    expect_equal(header(s, "Content-Range"), "bytes 4900-4999/5000")
    expect_identical(s$body, bytes[4901:5000])
  }

  s <- serva_fil(f, range = "bytes=6000-")
  expect_equal(s$status, 416L)
  expect_equal(header(s, "Content-Range"), "bytes */5000")
  expect_equal(serva_fil(f, range = "bytes=abc")$status, 416L)
  expect_equal(serva_fil(f, range = "bytes=200-100")$status, 416L)

  # b efter filens slut kortas av
  s <- serva_fil(f, range = "bytes=4990-9999")
  expect_equal(s$status, 206L)
  expect_equal(header(s, "Content-Range"), "bytes 4990-4999/5000")

  s <- serva_fil(f)
  expect_equal(s$status, 200L)
  expect_identical(s$body, bytes)
  expect_equal(header(s, "Accept-Ranges"), "bytes")
  expect_equal(header(s, "Content-Type"), "image/tiff")
})

test_that("serva_fil ger 404 för en saknad fil och rätt Content-Type", {
  expect_equal(serva_fil(file.path(tempdir(), "finns_inte.tif"))$status, 404L)
  f <- withr::local_tempfile(fileext = ".css")
  writeLines("a{}", f)
  expect_equal(header(serva_fil(f), "Content-Type"), "text/css; charset=utf-8")
  expect_equal(header(serva_fil(f, typ = "x/y"), "Content-Type"), "x/y")
})

test_that("nyckeln blir en kaka", {
  t <- testlage()
  app <- skapa_app(t$lage)
  s <- app$call(gor_req("/", query = "?nyckel=hemlig"))
  expect_equal(s$status, 302L)
  expect_equal(header(s, "Location"), "/")
  k <- header(s, "Set-Cookie")
  expect_equal(k, "fiskkartor=hemlig; HttpOnly; SameSite=Strict; Path=/")
  expect_equal(app$call(gor_req("/", query = "?nyckel=fel"))$status, 403L)
  expect_equal(app$call(gor_req("/", query = "nyckel=hemlig"))$status, 302L)
})

test_that("utan kaka eller med fel Host blir det 403", {
  t <- testlage()
  app <- skapa_app(t$lage)
  expect_equal(app$call(gor_req("/"))$status, 403L)
  expect_equal(app$call(gor_req("/", kaka = "fiskkartor=fel"))$status, 403L)
  expect_equal(app$call(gor_req("/", kaka = "annan=1; fiskkartor=hemlig"))$status, 200L)
  expect_equal(app$call(gor_req("/", kaka = kaka_ok, host = "localhost:5555"))$status, 200L)
  expect_equal(app$call(gor_req("/", kaka = kaka_ok, host = "evil.example:1234"))$status, 403L)
  expect_equal(app$call(gor_req("/", kaka = kaka_ok, host = "127.0.0.1:9999"))$status, 403L)
  expect_equal(app$call(gor_req("/", kaka = kaka_ok, host = "127.0.0.1"))$status, 403L)
  # också nyckelanropet kontrollerar Host
  expect_equal(app$call(gor_req("/", query = "?nyckel=hemlig", host = "evil.example:1234"))$status, 403L)
})

test_that("en sida utan kaka förklarar hur verktyget öppnas i en annan webbläsare; API:t svarar med JSON", {
  t <- testlage()
  app <- skapa_app(t$lage)
  for (s in list(app$call(gor_req("/")), app$call(gor_req("/kartor")), app$call(gor_req("/", query = "?nyckel=fel")))) {
    expect_equal(s$status, 403L)
    expect_match(header(s, "Content-Type"), "^text/html")
    sida <- rawToChar(s$body)
    Encoding(sida) <- "UTF-8"
    expect_match(sida, "Öppna i en annan webbläsare", fixed = TRUE)
    expect_match(sida, "Redigera fiskkartor", fixed = TRUE)
    expect_false(grepl("hemlig", sida, fixed = TRUE))
  }
  for (s in list(app$call(gor_req("/api/lage")), app$call(gor_req("/miniatyr/0123456789abcdef.png")),
                 app$call(gor_req("/api/x", metod = "POST", rubriker = list(HTTP_X_FISKKARTOR = "1"))))) {
    expect_equal(s$status, 403L)
    expect_match(header(s, "Content-Type"), "^application/json")
  }
})

test_that("GET /api/adress ger adressen med nyckeln, bara med kakan", {
  t <- testlage()
  app <- skapa_app(t$lage)
  s <- app$call(gor_req("/api/adress", kaka = kaka_ok))
  expect_equal(s$status, 200L)
  expect_equal(jsonlite::fromJSON(rawToChar(s$body))$adress, "http://127.0.0.1:5555/?nyckel=hemlig")
  expect_equal(app$call(gor_req("/api/adress"))$status, 403L)
})

test_that("ändrande anrop kräver X-Fiskkartor", {
  t <- testlage()
  app <- skapa_app(t$lage)
  expect_equal(app$call(gor_req("/api/x", metod = "POST", kaka = kaka_ok))$status, 403L)
  expect_equal(app$call(gor_req("/api/x", metod = "PUT", kaka = kaka_ok,
                                rubriker = list(HTTP_X_FISKKARTOR = "0")))$status, 403L)
  # med huvudet går anropet vidare (här: okänd API-väg)
  expect_equal(app$call(gor_req("/api/x", metod = "POST", kaka = kaka_ok,
                                rubriker = list(HTTP_X_FISKKARTOR = "1")))$status, 404L)
  expect_equal(app$call(gor_req("/api/x", metod = "GET", kaka = kaka_ok))$status, 404L)
})

test_that("alla svar har Referrer-Policy och gränssnittets filer Cache-Control: no-store", {
  t <- testlage()
  app <- skapa_app(t$lage)
  svar <- list(
    app$call(gor_req("/")),
    app$call(gor_req("/", kaka = kaka_ok, host = "evil:1")),
    app$call(gor_req("/", query = "?nyckel=hemlig")),
    app$call(gor_req("/", query = "?nyckel=fel")),
    app$call(gor_req("/", kaka = kaka_ok)),
    app$call(gor_req("/assets/app.js", kaka = kaka_ok)),
    app$call(gor_req("/api/okand", kaka = kaka_ok)))
  for (s in svar) expect_equal(header(s, "Referrer-Policy"), "no-referrer")
  expect_equal(header(svar[[5]], "Cache-Control"), "no-store")
  expect_equal(header(svar[[6]], "Cache-Control"), "no-store")
  expect_equal(header(svar[[6]], "Content-Type"), "text/javascript; charset=utf-8")
})

test_that("/ ger redigera.html, liksom /kartor, men /api/okand ger 404", {
  t <- testlage()
  app <- skapa_app(t$lage)
  for (p in c("/", "/kartor", "/kartor/abc")) {
    s <- app$call(gor_req(p, kaka = kaka_ok))
    expect_equal(s$status, 200L)
    expect_equal(header(s, "Content-Type"), "text/html; charset=utf-8")
    expect_match(rawToChar(s$body), "redigera", fixed = TRUE)
  }
  s <- app$call(gor_req("/api/okand", kaka = kaka_ok))
  expect_equal(s$status, 404L)
  expect_equal(header(s, "Content-Type"), "application/json; charset=utf-8")
  expect_equal(jsonlite::fromJSON(rawToChar(s$body))$fel, "Hittar inte /api/okand.")
  # stigar ut ur webbmappen ger 400
  expect_equal(app$call(gor_req("/..%2F..%2Fetc/passwd", kaka = kaka_ok))$status, 400L)
  expect_equal(app$call(gor_req("/../secret", kaka = kaka_ok))$status, 400L)
})

test_that("rutter, JSON och felklasser", {
  t <- testlage()
  t$lage$rutter <- list(
    list(metod = "GET", monster = "^/api/kartor/([^/]+)$",
         fn = function(req, lage, delar) list(id = delar[[1]], tom = NULL, saknas = NA, n = 1L)),
    list(metod = "GET", monster = "^/api/rå$",
         fn = function(req, lage, delar) list(status = 201L, headers = list("X-A" = "b"),
                                              body = charToRaw("hej"))),
    list(metod = "GET", monster = "^/api/konflikt$",
         fn = function(req, lage, delar) stop(structure(class = c("fiskkartor_konflikt", "error", "condition"),
                                                        list(message = "Ändrad av någon annan.", call = NULL)))),
    list(metod = "GET", monster = "^/api/dubblett$",
         fn = function(req, lage, delar) stop(structure(class = c("fiskkartor_dubblett", "error", "condition"),
                                                        list(message = "Finns redan.", call = NULL)))),
    list(metod = "GET", monster = "^/api/upptagen$",
         fn = function(req, lage, delar) stop(structure(class = c("fiskkartor_upptagen", "error", "condition"),
                                                        list(message = "Upptagen.", call = NULL)))),
    list(metod = "GET", monster = "^/api/dalig$", fn = function(req, lage, delar) .http_fel(400, "Fel indata.")),
    list(metod = "GET", monster = "^/api/krasch$", fn = function(req, lage, delar) stop("boom")))
  app <- skapa_app(t$lage)
  anrop <- function(p, ...) app$call(gor_req(p, kaka = kaka_ok, ...))

  s <- anrop("/api/kartor/ab%20c")
  expect_equal(s$status, 200L)
  expect_equal(header(s, "Content-Type"), "application/json; charset=utf-8")
  expect_equal(rawToChar(s$body), '{"id":"ab c","tom":null,"saknas":null,"n":1}')
  s <- anrop("/api/rå")
  expect_equal(s$status, 201L)
  expect_equal(header(s, "Referrer-Policy"), "no-referrer")
  expect_equal(anrop("/api/konflikt")$status, 409L)
  expect_equal(anrop("/api/dubblett")$status, 409L)
  expect_equal(anrop("/api/upptagen")$status, 409L)
  s <- anrop("/api/dalig")
  expect_equal(s$status, 400L)
  expect_equal(jsonlite::fromJSON(rawToChar(s$body))$fel, "Fel indata.")
  s <- anrop("/api/krasch")
  expect_equal(s$status, 500L)
  expect_equal(jsonlite::fromJSON(rawToChar(s$body))$fel, "boom")
  expect_equal(anrop("/api/kartor/a/b")$status, 404L)
})

test_that(".inom_filrot vägrar en grannmapp med samma början", {
  tmp <- withr::local_tempdir()
  rot <- file.path(tmp, "rot")
  dir.create(rot)
  dir.create(file.path(tmp, "rot2"))
  writeLines("x", file.path(rot, "a.tif"))
  writeLines("x", file.path(tmp, "rot2", "x.tif"))
  expect_equal(.inom_filrot(rot, "a.tif"), normalizePath(file.path(rot, "a.tif"), winslash = "/"))
  expect_equal(.inom_filrot(rot, "under/mapp/ny.tif"),
               paste0(normalizePath(rot, winslash = "/"), "/under/mapp/ny.tif"))
  fel <- function(rel) tryCatch(.inom_filrot(rot, rel), fiskkartor_http = function(e) e)
  e <- fel("../rot2/x.tif")
  expect_s3_class(e, "fiskkartor_http")
  expect_equal(e$status, 400L)
  expect_match(conditionMessage(e), "filrot|Sökvägen", perl = TRUE)
  expect_equal(fel(file.path(tmp, "rot2", "x.tif"))$status, 400L)
  expect_equal(fel("/etc/passwd")$status, 400L)
  expect_equal(fel("C:/Windows/x.tif")$status, 400L)
  expect_equal(fel("a/../../rot2/x.tif")$status, 400L)
  expect_equal(fel("a\\..\\..\\rot2\\x.tif")$status, 400L)
  expect_equal(fel("")$status, 400L)
  expect_equal(fel("..")$status, 400L)
  # skiftläge godtas bara när kontrollen är skiftlägesokänslig (Windows)
  expect_false(.ar_inom("C:/Filrot", "C:/filrot/a.tif", skiftokanslig = FALSE))
  expect_true(.ar_inom("C:/Filrot", "C:/filrot/a.tif", skiftokanslig = TRUE))
  expect_false(.ar_inom("C:/filrot", "C:/filrot2/a.tif", skiftokanslig = TRUE))
  expect_false(.ar_inom("C:/filrot", "C:/filrot", skiftokanslig = TRUE))
})

test_that(".inom_filrot vägrar en symlänk ut ur filrot", {
  skip_on_os("windows")
  tmp <- withr::local_tempdir()
  rot <- file.path(tmp, "rot")
  ute <- file.path(tmp, "ute")
  dir.create(rot)
  dir.create(ute)
  writeLines("hemligt", file.path(ute, "h.tif"))
  skip_if(!file.symlink(ute, file.path(rot, "lank")), "symlänkar går inte att skapa")
  e <- tryCatch(.inom_filrot(rot, "lank/h.tif"), fiskkartor_http = function(e) e)
  expect_s3_class(e, "fiskkartor_http")
  expect_equal(e$status, 400L)
})

test_that("forhandsvisning och miniatyr godtar bara vitlistade namn", {
  t <- testlage()
  app <- skapa_app(t$lage)
  hash <- "0123456789abcdef"
  mapp <- file.path(t$cachemapp, "forhandsvisning", hash)
  dir.create(mapp, recursive = TRUE)
  writeBin(as.raw(1:50), file.path(mapp, "visning.tif"))
  writeBin(as.raw(1:50), file.path(mapp, "annat.tif"))
  dir.create(file.path(t$cachemapp, "miniatyrer"))
  writeBin(as.raw(1:20), file.path(t$cachemapp, "miniatyrer", paste0(hash, ".png")))
  anrop <- function(p, ...) app$call(gor_req(p, kaka = kaka_ok, ...))

  s <- anrop(paste0("/forhandsvisning/", hash, "/visning.tif"), range = "bytes=0-9")
  expect_equal(s$status, 206L)
  expect_equal(s$body, as.raw(1:10))
  expect_equal(anrop(paste0("/forhandsvisning/", hash, "/visning.tif"))$status, 200L)
  expect_equal(anrop("/forhandsvisning/xyz/visning.tif")$status, 404L)
  expect_equal(anrop(paste0("/forhandsvisning/", hash, "/annat.tif"))$status, 404L)
  expect_equal(anrop(paste0("/forhandsvisning/", hash, "/radata.tif"))$status, 404L)  # finns inte på disk
  expect_equal(anrop(paste0("/forhandsvisning/", toupper(hash), "/visning.tif"))$status, 404L)
  expect_equal(anrop(paste0("/forhandsvisning/", hash, "/../visning.tif"))$status, 404L)
  expect_equal(anrop(paste0("/forhandsvisning/", hash, "/"))$status, 404L)
  expect_equal(anrop("/forhandsvisning/")$status, 404L)

  s <- anrop(paste0("/miniatyr/", hash, ".png"))
  expect_equal(s$status, 200L)
  expect_equal(header(s, "Content-Type"), "image/png")
  expect_equal(anrop("/miniatyr/xyz.png")$status, 404L)
  expect_equal(anrop(paste0("/miniatyr/", hash, ".jpg"))$status, 404L)
  expect_equal(anrop(paste0("/miniatyr/", hash, ".png/x"))$status, 404L)
})

test_that("sökvägar med svenska tecken och blanksteg", {
  mapp <- withr::local_tempdir()
  nfd <- stringi::stri_trans_nfd("Gädda uppväxt ö.tif")
  nfc <- stringi::stri_trans_nfc("Gädda uppväxt ö.tif")
  expect_false(identical(nfd, nfc))
  bytes <- as.raw(1:100)
  writeBin(bytes, file.path(mapp, nfd))
  # den URL-avkodade sökvägen är oftast NFC, men filen ligger med NFD-namn
  s <- serva_fil(file.path(mapp, nfc), range = "bytes=0-9")
  expect_equal(s$status, 206L)
  expect_identical(s$body, bytes[1:10])
  expect_equal(serva_fil(file.path(mapp, nfd), range = "bytes=0-9")$status, 206L)

  # och tvärtom: NFC på disk, NFD i sökvägen
  mapp2 <- withr::local_tempdir()
  writeBin(bytes, file.path(mapp2, nfc))
  expect_equal(serva_fil(file.path(mapp2, nfd), range = "bytes=0-9")$status, 206L)

  # via servern: procentkodad UTF-8-sökväg i gränssnittets mapp
  t <- testlage()
  writeLines("a{}", file.path(t$webbmapp, "assets", nfc))
  app <- skapa_app(t$lage)
  s <- app$call(gor_req("/assets/G%C3%A4dda%20uppv%C3%A4xt%20%C3%B6.tif", kaka = kaka_ok))
  expect_equal(s$status, 200L)
  expect_equal(header(s, "Content-Type"), "image/tiff")
})

test_that("nyckeln är 32 hexadecimala tecken och rör inte slumptalsfröet", {
  set.seed(42)
  fore <- .Random.seed
  n1 <- .ny_nyckel()
  n2 <- .ny_nyckel()
  expect_match(n1, "^[0-9a-f]{32}$")
  expect_false(identical(n1, n2))
  expect_identical(.Random.seed, fore)
})

test_that("en riktig server svarar", {
  skip_if(!nzchar(Sys.which("curl")), "curl saknas")
  t <- testlage()
  port <- httpuv::randomPort()
  t$lage$port <- port
  hash <- "0123456789abcdef"
  mapp <- file.path(t$cachemapp, "forhandsvisning", hash)
  dir.create(mapp, recursive = TRUE)
  writeBin(as.raw(sample(0:255, 5000, replace = TRUE)), file.path(mapp, "visning.tif"))
  writeBin(charToRaw("a{}\n"), file.path(t$webbmapp, "assets", "Gädda ö.css"))  # LF också på Windows
  server <- httpuv::startServer("127.0.0.1", port, skapa_app(t$lage))
  withr::defer(httpuv::stopServer(server))

  kor_curl <- function(url, ..., kaka = TRUE) {
    ut <- tempfile("ut"); status <- tempfile("status"); hdr <- tempfile("hdr")
    args <- c("-s", "-D", hdr, "-o", ut, "-w", "%{http_code}",
              if (kaka) c("-H", paste0("Cookie: ", kaka_ok)), ..., paste0("http://127.0.0.1:", port, url))
    system2("curl", shQuote(args), stdout = status, stderr = FALSE, wait = FALSE)
    start <- Sys.time()
    klar <- function() file.exists(status) && file.size(status) > 0
    while (!klar() && as.numeric(Sys.time() - start, units = "secs") < 5) httpuv::service(20)
    expect_true(klar())
    list(huvud = readLines(hdr, warn = FALSE), kropp = readBin(ut, "raw", 1e6))
  }

  r <- kor_curl(paste0("/forhandsvisning/", hash, "/visning.tif"), "-r", "0-9")
  expect_match(r$huvud[1], " 206 ")
  expect_true(any(grepl("^Content-Range: bytes 0-9/5000", r$huvud, ignore.case = TRUE)))
  expect_true(any(grepl("^Referrer-Policy: no-referrer", r$huvud, ignore.case = TRUE)))
  expect_length(r$kropp, 10L)

  r <- kor_curl(paste0("/forhandsvisning/", hash, "/visning.tif"), kaka = FALSE)
  expect_match(r$huvud[1], " 403 ")

  r <- kor_curl("/assets/G%C3%A4dda%20%C3%B6.css")
  expect_match(r$huvud[1], " 200 ")
  expect_equal(rawToChar(r$kropp), "a{}\n")
})

test_that(".inom_filrot vägrar en tom eller saknad filrot", {
  for (rot in list("", NA_character_, NULL, character(0), file.path(tempdir(), "finns_inte_alls"))) {
    e <- tryCatch(.inom_filrot(rot, "etc/passwd"), fiskkartor_http = function(e) e)
    expect_s3_class(e, "fiskkartor_http")
    expect_equal(e$status, 400L)
  }
  # en fil är inte en mapp
  f <- withr::local_tempfile()
  writeLines("x", f)
  expect_equal(tryCatch(.inom_filrot(f, "a"), fiskkartor_http = function(e) e$status), 400L)
})

test_that("gränssnittet serveras inte från en tom eller saknad webbmapp", {
  t <- testlage()
  for (w in c("", file.path(t$rot, "saknas"))) {
    t$lage$webbmapp <- w
    app <- skapa_app(t$lage)
    for (p in c("/etc/hostname", "/", "/kartor")) {
      s <- app$call(gor_req(p, kaka = kaka_ok))
      expect_true(s$status >= 400L)
      expect_false(grepl("localhost", rawToChar(s$body)))
    }
  }
  e <- tryCatch(.kontrollera_webbmapp(""), error = function(e) e)
  expect_s3_class(e, "error")
  expect_match(conditionMessage(e), "redigera")
  expect_equal(.kontrollera_webbmapp(t$webbmapp), t$webbmapp)
})

test_that("nyckeln hämtas från operativsystemets slump, aldrig från /dev/urandom på Windows", {
  # Windows: bara PowerShell-grenen används, urandom-grenen får inte anropas
  testthat::local_mocked_bindings(
    .ar_windows = function() TRUE,
    .slump_unix = function() stop("får inte anropas på Windows"),
    .slump_windows = function() strrep("ab", 16))
  expect_equal(.ny_nyckel(), strrep("ab", 16))
  testthat::local_mocked_bindings(
    .ar_windows = function() FALSE,
    .slump_unix = function() strrep("cd", 16),
    .slump_windows = function() stop("får inte anropas på unix"))
  expect_equal(.ny_nyckel(), strrep("cd", 16))
})

test_that("nyckeln faller tillbaka på slumptalen, utan att röra fröet, när OS-slump saknas", {
  testthat::local_mocked_bindings(
    .ar_windows = function() TRUE,
    .slump_windows = function() NULL)
  set.seed(7)
  fore <- .Random.seed
  expect_warning(n <- .ny_nyckel(), "slumpkälla")
  expect_match(n, "^[0-9a-f]{32}$")
  expect_identical(.Random.seed, fore)
  testthat::local_mocked_bindings(.ar_windows = function() FALSE, .slump_unix = function() NULL)
  expect_warning(k <- .ny_nyckel(), "slumpkälla")
  expect_match(k, "^[0-9a-f]{32}$")
})

test_that("utdata från OS-slumpen valideras", {
  expect_equal(.giltig_hex(strrep("AB", 16)), strrep("ab", 16))
  expect_equal(.giltig_hex(c(" ", paste0(strrep("0f", 20), "\r"))), strrep("0f", 16))
  expect_null(.giltig_hex(strrep("ab", 15)))
  expect_null(.giltig_hex("Cannot find powershell"))
  expect_null(.giltig_hex(character(0)))
  expect_null(.giltig_hex(NULL))
  expect_null(.giltig_hex(paste0(strrep("ab", 15), "zz")))
})

test_that("blandade Unicode-former mellan mapp och fil hittas, och stannar inom roten", {
  nfc <- function(x) stringi::stri_trans_nfc(x)
  nfd <- function(x) stringi::stri_trans_nfd(x)
  for (par in list(list(nfd, nfc), list(nfc, nfd))) {
    t <- testlage()
    mapp <- par[[1]]("Sjö ö")
    fil <- par[[2]]("Gädda å.css")
    dir.create(file.path(t$webbmapp, mapp))
    writeLines("a{}", file.path(t$webbmapp, mapp, fil))
    app <- skapa_app(t$lage)
    s <- app$call(gor_req(paste0("/", utils::URLencode(nfc("Sjö ö"), reserved = TRUE), "/",
                                 utils::URLencode(nfc("Gädda å.css"), reserved = TRUE)), kaka = kaka_ok))
    expect_equal(s$status, 200L)
    expect_equal(header(s, "Content-Type"), "text/css; charset=utf-8")
  }
  # samma i cachen
  t <- testlage()
  hash <- "0123456789abcdef"
  mapp <- file.path(t$cachemapp, "forhandsvisning", hash)
  dir.create(mapp, recursive = TRUE)
  writeBin(as.raw(1:5), file.path(mapp, "visning.tif"))
  expect_equal(skapa_app(t$lage)$call(gor_req(paste0("/forhandsvisning/", hash, "/visning.tif"),
                                              kaka = kaka_ok))$status, 200L)
})

test_that("en symlänk i webbmappen ut ur roten serveras inte", {
  skip_on_os("windows")
  t <- testlage()
  ute <- file.path(t$rot, "ute")
  dir.create(ute)
  writeLines("hemligt", file.path(ute, "h.js"))
  skip_if(!file.symlink(ute, file.path(t$webbmapp, "lank")), "symlänkar går inte att skapa")
  s <- skapa_app(t$lage)$call(gor_req("/lank/h.js", kaka = kaka_ok))
  expect_equal(s$status, 400L)
})

test_that(".slump_windows ger riktig slump från PowerShell", {
  skip_on_os(c("mac", "linux", "solaris"))
  h <- .slump_windows()
  expect_type(h, "character")
  expect_match(h, "^[0-9a-f]{32,}$")
  expect_false(identical(h, .slump_windows()))
})

test_that(".slump_unix ger riktig slump på unix", {
  skip_on_os("windows")
  skip_if(!file.exists("/dev/urandom"))
  expect_match(.slump_unix(), "^[0-9a-f]{32}$")
})
