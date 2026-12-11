# Tester för API:et. Rutterna anropas genom skapa_app(lage)$call(req) med låtsade anrop, utan server.
# Jobben körs i testprocessen: .starta_process kör kor_jobb() direkt ("direkt") eller inte alls
# ("aldrig", jobbet står då som pågående). Git går bara mot lokala bara repon.

TORSK <- "torsk-uppvaxt-vastkusten-2021"
GADDA <- "gadda-uppvaxt-2020"

api_miljo <- function(..., jobb = c("direkt", "aldrig"), env = parent.frame()) {
  skip_if(!nzchar(Sys.which("git")), "git saknas")
  jobb <- match.arg(jobb)
  m <- redigeringsmiljo(...)
  withr::defer(unlink(m$rot, recursive = TRUE, force = TRUE), envir = env)
  # Användarens riktiga inställningar och cache får aldrig röras, och Pages startas aldrig.
  testthat::local_mocked_bindings(
    .cachemapp = function() stop("användarens cache används"),
    .installningsfil = function() stop("användarens inställningar används"),
    .starta_pages = function(...) stop("Pages får inte startas i testerna"),
    .starta_process = if (jobb == "direkt") function(fil, dir) kor_jobb(fil) else function(fil, dir) invisible(NULL),
    .env = env)
  m
}

anropa <- function(m, metod, sokvag, kropp = NULL, query = "", typ = NULL) {
  req <- new.env()
  req$REQUEST_METHOD <- metod
  req$PATH_INFO <- sokvag
  req$QUERY_STRING <- query
  req$HTTP_HOST <- "127.0.0.1:5555"
  req$HTTP_COOKIE <- "fiskkartor=hemlig"
  if (!metod %in% c("GET", "HEAD")) req$HTTP_X_FISKKARTOR <- "1"
  bytes <- if (is.null(kropp)) {
    raw(0)
  } else if (is.raw(kropp)) {
    kropp
  } else {
    charToRaw(enc2utf8(as.character(jsonlite::toJSON(kropp, auto_unbox = TRUE, null = "null"))))
  }
  if (is.null(typ) && !is.null(kropp) && !is.raw(kropp)) typ <- "application/json"
  if (!is.null(typ)) {
    req$CONTENT_TYPE <- typ
    req$HTTP_CONTENT_TYPE <- typ
  }
  req$rook.input <- list(read = function(l = -1L) if (l < 0 || l >= length(bytes)) bytes else bytes[seq_len(l)],
                         rewind = function() invisible(0))
  svar <- skapa_app(m$lage)$call(req)
  typ_ut <- svar$headers[["Content-Type"]]
  if (!is.null(typ_ut) && grepl("json", typ_ut)) {
    svar$text <- rawToChar(svar$body)
    Encoding(svar$text) <- "UTF-8"
    svar$json <- jsonlite::fromJSON(svar$text, simplifyVector = FALSE)
  }
  svar
}

# Jobbet som ett svar `{ jobb }` pekar på.
jobbet <- function(m, svar) {
  expect_equal(svar$status, 200L)
  expect_type(svar$json$jobb, "character")
  anropa(m, "GET", paste0("/api/jobb/", svar$json$jobb))$json
}

per_id <- function(kartor) stats::setNames(kartor, vapply(kartor, function(k) k$rad$id, ""))

api_testbild <- function() {
  r <- terra::rast(nrows = 100, ncols = 200, xmin = 0, xmax = 200, ymin = 0, ymax = 100, nlyrs = 3)
  xy <- terra::xyFromCell(r, seq_len(terra::ncell(r)))
  i <- ((xy[, 1] - 100) / 70)^2 + ((100 - xy[, 2] - 50) / 30)^2 <= 1
  v <- matrix(255, nrow = terra::ncell(r), ncol = 3)
  v[i, ] <- 60
  terra::values(r) <- v
  f <- tempfile("bild", fileext = ".png")
  terra::writeRaster(r, f, datatype = "INT1U", filetype = "PNG")
  unlink(paste0(f, ".aux.xml"))
  b <- readBin(f, "raw", file.size(f))
  unlink(f)
  b
}

test_that("GET /api/kartor ger rader och status", {
  m <- api_miljo()
  s <- anropa(m, "GET", "/api/kartor")
  expect_equal(s$status, 200L)
  k <- per_id(s$json$kartor)
  expect_setequal(names(k), c(TORSK, GADDA))
  expect_setequal(names(k[[TORSK]]$rad), KATALOG_KOLUMNER)
  expect_equal(k[[TORSK]]$rad$visas, "ja")
  expect_equal(k[[TORSK]]$rad$ar, "2021")
  expect_null(k[[TORSK]]$rad$doi)
  expect_equal(k[[GADDA]]$rad$visas, "utkast")
  expect_equal(k[[GADDA]]$rad$fil_klassad, MILJO_GADDA)
  expect_type(k[[TORSK]]$fel, "list")
  # hashen fanns inte i cachen: kontrolleras, och jobbet hasha har startats
  expect_equal(k[[TORSK]]$status, "kontrolleras")
  expect_equal(k[[GADDA]]$status, "utkast")
  j <- anropa(m, "GET", paste0("/api/jobb/", s$json$jobb))$json
  expect_equal(j$typ, "hasha")
  expect_equal(j$tillstand, "klar")

  s2 <- anropa(m, "GET", "/api/kartor")
  expect_equal(per_id(s2$json$kartor)[[TORSK]]$status, "publicerad")
  expect_equal(per_id(s2$json$kartor)[[TORSK]]$version, 1L)
  expect_null(per_id(s2$json$kartor)[[GADDA]]$version)
  expect_match(s2$text, '"version":null', fixed = TRUE)
  expect_null(s2$json$jobb)

  e <- anropa(m, "GET", paste0("/api/kartor/", TORSK))
  expect_equal(e$status, 200L)
  expect_equal(e$json$status, "publicerad")
  expect_equal(e$json$publicerad$aktuellVersion, 1L)
  expect_equal(e$json$version, 1L)
  expect_type(e$json$publicerad$versioner, "list")
  g <- anropa(m, "GET", paste0("/api/kartor/", GADDA))
  expect_match(g$text, '"publicerad":null', fixed = TRUE)
  expect_equal(g$json$status, "utkast")
  expect_match(g$text, '"version":null', fixed = TRUE)
  expect_equal(anropa(m, "GET", "/api/kartor/finns-inte")$status, 404L)
})

test_that("hasha tappar inget när en fil inte går att läsa, och startas inte om för den", {
  m <- api_miljo()
  testthat::local_mocked_bindings(.sha256_fil = function(fil) {
    if (grepl("Torsk", fil)) stop("permission denied")
    digest::digest(file = fil, algo = "sha256")
  })
  s <- anropa(m, "GET", "/api/kartor")
  j <- anropa(m, "GET", paste0("/api/jobb/", s$json$jobb))$json
  expect_equal(j$tillstand, "klar")
  expect_equal(j$resultat$antal, 1L)
  expect_length(j$resultat$fel, 1)
  expect_match(j$resultat$fel[[1]], "permission denied", fixed = TRUE)
  cache <- jsonlite::read_json(file.path(m$cachemapp, "kallhash.json"))
  expect_length(cache, 1)
  # samma oläsbara fil startar inget nytt jobb
  expect_null(anropa(m, "GET", "/api/kartor")$json$jobb)
})

test_that("PUT /api/kartor sparar ett utkast", {
  m <- api_miljo()
  g <- anropa(m, "GET", paste0("/api/kartor/", GADDA))$json
  rad <- g$rad
  rad$titel <- "Gädda uppväxt, ostkusten"
  s <- anropa(m, "PUT", paste0("/api/kartor/", GADDA), list(rad = rad, grund = g$rad))
  expect_equal(s$status, 200L)
  expect_equal(s$json$rad$titel, "Gädda uppväxt, ostkusten")
  expect_equal(s$json$status, "utkast")
  expect_type(s$json$meddelanden, "list")
  expect_length(s$json$meddelanden, 0)
  df <- las_katalog(m$katalog)
  expect_equal(df$titel[df$id == GADDA], "Gädda uppväxt, ostkusten")
  expect_true(df$utkast[df$id == GADDA])
  expect_equal(df$titel[df$id == TORSK], "Torsk större än 20 cm, uppväxt, västkusten")

  # en ny rad
  ny <- rad
  ny$id <- "sill-vuxen-2022"
  ny$titel <- "Sill vuxen"
  s <- anropa(m, "PUT", "/api/kartor/sill-vuxen-2022", list(rad = ny, grund = NULL))
  expect_equal(s$status, 200L)
  expect_equal(s$json$rad$id, "sill-vuxen-2022")
  expect_true("sill-vuxen-2022" %in% las_katalog(m$katalog)$id)

  # adressens id måste stämma med raden, och visas måste gå att tolka
  expect_equal(anropa(m, "PUT", "/api/kartor/annat-id", list(rad = ny, grund = NULL))$status, 400L)
  trasig <- ny
  trasig$visas <- "kanske"
  s <- anropa(m, "PUT", "/api/kartor/sill-vuxen-2022", list(rad = trasig, grund = ny))
  expect_equal(s$status, 400L)
  expect_match(s$json$fel, "visas", fixed = TRUE)
})

test_that("409 när raden har ändrats i Excel", {
  m <- api_miljo()
  g <- anropa(m, "GET", paste0("/api/kartor/", GADDA))$json
  df <- las_katalog(m$katalog)
  df$titel[df$id == GADDA] <- "Ändrad i Excel"
  skriv_katalog(df, m$katalog)
  rad <- g$rad
  rad$livsstadium <- "Uppväxt"
  s <- anropa(m, "PUT", paste0("/api/kartor/", GADDA), list(rad = rad, grund = g$rad))
  expect_equal(s$status, 409L)
  expect_match(s$json$fel, "har ändrats i Excel", fixed = TRUE)
  expect_equal(las_katalog(m$katalog)$titel[2], "Ändrad i Excel")

  # ett nytt id som redan finns ger också 409
  ny <- g$rad
  ny$id <- TORSK
  s <- anropa(m, "PUT", paste0("/api/kartor/", TORSK), list(rad = ny, grund = NULL))
  expect_equal(s$status, 409L)
})

test_that("PUT /api/kartor visar varningen när katalog.csv inte kan skrivas", {
  m <- api_miljo()
  csv <- file.path(m$repo, "katalog", "katalog.csv")
  unlink(csv)
  dir.create(csv)
  g <- anropa(m, "GET", paste0("/api/kartor/", GADDA))$json
  rad <- g$rad
  rad$titel <- "Ny titel"
  expect_no_warning(s <- anropa(m, "PUT", paste0("/api/kartor/", GADDA), list(rad = rad, grund = g$rad)))
  expect_equal(s$status, 200L)
  expect_length(s$json$meddelanden, 1)
  expect_match(s$json$meddelanden[[1]], "katalog.csv", fixed = TRUE)
  expect_equal(las_katalog(m$katalog)$titel[2], "Ny titel")
})

test_that("POST /api/kontrollera ger svenska fel, och en lista med ett fel är en lista", {
  m <- api_miljo()
  g <- anropa(m, "GET", paste0("/api/kartor/", TORSK))$json
  rad <- g$rad
  rad$titel <- NULL
  s <- anropa(m, "POST", "/api/kontrollera", list(rad = rad))
  expect_equal(s$status, 200L)
  expect_match(s$text, '"fel":["', fixed = TRUE)
  expect_length(s$json$fel, 1)
  expect_match(s$json$fel[[1]], "titel saknas", fixed = TRUE)
  ok <- anropa(m, "POST", "/api/kontrollera", list(rad = g$rad))
  expect_match(ok$text, '"fel":[]', fixed = TRUE)
  rad <- g$rad
  rad$ar <- "tjugo"
  rad$fil_klassad <- "finns-inte.tif"
  fel <- unlist(anropa(m, "POST", "/api/kontrollera", list(rad = rad))$json$fel)
  expect_true(any(grepl("ar måste vara ett heltal", fel, fixed = TRUE)))
  expect_true(any(grepl("hittar inte filen", fel, fixed = TRUE)))
})

test_that("GET /api/filer visar bara tif under filrot och vägrar ..", {
  m <- api_miljo()
  writeLines("x", file.path(m$filrot, "anteckningar.txt"))
  writeLines("x", file.path(m$filrot, ".dold.tif"))
  s <- anropa(m, "GET", "/api/filer")
  expect_equal(s$status, 200L)
  expect_equal(unlist(s$json$mappar), "NMK Trål")
  expect_equal(vapply(s$json$filer, function(f) f$namn, ""), MILJO_TORSK)
  expect_equal(s$json$filer[[1]]$bytes, file.size(file.path(m$filrot, MILJO_TORSK)))

  for (q in c("?mapp=NMK%20Tr%C3%A5l", "?mapp=NMK+Tr%C3%A5l", "?mapp=NMK%20Tra%CC%8Al")) {
    s <- anropa(m, "GET", "/api/filer", query = q)
    expect_equal(s$status, 200L)
    expect_match(s$text, '"mappar":[]', fixed = TRUE)
    expect_equal(s$json$filer[[1]]$namn, "Gädda uppväxt.tif")
    expect_true(stringi::stri_trans_nfc(s$json$filer[[1]]$namn) == s$json$filer[[1]]$namn)
  }
  for (q in c("?mapp=../", "?mapp=..%2F", "?mapp=%2Fetc", "?mapp=NMK%20Tr%C3%A5l%2F..%2F..")) {
    expect_equal(anropa(m, "GET", "/api/filer", query = q)$status, 400L)
  }
  expect_equal(anropa(m, "GET", "/api/filer", query = "?mapp=finns-inte")$status, 404L)

  # den listade filen går att välja
  f <- anropa(m, "POST", "/api/filfakta", list(fil = paste0("NMK Trål/", s$json$filer[[1]]$namn)))
  j <- jobbet(m, f)
  expect_equal(j$tillstand, "klar")
  expect_equal(unlist(j$resultat$varden), c(5, 10))
  expect_equal(vapply(j$resultat$kontroll, function(k) k$typ, ""), c("ok", "ok", "ok"))
})

test_that("vid start: kanSkicka FALSE ger meddelandet om skrivrätt", {
  m <- api_miljo()
  nekad <- .tolka_push(c("remote: Permission to SLU-marten/fiskkartor.git denied to redisland11.",
                         "fatal: unable to access 'https://github.com/SLU-marten/fiskkartor.git/': The requested URL returned error: 403"),
                       FALSE)
  testthat::local_mocked_bindings(git_lage = function(repo) list(kan_pusha = nekad),
                                  hamta_main = function(repo) "Kunde inte nå GitHub, så main hämtades inte:\nx")
  .vid_start(m$lage)
  l <- anropa(m, "GET", "/api/lage")$json
  expect_false(l$kanSkicka)
  expect_equal(l$inloggning, "nekad")
  medd <- unlist(l$meddelanden)
  expect_true(any(startsWith(medd, "Git är inloggat på GitHub som redisland11, som inte får skicka")))
  expect_true(any(startsWith(medd, "Kunde inte nå GitHub")))
  expect_equal(l$installningar$filrot, m$filrot)

  # okänt (inget nätverk): verktyget kan försöka skicka, och säger inget om skrivrätt
  testthat::local_mocked_bindings(git_lage = function(repo) list(kan_pusha = NA), hamta_main = function(repo) "")
  .vid_start(m$lage)
  l <- anropa(m, "GET", "/api/lage")$json
  expect_true(l$kanSkicka)
  expect_length(l$meddelanden, 0)

  # inte inloggad: säg hur man loggar in
  testthat::local_mocked_bindings(
    git_lage = function(repo) list(kan_pusha = .tolka_push("fatal: could not read Username for 'https://github.com': terminal prompts disabled", FALSE)))
  .vid_start(m$lage)
  l <- anropa(m, "GET", "/api/lage")$json
  expect_true(l$kanSkicka)
  expect_equal(l$inloggning, "saknas")
  expect_equal(unlist(l$meddelanden), .MEDDELANDE_INTE_INLOGGAD)
  # Efter en lyckad inloggning försvinner meddelandet (och bara det).
  testthat::local_mocked_bindings(git_lage = function(repo) list(kan_pusha = TRUE))
  l <- anropa(m, "POST", "/api/kontrollera-github")$json
  expect_true(l$kanSkicka)
  expect_null(l$inloggning)
  expect_length(l$meddelanden, 0)
})

test_that("ett anrop som inte är ett JSON-objekt ger 400", {
  m <- api_miljo()
  expect_equal(anropa(m, "POST", "/api/kontrollera", charToRaw("{inte json"), typ = "application/json")$status, 400L)
  expect_equal(anropa(m, "POST", "/api/kontrollera", charToRaw('"text"'), typ = "application/json")$status, 400L)
  expect_equal(anropa(m, "POST", "/api/kontrollera", list(rad = "text"))$status, 400L)
})

test_that("ett saknat dataträd startar hamta_data, också när mappen bara har grundfilerna", {
  m <- api_miljo()
  anrop <- list()
  testthat::local_mocked_bindings(
    git_lage = function(repo) list(kan_pusha = TRUE),
    hamta_main = function(repo) "",
    hamta_data = function(remote, mapp, gren = "data") {
      anrop[[length(anrop) + 1]] <<- list(remote = remote, mapp = mapp,
                                          innehall = list.files(mapp, all.files = TRUE, no.. = TRUE))
      dir.create(mapp, showWarnings = FALSE)
      invisible(mapp)
    })
  ny <- file.path(m$rot, "nytt-data")
  spara_installningar(m$repo, m$filrot, ny, fil = m$installningsfil)
  .vid_start(m$lage)
  expect_length(anrop, 1)
  expect_equal(anrop[[1]]$mapp, ny)
  expect_equal(anrop[[1]]$remote, m$bar)

  # bara grundfilerna: räknas som tom, och grundfilerna tas bort före hämtningen
  writeLines("abc", file.path(ny, ".fiskkartor-grund"))
  writeLines("{}", file.path(ny, ".fiskkartor-grund.json"))
  .vid_start(m$lage)
  expect_length(anrop, 2)
  expect_length(anrop[[2]]$innehall, 0)

  # en mapp med innehåll hämtas inte
  writeLines("x", file.path(ny, "katalog.json"))
  .vid_start(m$lage)
  expect_length(anrop, 2)
})

test_that("Lage visar jobbet som hämtar dataträdet medan det pågår", {
  m <- api_miljo(jobb = "aldrig")
  testthat::local_mocked_bindings(git_lage = function(repo) list(kan_pusha = TRUE), hamta_main = function(repo) "")
  unlink(m$data, recursive = TRUE)
  .vid_start(m$lage)
  l <- anropa(m, "GET", "/api/lage")$json
  expect_type(l$jobb, "character")
  arg <- jsonlite::read_json(file.path(m$cachemapp, "jobb", l$jobb, "arg.json"))
  expect_equal(arg$typ, "hamta_data")
  expect_equal(arg$arg$mapp, m$data)
})

test_that("Lage utan inställningar", {
  rot <- withr::local_tempdir()
  lage <- .skapa_lage(5555L, "hemlig", file.path(rot, "inst.json"), file.path(rot, "cache"), rot)
  l <- anropa(list(lage = lage), "GET", "/api/lage")
  expect_equal(l$status, 200L)
  expect_match(l$text, '"installningar":null', fixed = TRUE)
  expect_match(l$text, '"meddelanden":[]', fixed = TRUE)
  expect_false(l$json$kanSkicka)
  expect_equal(l$json$ejSkickade, 0L)
  expect_null(l$json$jobb)
  expect_equal(anropa(list(lage = lage), "GET", "/api/kartor")$status, 400L)
})

test_that("PUT /api/installningar sparar och ger Lage", {
  m <- api_miljo()
  testthat::local_mocked_bindings(git_lage = function(repo) list(kan_pusha = TRUE), hamta_main = function(repo) "")
  unlink(m$installningsfil)
  s <- anropa(m, "PUT", "/api/installningar", list(repo = m$repo, filrot = m$filrot, data = m$data))
  expect_equal(s$status, 200L)
  expect_equal(s$json$installningar$repo, m$repo)
  expect_true(s$json$kanSkicka)
  expect_equal(las_installningar(m$installningsfil)$data, m$data)
  s <- anropa(m, "PUT", "/api/installningar", list(repo = m$rot, filrot = m$filrot, data = m$data))
  expect_equal(s$status, 400L)
  expect_match(s$json$fel, "katalog/katalog.xlsx", fixed = TRUE)
  # Dataträdet är obligatoriskt och får inte ligga i repot.
  s <- anropa(m, "PUT", "/api/installningar", list(repo = m$repo, filrot = m$filrot, data = ""))
  expect_equal(s$status, 400L)
  expect_equal(s$json$fel, "Ange en mapp för dataträdet.")
  s <- anropa(m, "PUT", "/api/installningar", list(repo = m$repo, filrot = m$filrot, data = file.path(m$repo, "_data")))
  expect_equal(s$status, 400L)
  expect_equal(s$json$fel, paste("Dataträdet får inte ligga i repot. Välj en mapp utanför repot, till exempel bredvid",
                                 "det. Verktyget hämtar dataträdet dit."))
  expect_equal(las_installningar(m$installningsfil)$data, m$data)
})

test_that("vid start säger verktyget till när dataträdet i inställningarna ligger i repot, och hämtar inget dit", {
  m <- api_miljo(jobb = "aldrig")
  testthat::local_mocked_bindings(git_lage = function(repo) list(kan_pusha = TRUE), hamta_main = function(repo) "")
  i_repot <- file.path(m$repo, "_data")
  jsonlite::write_json(list(repo = m$repo, filrot = m$filrot, data = i_repot), m$installningsfil, auto_unbox = TRUE)
  .vid_start(m$lage)
  l <- anropa(m, "GET", "/api/lage")$json
  expect_true(paste("Dataträdet får inte ligga i repot. Välj en mapp utanför repot, till exempel bredvid det.",
                    "Verktyget hämtar dataträdet dit.") %in% unlist(l$meddelanden))
  expect_null(l$jobb)
  expect_false(dir.exists(i_repot))
})

test_that("filfakta för en bra fil, en fil utan värden och en fil med fel koordinatsystem", {
  m <- api_miljo()
  .miljo_raster(file.path(m$filrot, "tom.tif"), NA)
  .miljo_raster(file.path(m$filrot, "utm.tif"), c(5, 10), crs = "EPSG:32633")
  typer <- function(fil) {
    j <- jobbet(m, anropa(m, "POST", "/api/filfakta", list(fil = fil)))
    expect_equal(j$tillstand, "klar")
    vapply(j$resultat$kontroll, function(k) k$typ, "")
  }
  expect_equal(typer(MILJO_TORSK), c("ok", "ok", "ok"))
  expect_true("fel" %in% typer("tom.tif"))
  expect_equal(typer("utm.tif"), c("fel", "ok", "ok"))
  expect_equal(typer("finns-inte.tif"), "fel")
  expect_equal(anropa(m, "POST", "/api/filfakta", list(fil = "../x.tif"))$status, 400L)
  id <- anropa(m, "POST", "/api/filfakta", list(fil = MILJO_TORSK))$json$jobb
  j <- anropa(m, "GET", paste0("/api/jobb/", id))
  expect_match(j$text, '"kontroll":[{', fixed = TRUE)
  expect_match(j$text, '"varden":[5,10]', fixed = TRUE)
  expect_equal(j$json$resultat$bytes, file.size(file.path(m$filrot, MILJO_TORSK)))
})

test_that("forhandsvisning ger en COG som serveras med Range", {
  m <- api_miljo()
  s <- anropa(m, "POST", "/api/forhandsvisning",
              list(fil = MILJO_GADDA, roll = "klassad", klasser = NULL, ofargadeKlasser = NULL, skalaKalla = NULL))
  j <- jobbet(m, s)
  expect_equal(j$tillstand, "klar")
  r <- j$resultat
  expect_match(r$url, "^/forhandsvisning/[0-9a-f]{16}/$")
  expect_equal(r$hash, sub("^/forhandsvisning/([0-9a-f]{16})/$", "\\1", r$url))
  expect_equal(r$fil, "visning.tif")
  expect_equal(r$epsg, 3006L)
  cog <- file.path(m$cachemapp, "forhandsvisning", r$hash, "visning.tif")
  req <- anropa(m, "GET", paste0(r$url, r$fil))
  expect_equal(req$status, 200L)
  svar <- local({
    req <- new.env()
    req$REQUEST_METHOD <- "GET"
    req$PATH_INFO <- paste0(r$url, r$fil)
    req$HTTP_HOST <- "127.0.0.1:5555"
    req$HTTP_COOKIE <- "fiskkartor=hemlig"
    req$HTTP_RANGE <- "bytes=0-15"
    skapa_app(m$lage)$call(req)
  })
  expect_equal(svar$status, 206L)
  expect_identical(svar$body, readBin(cog, "raw", 16))
  # fel roll och felaktiga klasser ger 400 direkt
  expect_equal(anropa(m, "POST", "/api/forhandsvisning", list(fil = MILJO_TORSK, roll = "annan"))$status, 400L)
  expect_equal(anropa(m, "POST", "/api/forhandsvisning",
                      list(fil = MILJO_TORSK, roll = "klassad", klasser = "fem=5"))$status, 400L)
  expect_equal(anropa(m, "POST", "/api/forhandsvisning",
                      list(fil = MILJO_TORSK, roll = "kontinuerlig", skalaKalla = 7))$status, 400L)
  expect_equal(anropa(m, "POST", "/api/forhandsvisning", list(fil = "finns-inte.tif", roll = "klassad"))$status,
               404L)
})

test_that("forhandsvisning av en fil med värdet 0 och klasserna 0, 5 och 10, och utan klasser", {
  m <- api_miljo()
  .miljo_raster(file.path(m$filrot, "pbs.tif"), c(0, 5, 10))
  forhand <- function(...) jobbet(m, anropa(m, "POST", "/api/forhandsvisning", list(fil = "pbs.tif", ...)))
  j <- forhand(roll = "klassad", klasser = "0=Inte viktigt;5=Viktigt;10=Mycket viktigt", ofargadeKlasser = "0")
  expect_equal(j$tillstand, "klar")
  # utan klasser används filens värden
  utan <- forhand(roll = "klassad")
  expect_equal(utan$tillstand, "klar")
  expect_false(identical(utan$resultat$hash, j$resultat$hash))
  # med standardklasserna (5 och 10) stoppar värdet 0
  standard <- forhand(roll = "klassad", klasser = "5=Viktigt;10=Mycket viktigt")
  expect_equal(standard$tillstand, "fel")
  expect_match(standard$meddelande, "värdet 0", fixed = TRUE)
})

test_that("klassad och kontinuerlig förhandsvisning av samma fil får olika nycklar", {
  m <- api_miljo()
  k <- jobbet(m, anropa(m, "POST", "/api/forhandsvisning", list(fil = MILJO_TORSK, roll = "klassad")))
  r <- jobbet(m, anropa(m, "POST", "/api/forhandsvisning", list(fil = MILJO_TORSK, roll = "kontinuerlig",
                                                                skalaKalla = "1000")))
  expect_equal(k$tillstand, "klar")
  expect_equal(r$tillstand, "klar")
  expect_false(identical(k$resultat$hash, r$resultat$hash))
  expect_equal(r$resultat$fil, "radata.tif")
  expect_true(file.exists(file.path(m$cachemapp, "forhandsvisning", r$resultat$hash, "radata.tif")))
})

test_that("uppladdningar får rätt ändelse", {
  ladda <- function(bytes, typ = "application/octet-stream") {
    req <- new.env()
    req$CONTENT_TYPE <- typ
    req$rook.input <- list(read = function(l = -1L) if (l < 0 || l >= length(bytes)) bytes else bytes[seq_len(l)])
    req
  }
  png <- api_testbild()
  f <- .spara_uppladdning(ladda(png), c("png", "jpg"))
  expect_match(f, "\\.png$")
  expect_identical(readBin(f, "raw", length(png) + 1), png)
  unlink(f)
  x <- withr::local_tempfile(fileext = ".xlsx")
  writexl::write_xlsx(data.frame(fil_klassad = "a.tif"), x)
  f <- .spara_uppladdning(ladda(readBin(x, "raw", file.size(x))), "xlsx")
  expect_match(f, "\\.xlsx$")
  unlink(f)
  f <- .spara_uppladdning(ladda(as.raw(c(0xff, 0xd8, 0xff, 0xe0, 1, 2))), c("png", "jpg"))
  expect_match(f, "\\.jpg$")
  unlink(f)
  f <- .spara_uppladdning(ladda(as.raw(c(1, 2, 3)), "image/png"), c("png", "jpg"))
  expect_match(f, "\\.png$")
  unlink(f)
  e <- tryCatch(.spara_uppladdning(ladda(charToRaw("hej")), c("png", "jpg")), fiskkartor_http = function(e) e)
  expect_equal(e$status, 400L)
  e <- tryCatch(.spara_uppladdning(ladda(png), "xlsx"), fiskkartor_http = function(e) e)
  expect_equal(e$status, 400L)
  e <- tryCatch(.spara_uppladdning(ladda(c(png, raw(20 * 2^20))), c("png", "jpg")), fiskkartor_http = function(e) e)
  expect_equal(e$status, 400L)
  expect_match(conditionMessage(e), "20 MB", fixed = TRUE)
})

test_that("POST /api/excel läser en tabell med fil_klassad", {
  m <- api_miljo()
  x <- withr::local_tempfile(fileext = ".xlsx")
  writexl::write_xlsx(list(Blad1 = data.frame(fil_klassad = c("a/Gädda.tif", "b.tif"), titel = c("A", NA),
                                              art = "Torsk", okand = "x", ar = c("2020", "x"))), x)
  fore <- list.files(tempdir(), pattern = "^uppladdning")
  s <- anropa(m, "POST", "/api/excel", readBin(x, "raw", file.size(x)), typ = "application/octet-stream")
  expect_equal(s$status, 200L)
  expect_length(s$json$rader, 2)
  expect_setequal(names(s$json$rader[[1]]), KATALOG_KOLUMNER)
  expect_equal(s$json$rader[[1]]$fil_klassad, "a/Gädda.tif")
  expect_equal(s$json$rader[[1]]$ar, "2020")
  expect_equal(s$json$rader[[2]]$ar, "x")
  expect_null(s$json$rader[[2]]$titel)
  expect_equal(s$json$rader[[2]]$art, "Torsk")
  # den uppladdade filen finns inte kvar
  expect_setequal(list.files(tempdir(), pattern = "^uppladdning"), fore)

  writexl::write_xlsx(data.frame(titel = "A"), x)
  s <- anropa(m, "POST", "/api/excel", readBin(x, "raw", file.size(x)), typ = "application/octet-stream")
  expect_equal(s$status, 400L)
  expect_match(s$json$fel, "fil_klassad", fixed = TRUE)
  expect_equal(anropa(m, "POST", "/api/excel", charToRaw("inte excel"))$status, 400L)
})

test_that("POST /api/dolj döljer och publicerar", {
  m <- api_miljo()
  anropa(m, "GET", "/api/kartor")  # hashar källfilerna
  s <- anropa(m, "POST", "/api/dolj", list(ids = I(TORSK)))
  expect_equal(s$status, 200L)
  expect_length(s$json$kartor, 1)
  expect_equal(s$json$kartor[[1]]$rad$visas, "nej")
  expect_equal(s$json$kartor[[1]]$status, "inte_skickad")
  expect_equal(s$json$kartor[[1]]$version, 1L)  # att dölja ger ingen ny version
  expect_type(s$json$meddelanden, "list")
  kartor <- jsonlite::read_json(file.path(m$data, "katalog", "katalog.json"))$kartor
  torsk <- Filter(function(k) k$id == TORSK, kartor)[[1]]
  expect_false(torsk$visas)
  expect_false(las_katalog(m$katalog)$visas[1])
  expect_equal(anropa(m, "POST", "/api/dolj", list(ids = I("finns-inte")))$status, 404L)
  expect_equal(anropa(m, "POST", "/api/dolj", list(ids = list()))$status, 400L)
})

test_that("POST /api/dolj: en rad som aldrig publicerats och saknar filer blir dold", {
  m <- api_miljo()
  rad <- anropa(m, "GET", paste0("/api/kartor/", GADDA))$json$rad
  rad$id <- "utan-fil"
  rad$fil_klassad <- NULL
  rad$visas <- "ja"
  expect_equal(anropa(m, "PUT", "/api/kartor/utan-fil", list(rad = rad, grund = NULL))$status, 200L)
  s <- anropa(m, "POST", "/api/dolj", list(ids = I("utan-fil")))
  expect_equal(s$status, 200L)
  expect_equal(s$json$kartor[[1]]$status, "dold")
  expect_match(s$text, '"version":null', fixed = TRUE)
  k <- per_id(anropa(m, "GET", "/api/kartor")$json$kartor)
  expect_equal(k[["utan-fil"]]$status, "dold")
  ids <- vapply(jsonlite::read_json(file.path(m$data, "katalog", "katalog.json"))$kartor, function(k) k$id, "")
  expect_false("utan-fil" %in% ids)
})

test_that("POST /api/ta-bort tar bort rader som aldrig publicerats, men inte publicerade", {
  m <- api_miljo()
  rad <- anropa(m, "GET", paste0("/api/kartor/", GADDA))$json$rad
  rad$id <- "utkast-bort"
  rad$visas <- "utkast"
  expect_equal(anropa(m, "PUT", "/api/kartor/utkast-bort", list(rad = rad, grund = NULL))$status, 200L)
  fore <- las_katalog(m$katalog)
  expect_true("utkast-bort" %in% fore$id)

  s <- anropa(m, "POST", "/api/ta-bort", list(ids = I(c("utkast-bort", TORSK))))
  expect_equal(s$status, 409L)
  expect_match(s$json$fel, "Kartan torsk-uppvaxt-vastkusten-2021 är publicerad", fixed = TRUE)
  expect_true("utkast-bort" %in% las_katalog(m$katalog)$id)

  s <- anropa(m, "POST", "/api/ta-bort", list(ids = I("utkast-bort")))
  expect_equal(s$status, 200L)
  expect_equal(s$json$borttagna, list("utkast-bort"))
  efter <- las_katalog(m$katalog)
  expect_false("utkast-bort" %in% efter$id)
  expect_equal(efter$id, setdiff(fore$id, "utkast-bort"))
  expect_false(any(grepl("utkast-bort", readLines(file.path(dirname(m$katalog), "katalog.csv"), encoding = "UTF-8"))))
  ids <- vapply(anropa(m, "GET", "/api/kartor")$json$kartor, function(k) k$rad$id, "")
  expect_false("utkast-bort" %in% ids)

  expect_equal(anropa(m, "POST", "/api/ta-bort", list(ids = I("finns-inte")))$status, 404L)
  expect_equal(anropa(m, "POST", "/api/ta-bort", list(ids = list()))$status, 400L)
})

test_that("JSON-nycklarna följer typerna: POST /api/forslag ger artKand och omrade", {
  m <- api_miljo()
  .miljo_raster(file.path(m$filrot, "rst", "Torsk_vuxen_vastkusten_2019.tif"), c(5, 10))
  .miljo_raster(file.path(m$filrot, "data", "rst", "Torsk_vuxen_vastkusten_2019.tif"), c(0.2, 0.8),
                typ = "FLT4S", nodata = NaN)
  s <- anropa(m, "POST", "/api/forslag", list(filer = I("rst/Torsk_vuxen_vastkusten_2019.tif")))
  expect_equal(s$status, 200L)
  f <- s$json$forslag[[1]]
  expect_setequal(names(f), c("fil", "titel", "id", "art", "artKand", "livsstadium", "omrade", "ar",
                              "kontinuerlig"))
  expect_false(grepl("art_kand", s$text, fixed = TRUE))
  expect_equal(f$fil, "rst/Torsk_vuxen_vastkusten_2019.tif")
  expect_equal(f$art, "Torsk")
  expect_true(f$artKand)
  expect_equal(f$livsstadium, "Vuxen")
  expect_equal(f$omrade, "västkusten")
  expect_equal(f$ar, 2019L)
  expect_equal(f$id, "torsk-vuxen-vastkusten-2019")
  expect_match(s$text, '"kontinuerlig":["data/rst/Torsk_vuxen_vastkusten_2019.tif"]', fixed = TRUE)

  s <- anropa(m, "POST", "/api/forslag", list(filer = I("Okand.tif")))
  f <- s$json$forslag[[1]]
  expect_false(f$artKand)
  expect_null(f$omrade)
  expect_null(f$ar)
  expect_match(s$text, '"omrade":null', fixed = TRUE)
  expect_match(s$text, '"kontinuerlig":[]', fixed = TRUE)
})

test_that("POST /api/flera/sammanfatta, /api/flera/forhandsvisa och /api/flera/spara", {
  m <- api_miljo()
  s <- anropa(m, "POST", "/api/flera/sammanfatta", list(ids = c(TORSK, GADDA)))
  expect_equal(s$status, 200L)
  expect_equal(s$json$falt$projekt, list(list(varde = "NMK Ryssja", antal = 2L)))
  expect_false(any(c("id", "titel", "fil_klassad", "fil_kontinuerlig") %in% names(s$json$falt)))
  expect_match(s$text, '"doi":[{"varde":null,"antal":2}]', fixed = TRUE)

  andr <- list(projekt = "NMK Trål", kalla = NULL, doi = "")
  s <- anropa(m, "POST", "/api/flera/forhandsvisa", list(ids = c(TORSK, GADDA), andringar = andr))
  expect_equal(s$status, 200L)
  expect_length(s$json$andringar, 2)
  expect_equal(s$json$andringar[[1]], list(id = TORSK, falt = "projekt", fore = "NMK Ryssja", efter = "NMK Trål"))
  expect_equal(las_katalog(m$katalog)$projekt, c("NMK Ryssja", "NMK Ryssja"))
  ett <- anropa(m, "POST", "/api/flera/forhandsvisa", list(ids = I(GADDA), andringar = andr))
  expect_match(ett$text, '"andringar":[{', fixed = TRUE)

  s <- anropa(m, "POST", "/api/flera/spara", list(ids = c(TORSK, GADDA), andringar = andr))
  expect_equal(s$status, 200L)
  expect_length(s$json$andringar, 2)
  expect_type(s$json$meddelanden, "list")
  expect_equal(las_katalog(m$katalog)$projekt, c("NMK Trål", "NMK Trål"))
  # inget kvar att ändra
  s <- anropa(m, "POST", "/api/flera/spara", list(ids = c(TORSK, GADDA), andringar = andr))
  expect_match(s$text, '"andringar":[]', fixed = TRUE)

  s <- anropa(m, "POST", "/api/flera/forhandsvisa", list(ids = I(TORSK), andringar = list(titel = "x")))
  expect_equal(s$status, 400L)
  expect_match(s$json$fel, "en karta i taget", fixed = TRUE)
})

test_that("POST /api/flera lämnar utkast som utkast och säger det", {
  m <- api_miljo()
  df <- las_katalog(m$katalog)
  df$visas[df$id == GADDA] <- NA
  df$utkast[df$id == GADDA] <- TRUE
  skriv_katalog(df, m$katalog)
  andr <- list(visas = "nej")
  s <- anropa(m, "POST", "/api/flera/forhandsvisa", list(ids = c(TORSK, GADDA), andringar = andr))
  expect_equal(s$status, 200L)
  expect_equal(vapply(s$json$andringar, `[[`, "", "id"), TORSK)
  expect_match(s$json$meddelanden[[1]], "är ett utkast, så Visas ändras inte", fixed = TRUE)

  s <- anropa(m, "POST", "/api/flera/spara", list(ids = c(TORSK, GADDA), andringar = andr))
  expect_equal(s$status, 200L)
  expect_true(any(grepl("är ett utkast", unlist(s$json$meddelanden), fixed = TRUE)))
  efter <- las_katalog(m$katalog)
  expect_identical(efter$utkast[efter$id == GADDA], TRUE)
  expect_identical(efter$visas[efter$id == TORSK], FALSE)

  s <- anropa(m, "POST", "/api/flera/forhandsvisa", list(ids = c(TORSK, GADDA), andringar = list(visas = "utkast")))
  expect_equal(s$status, 400L)
  expect_match(s$json$fel, "ja eller nej", fixed = TRUE)
})

test_that("POST /api/publicera publicerar, och ger 409 medan ett andrande jobb pågår", {
  m <- api_miljo()
  g <- anropa(m, "GET", paste0("/api/kartor/", GADDA))$json
  rad <- g$rad
  rad$visas <- "ja"
  anropa(m, "PUT", paste0("/api/kartor/", GADDA), list(rad = rad, grund = g$rad))
  j <- jobbet(m, anropa(m, "POST", "/api/publicera", list(ids = I(GADDA))))
  expect_equal(j$tillstand, "klar")
  expect_equal(j$resultat, list(list(id = GADDA, status = "publicerad", meddelande = "")))
  ids <- vapply(jsonlite::read_json(file.path(m$data, "katalog", "katalog.json"))$kartor, function(k) k$id, "")
  expect_true(GADDA %in% ids)

  m2 <- api_miljo(jobb = "aldrig")
  s1 <- anropa(m2, "POST", "/api/publicera", list(ids = I(TORSK)))
  expect_equal(s1$status, 200L)
  s2 <- anropa(m2, "POST", "/api/publicera", list(ids = I(TORSK)))
  expect_equal(s2$status, 409L)
  expect_match(s2$json$fel, "Ett jobb pågår redan", fixed = TRUE)
  expect_equal(anropa(m2, "POST", "/api/skicka")$status, 409L)
  expect_equal(anropa(m2, "POST", "/api/dolj", list(ids = I(TORSK)))$status, 409L)
  expect_equal(anropa(m2, "GET", "/api/lage")$json$jobb, s1$json$jobb)
  arg <- jsonlite::read_json(file.path(m2$cachemapp, "jobb", s1$json$jobb, "arg.json"))
  expect_equal(arg$arg$ids, list(TORSK))
})

test_that("jobb-id kontrolleras före filsystemet, och avbryt", {
  m <- api_miljo(jobb = "aldrig")
  for (id in c("abc", "20261126-120000-ABCDEF", "20261126-120000-abcdef")) {
    expect_equal(anropa(m, "GET", paste0("/api/jobb/", id))$status, 404L)
    expect_equal(anropa(m, "POST", paste0("/api/jobb/", id, "/avbryt"))$status, 404L)
  }
  expect_equal(anropa(m, "GET", "/api/jobb/..%2F..%2Finstallningar.json")$status, 404L)
  testthat::local_mocked_bindings(.avbrytfrist = function() 0.1)
  id <- anropa(m, "POST", "/api/publicera", list(ids = I(TORSK)))$json$jobb
  s <- anropa(m, "POST", paste0("/api/jobb/", id, "/avbryt"))
  expect_equal(s$status, 200L)
  expect_equal(s$json$tillstand, "avbrutet")
  expect_equal(s$json$id, id)
})

test_that("de publicerade kartfilerna serveras från dataträdet under /data/, med Range och bara de filerna", {
  m <- api_miljo()
  post <- Filter(function(k) identical(k$id, TORSK), jsonlite::read_json(file.path(m$data, "katalog", "katalog.json"))$kartor)[[1]]
  fil <- post$versioner[[1]]$klassad$fil
  expect_match(fil, "^kartor/.+/v1/visning\\.tif$")
  s <- anropa(m, "GET", paste0("/data/", fil))
  expect_equal(s$status, 200L)
  expect_identical(s$body, readBin(file.path(m$data, fil), "raw", file.size(file.path(m$data, fil))))
  svar <- local({
    req <- new.env()
    req$REQUEST_METHOD <- "GET"
    req$PATH_INFO <- paste0("/data/", fil)
    req$HTTP_HOST <- "127.0.0.1:5555"
    req$HTTP_COOKIE <- "fiskkartor=hemlig"
    req$HTTP_RANGE <- "bytes=0-15"
    skapa_app(m$lage)$call(req)
  })
  expect_equal(svar$status, 206L)
  expect_identical(svar$body, readBin(file.path(m$data, fil), "raw", 16))
  # Bara kartornas COG:ar, inom dataträdet, och bara med kakan.
  expect_equal(anropa(m, "GET", "/data/katalog/katalog.json")$status, 404L)
  expect_equal(anropa(m, "GET", paste0("/data/", dirname(fil), "/metadata.json"))$status, 404L)
  expect_equal(anropa(m, "GET", paste0("/data/", sub("v1/", "v1/../v1/", fil)))$status, 404L)
  expect_equal(anropa(m, "GET", paste0("/data/", sub("v1", "v9", fil)))$status, 404L)
  utan <- local({
    req <- new.env()
    req$REQUEST_METHOD <- "GET"
    req$PATH_INFO <- paste0("/data/", fil)
    req$HTTP_HOST <- "127.0.0.1:5555"
    skapa_app(m$lage)$call(req)
  })
  expect_equal(utan$status, 403L)
  expect_match(utan$headers[["Content-Type"]], "json")
})

test_that("GET /api/kallfiler räknar de äldre kartornas källfiler under filrot", {
  m <- api_miljo()
  s <- anropa(m, "GET", "/api/kallfiler")
  expect_equal(s$status, 200L)
  expect_equal(s$json, list(antal = 2L, hittas = 2L, mapp = ""))
  jsonlite::write_json(list(repo = m$repo, filrot = "", data = m$data), m$installningsfil, auto_unbox = TRUE)
  expect_equal(anropa(m, "GET", "/api/kallfiler")$json, list(antal = 2L, hittas = 0L, mapp = ""))
})

test_that("källfilernas gemensamma mapp, och en vald mapp inuti den blir mappen ovanför", {
  rel <- c("Data not in app/data/data/rst/PBS/Abborre.tif", "Data not in app/data/rst/NMK Trål/r/Gädda.tif",
           "Data not in app/data/data/rst/NMK Trål/Torsk.tif")
  expect_equal(.gemensamma_mappar(rel), c("Data not in app", "data"))
  expect_equal(.gemensamma_mappar(c(rel, "annan/x.tif")), character(0))
  expect_equal(.gemensamma_mappar("x.tif"), character(0))
  expect_equal(.gemensamma_mappar(character(0)), character(0))
  df <- data.frame(fil_klassad = c(rel[1], "C:\\Kartor\\a.tif", NA, "../ut.tif"),
                   fil_kontinuerlig = c(rel[2], NA, NA, NA), stringsAsFactors = FALSE)
  expect_equal(.relativa_kallfiler(df), rel[1:2])

  rot <- withr::local_tempdir()
  vk <- file.path(normalizePath(rot, winslash = "/"), "Vindkraft lst")
  dir.create(file.path(vk, "Data not in app", "data", "rst"), recursive = TRUE)
  gem <- c("Data not in app", "data")
  expect_equal(.filrot_for_kallfiler(vk, gem), vk)
  expect_equal(.filrot_for_kallfiler(file.path(vk, "Data not in app"), gem), vk)
  expect_equal(.filrot_for_kallfiler(paste0(file.path(vk, "Data not in app", "data"), "/"), gem), vk)
  expect_equal(.filrot_for_kallfiler(file.path(vk, "Data not in app", "data", "rst"), gem),
               file.path(vk, "Data not in app", "data", "rst"))
  expect_equal(.filrot_for_kallfiler(file.path(vk, "Data not in app"), character(0)), file.path(vk, "Data not in app"))
  expect_equal(.filrot_for_kallfiler("", gem), "")
})

test_that("GET /api/lage när filrot saknas", {
  m <- api_miljo()
  borta <- file.path(m$rot, "disken-saknas")
  jsonlite::write_json(list(repo = m$repo, filrot = borta, data = m$data), m$installningsfil, auto_unbox = TRUE)
  l <- anropa(m, "GET", "/api/lage")
  expect_equal(l$status, 200L)
  expect_true(sprintf("Den gemensamma disken (%s) går inte att nå.", borta) %in% unlist(l$json$meddelanden))
  s <- anropa(m, "GET", "/api/kartor")
  expect_equal(s$status, 200L)
  k <- per_id(s$json$kartor)
  # Den publicerade kartan behöver inte sitt original: webbplatsen använder de publicerade filerna.
  expect_equal(k[[TORSK]]$status, "publicerad")
  expect_length(k[[TORSK]]$fel, 0)
  expect_equal(k[[GADDA]]$status, "utkast")
  expect_null(s$json$jobb)
  expect_equal(anropa(m, "GET", "/api/filer")$status, 400L)
})

test_that("ejSkickade räknas utan nätverk", {
  m <- api_miljo()
  expect_equal(anropa(m, "GET", "/api/lage")$json$ejSkickade, 0L)
  g <- anropa(m, "GET", paste0("/api/kartor/", GADDA))$json
  rad <- g$rad
  rad$visas <- "ja"
  anropa(m, "PUT", paste0("/api/kartor/", GADDA), list(rad = rad, grund = g$rad))
  expect_equal(anropa(m, "GET", "/api/lage")$json$ejSkickade, 1L)
  jobbet(m, anropa(m, "POST", "/api/publicera", list(ids = I(GADDA))))
  expect_equal(anropa(m, "GET", "/api/lage")$json$ejSkickade, 2L)
  anropa(m, "PUT", "/api/silhuett", api_testbild(), query = "?art=G%C3%A4dda", typ = "image/png")
  expect_equal(anropa(m, "GET", "/api/lage")$json$ejSkickade, 3L)
  # utan nätverk: git får inte nå origin
  verklig <- .git_utfall
  testthat::local_mocked_bindings(.git_utfall = function(args, mapp = NULL, natverk = FALSE, tidsgrans = 0) {
    if (natverk || any(args %in% c("fetch", "push", "ls-remote", "pull"))) stop("nätverk")
    verklig(args, mapp, natverk, tidsgrans)
  })
  expect_equal(anropa(m, "GET", "/api/lage")$json$ejSkickade, 3L)
})

test_that("POST /api/ta-bort med avenPublicerade tar bort en publicerad karta, och Skicka tar bort den från grenen", {
  m <- api_miljo()
  mapp <- dirname(jsonlite::read_json(file.path(m$data, "katalog", "katalog.json"))$kartor[[1]]$metadata)
  expect_true(dir.exists(file.path(m$data, mapp)))
  s <- anropa(m, "POST", "/api/ta-bort", list(ids = I(TORSK), avenPublicerade = TRUE))
  expect_equal(s$status, 200L)
  expect_equal(s$json$borttagna, list(TORSK))
  expect_match(s$text, '"meddelanden":[]', fixed = TRUE)
  expect_false(TORSK %in% las_katalog(m$katalog)$id)
  expect_length(jsonlite::read_json(file.path(m$data, "katalog", "katalog.json"))$kartor, 0)
  expect_false(dir.exists(file.path(m$data, mapp)))
  expect_false(TORSK %in% vapply(anropa(m, "GET", "/api/kartor")$json$kartor, function(k) k$rad$id, ""))
  # Kartan räknas som en ändring som inte är skickad (och katalogen som en till).
  expect_equal(anropa(m, "GET", "/api/lage")$json$ejSkickade, 2L)

  # En ny rad med samma id kan inte publiceras förrän borttagningen är skickad.
  rad <- anropa(m, "GET", paste0("/api/kartor/", GADDA))$json$rad
  rad$id <- TORSK
  rad$visas <- "ja"
  expect_equal(anropa(m, "PUT", paste0("/api/kartor/", TORSK), list(rad = rad, grund = NULL))$status, 200L)
  p <- anropa(m, "POST", "/api/publicera", list(ids = I(TORSK)))
  expect_equal(p$status, 409L)
  expect_match(p$json$fel, "Skicka först", fixed = TRUE)
  g <- anropa(m, "GET", paste0("/api/kartor/", TORSK))$json$rad
  expect_equal(anropa(m, "POST", "/api/ta-bort", list(ids = I(TORSK)))$status, 200L)

  v <- anropa(m, "GET", "/api/skicka")
  expect_equal(v$json$borttagna, list(list(id = TORSK, titel = "Torsk större än 20 cm, uppväxt, västkusten")))
  expect_match(v$text, '"hinder":[]', fixed = TRUE)
  j <- jobbet(m, anropa(m, "POST", "/api/skicka"))
  expect_equal(j$tillstand, "klar")
  pa_grenen <- .miljo_git("-C", m$bar, "ls-tree", "-r", "--name-only", "data")
  expect_false(any(startsWith(pa_grenen, paste0(mapp, "/"))))
  expect_false(grepl(TORSK, paste(.miljo_git("-C", m$bar, "show", "data:katalog/katalog.json"), collapse = "\n"), fixed = TRUE))
  expect_equal(anropa(m, "GET", "/api/lage")$json$ejSkickade, 0L)
  expect_length(anropa(m, "GET", "/api/skicka")$json$borttagna, 0)
})

test_that("GET och POST /api/skicka skickar kartor och katalog", {
  m <- api_miljo()
  anropa(m, "GET", "/api/kartor")
  anropa(m, "POST", "/api/dolj", list(ids = I(TORSK)))
  s <- anropa(m, "GET", "/api/skicka")
  expect_equal(s$status, 200L)
  expect_equal(s$json$kartor, list(list(id = TORSK, titel = "Torsk större än 20 cm, uppväxt, västkusten")))
  expect_true(s$json$katalog)
  expect_match(s$text, '"silhuetter":[]', fixed = TRUE)
  expect_match(s$text, '"hinder":[]', fixed = TRUE)
  j <- jobbet(m, anropa(m, "POST", "/api/skicka"))
  expect_equal(j$tillstand, "klar")
  expect_true(j$resultat$main$skickat)
  expect_equal(anropa(m, "GET", "/api/lage")$json$ejSkickade, 0L)
  expect_equal(per_id(anropa(m, "GET", "/api/kartor")$json$kartor)[[TORSK]]$status, "dold")
})

test_that("POST /api/borja-om sparar de egna raderna i ett jobb", {
  m <- api_miljo()
  g <- anropa(m, "GET", paste0("/api/kartor/", GADDA))$json
  rad <- g$rad
  rad$titel <- "Min ändring"
  anropa(m, "PUT", paste0("/api/kartor/", GADDA), list(rad = rad, grund = g$rad))
  j <- jobbet(m, anropa(m, "POST", "/api/borja-om"))
  expect_equal(j$tillstand, "klar")
  expect_true(file.exists(j$resultat$fil))
  expect_equal(las_katalog(j$resultat$fil)$titel, "Min ändring")
  expect_equal(las_katalog(m$katalog)$titel[2], "Gädda uppväxt")
  expect_equal(j$resultat$mapp, file.path(m$rot, "mina-andringar"))
  expect_equal(j$resultat$kopior, list(j$resultat$fil))
})

test_that("POST /api/borja-om utan egna ändringar ger null och en tom lista", {
  m <- api_miljo()
  j <- jobbet(m, anropa(m, "POST", "/api/borja-om"))
  expect_equal(j$tillstand, "klar")
  s <- anropa(m, "GET", paste0("/api/jobb/", j$id))
  expect_match(s$text, '"resultat":{"fil":null,"mapp":null,"kopior":[]}', fixed = TRUE)
})

test_that("GET /api/arter och POST /api/silhuett?art=... med en testbild", {
  m <- api_miljo()
  s <- anropa(m, "GET", "/api/arter")
  expect_equal(s$status, 200L)
  arter <- stats::setNames(s$json$arter, vapply(s$json$arter, function(a) a$namn, ""))
  expect_equal(names(arter), c("Gädda", "Torsk"))
  expect_equal(arter$Torsk, list(namn = "Torsk", latin = "Gadus morhua", antal = 1L, silhuett = TRUE))
  expect_false(arter[["Gädda"]]$silhuett)
  expect_null(arter[["Gädda"]]$latin)

  bild <- api_testbild()
  fore <- list.files(tempdir(), pattern = "^uppladdning")
  p <- anropa(m, "POST", "/api/silhuett", bild, query = "?art=G%C3%A4dda", typ = "application/octet-stream")
  expect_equal(p$status, 200L)
  expect_true(abs(p$json$w - 141L) <= 2)
  expect_match(p$json$d, "^M[0-9]")
  expect_equal(vapply(p$json$kontroll, function(k) k$typ, ""), c("ok", "ok"))
  expect_false(file.exists(file.path(m$repo, "webb", "src", "assets", "arter", "monster-meny.svg")))
  expect_setequal(list.files(tempdir(), pattern = "^uppladdning"), fore)

  u <- anropa(m, "PUT", "/api/silhuett", bild, query = "?art=G%C3%A4dda", typ = "image/png")
  expect_equal(u$status, 200L)
  expect_setequal(names(u$json), c("w", "h", "d"))
  json <- jsonlite::read_json(file.path(m$repo, "webb", "src", "assets", "arter", "silhuetter.json"))
  expect_true("Gädda" %in% names(json))
  arter <- anropa(m, "GET", "/api/arter")$json$arter
  expect_true(Filter(function(a) a$namn == "Gädda", arter)[[1]]$silhuett)
  sil <- anropa(m, "GET", "/api/silhuetter")
  expect_equal(sil$status, 200L)
  expect_true("Gädda" %in% names(sil$json))

  # en bild där bakgrunden inte går att skilja: kontrollen har fel, PUT ger 400
  enfargad <- local({
    r <- terra::rast(nrows = 20, ncols = 20, nlyrs = 3, xmin = 0, xmax = 20, ymin = 0, ymax = 20)
    terra::values(r) <- 200
    f <- tempfile(fileext = ".png")
    terra::writeRaster(r, f, datatype = "INT1U", filetype = "PNG")
    readBin(f, "raw", file.size(f))
  })
  p <- anropa(m, "POST", "/api/silhuett", enfargad, query = "?art=Sill", typ = "image/png")
  expect_equal(p$status, 200L)
  expect_null(p$json$w)
  expect_equal(p$json$kontroll[[1]]$typ, "fel")
  expect_equal(anropa(m, "PUT", "/api/silhuett", enfargad, query = "?art=Sill", typ = "image/png")$status, 400L)
  expect_equal(anropa(m, "PUT", "/api/silhuett", bild, typ = "image/png")$status, 400L)
  expect_equal(anropa(m, "POST", "/api/silhuett", charToRaw("x"), query = "?art=Sill")$status, 400L)
})

test_that("hasha startas igen när en hash fortfarande saknas efter ett klart jobb", {
  m <- api_miljo()
  s <- anropa(m, "GET", "/api/kartor")
  expect_type(s$json$jobb, "character")
  # en annan process skrev över cachen med en gammal kopia: hashen saknas igen
  unlink(file.path(m$cachemapp, "kallhash.json"))
  s2 <- anropa(m, "GET", "/api/kartor")
  expect_type(s2$json$jobb, "character")
  expect_false(identical(s2$json$jobb, s$json$jobb))
  s3 <- anropa(m, "GET", "/api/kartor")
  expect_equal(per_id(s3$json$kartor)[[TORSK]]$status, "publicerad")
  expect_null(s3$json$jobb)
})

test_that("ett hasha-jobb som inte blev klart startas inte om och om igen", {
  m <- api_miljo()
  verklig <- .jobbtyp
  testthat::local_mocked_bindings(.jobbtyp = function(typ) {
    if (identical(typ, "hasha")) function(arg, framsteg) stop("processen kraschade") else verklig(typ)
  })
  s <- anropa(m, "GET", "/api/kartor")
  expect_equal(anropa(m, "GET", paste0("/api/jobb/", s$json$jobb))$json$tillstand, "fel")
  expect_null(anropa(m, "GET", "/api/kartor")$json$jobb)
})

test_that("en sökväg med .. eller till något annat än .tif i en rad ger 400, också när disken inte nås", {
  m <- api_miljo()
  writeLines("x", file.path(m$rot, "utanfor.tif"))
  g <- anropa(m, "GET", paste0("/api/kartor/", GADDA))$json
  fall <- c("../utanfor.tif" = "sökvägen", "a/../../utanfor.tif" = "sökvägen", "C:\\a\\..\\x.tif" = "sökvägen",
            "//server/delad/../x.tif" = "sökvägen", "/etc/passwd" = "är inte en .tif", "karta.png" = "är inte en .tif")
  for (p in names(fall)) {
    for (k in c("fil_klassad", "fil_kontinuerlig")) {
      rad <- g$rad
      rad[[k]] <- p
      s <- anropa(m, "PUT", paste0("/api/kartor/", GADDA), list(rad = rad, grund = g$rad))
      expect_equal(s$status, 400L, info = p)
      expect_match(s$json$fel, paste0(k, ": "), fixed = TRUE)
      expect_match(s$json$fel, fall[[p]], fixed = TRUE)
      expect_equal(anropa(m, "POST", "/api/kontrollera", list(rad = rad))$status, 400L, info = p)
    }
  }
  expect_equal(las_katalog(m$katalog)$fil_klassad[2], MILJO_GADDA)

  # disken nås inte: ett utkast med en vanlig sökväg sparas, en sökväg med .. vägras ändå
  jsonlite::write_json(list(repo = m$repo, filrot = file.path(m$rot, "borta"), data = m$data),
                       m$installningsfil, auto_unbox = TRUE)
  rad <- g$rad
  rad$fil_klassad <- "NMK Trål/Annan gädda.tif"
  expect_equal(anropa(m, "PUT", paste0("/api/kartor/", GADDA), list(rad = rad, grund = g$rad))$status, 200L)
  g2 <- anropa(m, "GET", paste0("/api/kartor/", GADDA))$json
  rad <- g2$rad
  rad$fil_klassad <- "../utanfor.tif"
  expect_equal(anropa(m, "PUT", paste0("/api/kartor/", GADDA), list(rad = rad, grund = g2$rad))$status, 400L)
})

test_that("en sökväg med .. i Excel blir fel i status och hashas aldrig", {
  m <- api_miljo()
  writeLines("x", file.path(m$rot, "utanfor.tif"))
  df <- las_katalog(m$katalog)
  df$fil_klassad[2] <- "../utanfor.tif"
  df$fil_kontinuerlig[1] <- "../finns-inte.tif"
  df$utkast[2] <- FALSE
  df$visas[2] <- TRUE
  skriv_katalog(df, m$katalog)
  k <- per_id(anropa(m, "GET", "/api/kartor")$json$kartor)
  for (id in c(TORSK, GADDA)) {
    fel <- unlist(k[[id]]$fel)
    expect_equal(k[[id]]$status, "fel")
    expect_true(any(grepl("får inte innehålla '..'", fel, fixed = TRUE)))
    expect_false(any(grepl("hittar inte filen", fel, fixed = TRUE)))
  }
  cache <- file.path(m$cachemapp, "kallhash.json")
  if (file.exists(cache)) expect_false(any(grepl("utanfor|finns-inte", names(jsonlite::read_json(cache)))))
})

test_that("las_katalog och API:ets rader städas av samma funktion", {
  m <- api_miljo()
  verklig <- .stada_katalog
  testthat::local_mocked_bindings(.stada_katalog = function(df) {
    ut <- verklig(df)
    ut$projekt[] <- "städad här"
    ut
  })
  expect_equal(las_katalog(m$katalog)$projekt, c("städad här", "städad här"))
  expect_equal(.rad_in(list(id = "x", titel = "y", visas = "ja"))$projekt, "städad här")
})

test_that("en rad som gått genom gränssnittet är lika med raden i filen", {
  m <- api_miljo()
  df <- las_katalog(m$katalog)
  tab <- .katalogtabell(df)
  tab$titel[2] <- stringi::stri_trans_nfd(" \"Gädda\u00a0uppväxt\" ")
  tab$ar[2] <- "20x1"
  tab$visas[2] <- "kanske"
  tab$fil_klassad[2] <- "NMK Trål\\Gädda uppväxt.tif"
  writexl::write_xlsx(list(katalog = tab), m$katalog)
  df <- las_katalog(m$katalog)
  g <- anropa(m, "GET", paste0("/api/kartor/", GADDA))$json
  expect_equal(g$rad$ar, "20x1")
  expect_equal(g$rad$visas, "kanske")
  expect_true(.rad_lika(df[2, , drop = FALSE], .rad_in(g$rad)))
  expect_false(.rad_lika(df[1, , drop = FALSE], .rad_in(g$rad)))
})

test_that("inställningar med ett flyttat repo ger ett svenskt fel, och Lage säger det", {
  m <- api_miljo()
  flyttat <- file.path(m$rot, "flyttat")
  jsonlite::write_json(list(repo = flyttat, filrot = m$filrot, data = m$data), m$installningsfil, auto_unbox = TRUE)
  text <- sprintf("Hittar inte katalog/katalog.xlsx i repot %s. Ändra inställningarna.", flyttat)
  for (p in c("/api/kartor", "/api/arter", paste0("/api/kartor/", TORSK))) {
    s <- anropa(m, "GET", p)
    expect_equal(s$status, 400L, info = p)
    expect_equal(s$json$fel, text, info = p)
  }
  l <- anropa(m, "GET", "/api/lage")
  expect_equal(l$status, 200L)
  expect_true(text %in% unlist(l$json$meddelanden))
})

test_that("GET /api/jobb visar miniatyrerna som är klara medan jobbet pågår", {
  m <- api_miljo()
  sett <- list()
  testthat::local_mocked_bindings(.miniatyr = function(fil, cachemapp) {
    id <- basename(list.dirs(file.path(m$cachemapp, "jobb"), recursive = FALSE))
    sett[[length(sett) + 1]] <<- anropa(m, "GET", paste0("/api/jobb/", id))$json
    if (nzchar(fil)) "/miniatyr/0123456789abcdef.png" else NULL
  })
  nfd <- stringi::stri_trans_nfd(MILJO_GADDA)
  s <- anropa(m, "POST", "/api/miniatyrer", list(filer = I(c(MILJO_TORSK, "saknas.tif", nfd))))
  j <- jobbet(m, s)
  expect_equal(j$tillstand, "klar")
  expect_length(sett, 3)
  expect_equal(sett[[1]]$tillstand, "pagar")
  expect_null(sett[[1]]$resultat)
  # Medan den tredje görs finns de två första, och bara de.
  expect_equal(sett[[3]]$tillstand, "pagar")
  expect_equal(names(sett[[3]]$resultat), c(MILJO_TORSK, "saknas.tif"))
  expect_equal(sett[[3]]$resultat[[MILJO_TORSK]], "/miniatyr/0123456789abcdef.png")
  expect_null(sett[[3]]$resultat[["saknas.tif"]])
  expect_equal(names(j$resultat), c(MILJO_TORSK, "saknas.tif", nfd))
})

test_that("skicka, borja_om och hamta_data går inte att avbryta: 409 och jobbet fortsätter", {
  m <- api_miljo(jobb = "aldrig")
  for (typ in c("skicka", "borja_om", "hamta_data")) {
    id <- starta_jobb(typ, list(), mapp = file.path(m$cachemapp, "jobb"), andrar = FALSE)
    s <- anropa(m, "POST", paste0("/api/jobb/", id, "/avbryt"))
    expect_equal(s$status, 409L)
    expect_equal(s$json$fel, "Det här jobbet går inte att avbryta eftersom det skickar eller hämtar med Git.")
    expect_false(file.exists(file.path(m$cachemapp, "jobb", id, "avbryt")))
    expect_equal(anropa(m, "GET", paste0("/api/jobb/", id))$json$tillstand, "pagar")
  }
})

test_that("vid start får ett dataträd utan grund en grund när det är likadant som grenen", {
  m <- api_miljo()
  testthat::local_mocked_bindings(git_lage = function(repo) list(kan_pusha = TRUE), hamta_main = function(repo) "")
  anropa(m, "GET", "/api/kartor")
  unlink(file.path(m$data, c(".fiskkartor-grund", ".fiskkartor-grund.json")))
  .vid_start(m$lage)
  expect_identical(.las_grund(m$data), git("-C", m$bar, "rev-parse", "data"))
  l <- anropa(m, "GET", "/api/lage")$json
  expect_length(l$meddelanden, 0)
  expect_equal(l$ejSkickade, 0L)
  expect_equal(per_id(anropa(m, "GET", "/api/kartor")$json$kartor)[[TORSK]]$status, "publicerad")
})

test_that("vid start säger verktyget till när ett dataträd utan grund skiljer sig från grenen", {
  m <- api_miljo()
  testthat::local_mocked_bindings(hamta_main = function(repo) "", git_lage = function(repo) {
    list(gren = "main", ren = TRUE, andrade = character(0), fore = 0L, efter = 0L, kan_pusha = TRUE)
  })
  unlink(file.path(m$data, c(".fiskkartor-grund", ".fiskkartor-grund.json")))
  writeLines("egen", file.path(m$data, "anteckning.txt"))
  .vid_start(m$lage)
  text <- paste("Dataträdet hämtades med en äldre version av verktyget och skiljer sig från grenen data.",
                "Börja om från deras version.")
  expect_true(text %in% unlist(anropa(m, "GET", "/api/lage")$json$meddelanden))
  expect_null(.las_grund(m$data))
  expect_true(text %in% unlist(anropa(m, "GET", "/api/skicka")$json$hinder))
})

test_that("id:t går inte att ändra för en publicerad karta, men för ett utkast", {
  m <- api_miljo()
  t <- anropa(m, "GET", paste0("/api/kartor/", TORSK))$json
  rad <- t$rad
  rad$id <- "torsk-nytt-id"
  s <- anropa(m, "PUT", paste0("/api/kartor/", TORSK), list(rad = rad, grund = t$rad))
  expect_equal(s$status, 400L)
  expect_equal(s$json$fel, "Id:t går inte att ändra för en publicerad karta.")
  expect_true(TORSK %in% las_katalog(m$katalog)$id)
  expect_false("torsk-nytt-id" %in% las_katalog(m$katalog)$id)
  g <- anropa(m, "GET", paste0("/api/kartor/", GADDA))$json
  rad <- g$rad
  rad$id <- "gadda-nytt-id"
  expect_equal(anropa(m, "PUT", paste0("/api/kartor/", GADDA), list(rad = rad, grund = g$rad))$status, 200L)
  expect_true("gadda-nytt-id" %in% las_katalog(m$katalog)$id)
})

test_that("ejSkickade räknar också en lokal commit som inte är skickad", {
  m <- api_miljo()
  g <- anropa(m, "GET", paste0("/api/kartor/", GADDA))$json
  rad <- g$rad
  rad$titel <- "Gädda, ny titel"
  anropa(m, "PUT", paste0("/api/kartor/", GADDA), list(rad = rad, grund = g$rad))
  expect_equal(anropa(m, "GET", "/api/lage")$json$ejSkickade, 1L)
  # Som när skicka_main har committat men pushen misslyckades.
  git("-C", m$repo, "add", "katalog")
  git("-C", m$repo, "commit", "--quiet", "-m", "lokal")
  expect_length(git("-C", m$repo, "status", "--porcelain"), 0)
  expect_equal(anropa(m, "GET", "/api/lage")$json$ejSkickade, 1L)
})

test_that("Lage berättar om mappdialogen och startfilens repo", {
  rot <- withr::local_tempdir()
  testthat::local_mocked_bindings(.mappdialog_finns = function() TRUE)
  lage <- .skapa_lage(5555L, "hemlig", file.path(rot, "inst.json"), file.path(rot, "cache"), rot,
                      startrepo = "C:/fiskkartor")
  l <- anropa(list(lage = lage), "GET", "/api/lage")$json
  expect_true(l$mappdialog)
  expect_identical(l$startrepo, "C:/fiskkartor")
  lage2 <- .skapa_lage(5555L, "hemlig", file.path(rot, "inst.json"), file.path(rot, "cache"), rot)
  l2 <- anropa(list(lage = lage2), "GET", "/api/lage")
  expect_match(l2$text, '"startrepo":null', fixed = TRUE)
})

test_that("POST /api/valj-mapp öppnar dialogen i rätt mapp och svarar med sökvägen", {
  rot <- withr::local_tempdir()
  repo <- file.path(rot, "fiskkartor")
  dir.create(repo)
  lage <- .skapa_lage(5555L, "hemlig", file.path(rot, "inst.json"), file.path(rot, "cache"), rot,
                      startrepo = repo)
  m <- list(lage = lage)
  anrop <- list()
  testthat::local_mocked_bindings(
    .mappdialog_finns = function() TRUE,
    valj_mapp = function(start, rubrik) {
      anrop[[length(anrop) + 1]] <<- list(start = start, rubrik = rubrik)
      if (length(anrop) == 3) NA_character_ else "D:/vald mapp"
    }
  )
  s <- anropa(m, "POST", "/api/valj-mapp", list(falt = "data", start = "", repo = ""))
  expect_equal(s$status, 200L)
  expect_identical(s$json$sokvag, "D:/vald mapp")
  # Tom ruta: dataträdet börjar bredvid startfilens repo.
  expect_identical(anrop[[1]]$start, dirname(repo))
  expect_identical(anrop[[1]]$rubrik, .MAPPRUBRIK[["data"]])
  # Det som står i rutan går före, med citattecken från Utforskaren borttagna.
  s <- anropa(m, "POST", "/api/valj-mapp", list(falt = "repo", start = sprintf('"%s"', repo)))
  expect_identical(anrop[[2]]$start, repo)
  # Avbruten dialog ger null.
  s <- anropa(m, "POST", "/api/valj-mapp", list(falt = "filrot"))
  expect_equal(s$status, 200L)
  expect_match(s$text, '"sokvag":null', fixed = TRUE)
  expect_equal(anropa(m, "POST", "/api/valj-mapp", list(falt = "annat"))$status, 400L)
})

test_that("POST /api/valj-mapp ger 400 där det inte finns någon mappdialog", {
  rot <- withr::local_tempdir()
  lage <- .skapa_lage(5555L, "hemlig", file.path(rot, "inst.json"), file.path(rot, "cache"), rot)
  testthat::local_mocked_bindings(.mappdialog_finns = function() FALSE)
  s <- anropa(list(lage = lage), "POST", "/api/valj-mapp", list(falt = "repo"))
  expect_equal(s$status, 400L)
  expect_match(s$json$fel, "Skriv sökvägen i rutan", fixed = TRUE)
})

test_that("GET /api/skicka säger när GitHub nekar kontot, så att dialogen kan logga in med ett annat", {
  m <- api_miljo()
  nekad <- .tolka_push("remote: Permission to SLU-marten/fiskkartor.git denied to redisland11.", FALSE)
  testthat::local_mocked_bindings(
    git_lage = function(repo) list(gren = "main", ren = TRUE, andrade = character(0), fore = 0L, efter = 0L,
                                   kan_pusha = TRUE),
    hamta_main = function(repo) "")
  .vid_start(m$lage)
  testthat::local_mocked_bindings(
    git_lage = function(repo) list(gren = "main", ren = TRUE, andrade = character(0), fore = 0L, efter = 0L,
                                   kan_pusha = nekad))
  s <- anropa(m, "GET", "/api/skicka")$json
  expect_equal(s$inloggning, "nekad")
  expect_true(any(startsWith(unlist(s$hinder), "Git är inloggat på GitHub som redisland11")))
  # Läget vet nu att inloggningen nekades: knappen glömmer den sparade inloggningen.
  l <- anropa(m, "GET", "/api/lage")$json
  expect_equal(l$inloggning, "nekad")
  expect_false(l$kanSkicka)
  testthat::local_mocked_bindings(
    git_lage = function(repo) list(gren = "main", ren = TRUE, andrade = character(0), fore = 0L, efter = 0L,
                                   kan_pusha = TRUE))
  expect_null(anropa(m, "GET", "/api/skicka")$json$inloggning)
})

test_that("POST /api/logga-in startar logga_in, och kontrollera-github läser resultatet", {
  m <- api_miljo()
  testthat::local_mocked_bindings(
    git_lage = function(repo) list(kan_pusha = .tolka_push("remote: Permission to SLU-marten/fiskkartor.git denied to redisland11.", FALSE)),
    hamta_main = function(repo) "")
  .vid_start(m$lage)
  testthat::local_mocked_bindings(starta_jobb = function(typ, arg, mapp, andrar) {
    expect_equal(typ, "logga_in")
    expect_true(arg$glom)
    expect_false(andrar)
    dir.create(file.path(mapp, "j1"), recursive = TRUE, showWarnings = FALSE)
    .skriv_status(file.path(mapp, "j1"), "logga_in", "klar", 1, "", list(kan = TRUE))
    "j1"
  })
  s <- anropa(m, "POST", "/api/logga-in")
  expect_equal(s$json$jobb, "j1")
  l <- anropa(m, "POST", "/api/kontrollera-github")$json
  expect_true(l$kanSkicka)
  expect_null(l$inloggning)
  expect_false(any(grepl("redisland11", unlist(l$meddelanden), fixed = TRUE)))
})

# ---- Rasterfiler var som helst ----------------------------------------------------------------------

test_that("en hel sökväg till en .tif utanför filrot sparas, kontrolleras, läses och hashas", {
  m <- api_miljo()
  annan <- file.path(m$rot, "server", "Abborre lek.tif")
  .miljo_raster(annan, c(5, 10))
  g <- anropa(m, "GET", paste0("/api/kartor/", GADDA))$json
  rad <- g$rad
  rad$fil_klassad <- annan
  expect_equal(anropa(m, "POST", "/api/kontrollera", list(rad = rad))$json$fel, list())
  expect_equal(anropa(m, "PUT", paste0("/api/kartor/", GADDA), list(rad = rad, grund = g$rad))$status, 200L)
  expect_equal(las_katalog(m$katalog)$fil_klassad[2], annan)
  id <- anropa(m, "POST", "/api/filfakta", list(fil = annan))$json$jobb
  svar <- anropa(m, "GET", paste0("/api/jobb/", id))$json
  expect_equal(svar$tillstand, "klar")
  expect_true(svar$resultat$finns)
  expect_equal(unlist(svar$resultat$varden), c(5, 10))
  # Utkastet hashas inte, men en karta som inte är utkast gör det.
  df <- las_katalog(m$katalog)
  df$utkast[2] <- FALSE
  df$visas[2] <- TRUE
  skriv_katalog(df, m$katalog)
  s <- anropa(m, "GET", "/api/kartor")
  expect_false(is.null(s$json$jobb))
  expect_true(annan %in% names(jsonlite::read_json(file.path(m$cachemapp, "kallhash.json"))))
})

test_that("bara .tif-filer läses via hela sökvägar, och en fil som saknas är inget fel i anropet", {
  m <- api_miljo()
  writeLines("hemligt", file.path(m$rot, "hemligt.txt"))
  expect_equal(anropa(m, "POST", "/api/filfakta", list(fil = file.path(m$rot, "hemligt.txt")))$status, 400L)
  expect_equal(anropa(m, "POST", "/api/forhandsvisning", list(fil = file.path(m$rot, "hemligt.txt"), roll = "klassad"))$status, 400L)
  saknas <- file.path(m$rot, "finns-inte.tif")
  id <- anropa(m, "POST", "/api/filfakta", list(fil = saknas))$json$jobb
  svar <- anropa(m, "GET", paste0("/api/jobb/", id))$json
  expect_equal(svar$tillstand, "klar")
  expect_false(svar$resultat$finns)
  expect_equal(anropa(m, "POST", "/api/forhandsvisning", list(fil = saknas, roll = "klassad"))$status, 404L)
})

test_that("en publicerad karta behöver inte sitt original, men en nyvald fil måste finnas", {
  m <- api_miljo()
  unlink(file.path(m$filrot, MILJO_TORSK))
  k <- per_id(anropa(m, "GET", "/api/kartor")$json$kartor)
  expect_equal(k[[TORSK]]$status, "publicerad")
  expect_length(k[[TORSK]]$fel, 0)
  g <- anropa(m, "GET", paste0("/api/kartor/", TORSK))$json
  expect_equal(anropa(m, "POST", "/api/kontrollera", list(rad = g$rad))$json$fel, list())
  rad <- g$rad
  rad$fil_klassad <- file.path(m$rot, "ny-finns-inte.tif")
  fel <- unlist(anropa(m, "POST", "/api/kontrollera", list(rad = rad))$json$fel)
  expect_true(any(grepl("hittar inte filen", fel, fixed = TRUE)))
})

test_that("inställningarna går att spara utan mapp för källfiler", {
  m <- api_miljo()
  s <- anropa(m, "PUT", "/api/installningar", list(repo = m$repo, filrot = "", data = m$data))
  expect_equal(s$status, 200L)
  expect_identical(s$json$installningar$filrot, "")
  expect_false(any(grepl("gemensamma disken", unlist(s$json$meddelanden), fixed = TRUE)))
  k <- per_id(anropa(m, "GET", "/api/kartor")$json$kartor)
  expect_equal(k[[TORSK]]$status, "publicerad")
  f <- anropa(m, "GET", "/api/filer")
  expect_equal(f$status, 400L)
  expect_match(f$json$fel, "Ingen mapp för källfiler", fixed = TRUE)
  # Utan källfilsmapp kan en relativ sökväg inte hittas: kartan får ett fel om den inte är publicerad.
  g <- anropa(m, "GET", paste0("/api/kartor/", GADDA))$json
  fel <- unlist(anropa(m, "POST", "/api/kontrollera", list(rad = g$rad))$json$fel)
  expect_true(any(grepl("hittar inte filen", fel, fixed = TRUE)))
})

test_that("POST /api/valj-filer öppnar filfönstret, sållar bort annat än .tif och minns mappen", {
  m <- api_miljo()
  anrop <- list()
  svar <- list(c("S:/Kartor/Abborre lek.tif", "S:/Kartor/notering.txt", "S:/Kartor/Gös.TIFF"), character(0))
  testthat::local_mocked_bindings(
    .mappdialog_finns = function() TRUE,
    valj_filer = function(start, rubrik, flera) {
      anrop[[length(anrop) + 1]] <<- list(start = start, rubrik = rubrik, flera = flera)
      if (length(anrop) <= length(svar)) svar[[length(anrop)]] else character(0)
    }
  )
  s <- anropa(m, "POST", "/api/valj-filer", list(flera = TRUE, rubrik = "Välj filerna"))
  expect_equal(s$status, 200L)
  expect_equal(unlist(s$json$filer), c("S:/Kartor/Abborre lek.tif", "S:/Kartor/Gös.TIFF"))
  expect_equal(unlist(s$json$ovriga), "notering.txt")
  expect_true(anrop[[1]]$flera)
  expect_identical(anrop[[1]]$rubrik, "Välj filerna")
  # Utan start börjar fönstret i filrot (S:/Kartor finns inte här).
  expect_identical(anrop[[1]]$start, m$filrot)
  # En relativ start läggs under filrot, och en fil ger sin mapp.
  s <- anropa(m, "POST", "/api/valj-filer", list(start = MILJO_TORSK))
  expect_equal(s$status, 200L)
  expect_match(s$text, '"filer":[]', fixed = TRUE)
  expect_false(anrop[[2]]$flera)
  expect_identical(anrop[[2]]$start, m$filrot)
  # Mappen där filer senast valdes går före filrot.
  m$lage$filmapp <- m$rot
  anropa(m, "POST", "/api/valj-filer", list())
  expect_identical(anrop[[3]]$start, m$rot)
})

test_that("POST /api/valj-filer ger 400 där det inte finns något filfönster", {
  m <- api_miljo()
  testthat::local_mocked_bindings(.mappdialog_finns = function() FALSE)
  s <- anropa(m, "POST", "/api/valj-filer", list(flera = TRUE))
  expect_equal(s$status, 400L)
})
