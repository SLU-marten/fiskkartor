# Jobbtyperna: en lista typ -> function(arg, framsteg) som kor_jobb() kör i en egen R-process.
# `arg` kommer från arg.json, läst utan förenkling och skriven med auto_unbox: en lista med ett
# element kan ha blivit en skalär och null har blivit NULL. Varje typ tål det (.text_ur, .textlista),
# och resultat som ska vara JSON-listor är listor av listor eller skyddade med I().

# Första värdet som trimmad text, eller NA när det saknas eller är tomt.
.text_ur <- function(x) {
  x <- as.character(unlist(x))
  if (!length(x) || is.na(x[1]) || !nzchar(trimws(x[1]))) NA_character_ else trimws(x[1])
}

# Alla värden som text (en JSON-lista, en skalär eller NULL).
.textlista <- function(x) as.character(unlist(x))

.inst_ur <- function(x) {
  list(repo = .text_ur(x$repo), filrot = .text_ur(x$filrot),
       data = if (is.na(.text_ur(x$data))) "" else .text_ur(x$data))
}

# Cachemappen som servern skickar med; utan den skulle jobbet skriva i processens arbetsmapp.
.cache_ur <- function(arg) {
  mapp <- .text_ur(arg$cachemapp)
  if (is.na(mapp)) stop("Jobbet saknar cachemapp.", call. = FALSE)
  mapp
}

# Dataträdet räknas som tomt när mappen saknas eller bara har grundfilerna (.GRUNDFILER, till exempel
# .fiskkartor-grund som hamta_data() lämnar när grenen data inte fanns).
.datamapp_tom <- function(mapp) {
  !dir.exists(mapp) || all(list.files(mapp, all.files = TRUE, no.. = TRUE) %in% .GRUNDFILER)
}

# Förhandsvisning: en COG gjord med skriv_cog() i cachen, nycklad på källans sha256, roll, klasser,
# ofärgade klasser och skala. En befintlig återanvänds. Utan klasser blir filens egna värden klasser.
.forhandsvisning <- function(arg, framsteg) {
  fil <- .text_ur(arg$fil)
  roll <- .text_ur(arg$roll)
  cachemapp <- .cache_ur(arg)
  if (!roll %in% c("klassad", "kontinuerlig", "varde")) {
    stop("roll måste vara klassad, kontinuerlig eller varde.", call. = FALSE)
  }
  klasser <- .text_ur(arg$klasser)
  ofargade <- .text_ur(arg$ofargadeKlasser)
  skala <- .text_ur(arg$skalaKalla)
  framsteg(0.05, "Räknar filens kontrollsumma")
  sha <- kallhash(fil, cache = .cachefil(cachemapp))[[1]]
  if (is.na(sha)) stop(sprintf("Hittar inte filen %s.", fil), call. = FALSE)
  delar <- c(sha, roll, klasser, ofargade, skala)
  nyckel <- substr(digest::digest(paste(ifelse(is.na(delar), "", delar), collapse = "\n"), algo = "sha256",
                                  serialize = FALSE), 1, 16)
  mapp <- file.path(cachemapp, "forhandsvisning", nyckel)
  namn <- if (roll == "klassad") "visning.tif" else "radata.tif"
  if (!file.exists(file.path(mapp, namn))) {
    kl <- NULL
    if (roll == "klassad") {
      kl <- if (is.na(klasser)) .preliminara_klasser(fil, ofargade) else tolka_klasser(klasser, ofargade)
    }
    framsteg(0.2, "Gör förhandsvisningen")
    skriv_cog(fil, file.path(mapp, namn), roll, skala_kalla = if (is.na(skala)) NA_integer_ else as.integer(skala),
              klasser = kl)
  }
  epsg <- epsg_kod(terra::rast(file.path(mapp, namn)))
  kopia <- sub("\\.tif$", "_3006.tif", namn)
  # Som i publiceringen: en karta i ett annat koordinatsystem visas från en kopia i SWEREF 99 TM.
  if (epsg != 3006L && !file.exists(file.path(mapp, kopia))) {
    framsteg(0.7, "Gör en kopia i SWEREF 99 TM")
    .vy3006(list(epsg = epsg), mapp, ".", namn, roll)
  }
  .skriv_json(list(sha256 = sha, roll = roll), file.path(mapp, "kalla.json"))
  svar <- list(url = paste0("/forhandsvisning/", nyckel, "/"), fil = if (epsg == 3006L) namn else kopia,
               epsg = 3006L, hash = nyckel)
  # Ett lager med andra värden än sannolikheter färgas mellan sina egna min och max.
  if (roll == "varde") svar[c("min", "max")] <- statistik(file.path(mapp, namn), "varde")[c("min", "max")]
  svar
}

# En miniatyr i cachen, nycklad på källans sha256. NULL när filen saknas.
.miniatyr <- function(fil, cachemapp) {
  if (is.na(fil) || !nzchar(fil)) return(NULL)
  sha <- kallhash(fil, cache = .cachefil(cachemapp))[[1]]
  if (is.na(sha)) return(NULL)
  nyckel <- substr(sha, 1, 16)
  png <- file.path(cachemapp, "miniatyrer", paste0(nyckel, ".png"))
  if (!file.exists(png)) .skriv_miniatyr(fil, png)
  paste0("/miniatyr/", nyckel, ".png")
}

# Kör uttrycket och samlar varningarna som text i stället för att skriva ut dem.
.med_varningar <- function(f) {
  varningar <- character(0)
  varde <- withCallingHandlers(f(), warning = function(w) {
    varningar <<- c(varningar, conditionMessage(w))
    invokeRestart("muffleWarning")
  })
  list(varde = varde, varningar = varningar)
}

JOBBTYPER <- list(
  # Resultatet är { kan, inloggning, meddelande, konto } ur logga_in_github(); servern läser det med
  # POST /api/kontrollera-github.
  logga_in = function(arg, framsteg) {
    framsteg(NULL, "Logga in på GitHub i fönstret som öppnades. Det kan ligga bakom webbläsaren.")
    r <- logga_in_github(.text_ur(arg$repo), glom = isTRUE(as.logical(unlist(arg$glom))))
    k <- r$kan_pusha
    list(kan = if (is.na(k)) NULL else as.logical(k), inloggning = attr(k, "inloggning"),
         meddelande = attr(k, "meddelande"), konto = attr(k, "konto"))
  },

  filfakta = function(arg, framsteg) {
    framsteg(0.1, "Läser filen")
    filfakta(.text_ur(arg$fil), cachemapp = .text_ur(arg$cachemapp))
  },

  forhandsvisning = .forhandsvisning,

  # Resultatet är { [fil]: url }, med null för en fil som inte gick att göra en miniatyr av. Efter
  # varje fil ger förloppet de miniatyrer som är klara (bara de), så att de kan visas direkt.
  miniatyrer = function(arg, framsteg) {
    rel <- .textlista(arg$rel)
    abs <- .textlista(arg$abs)
    cachemapp <- .cache_ur(arg)
    ut <- stats::setNames(vector("list", length(rel)), rel)
    for (i in seq_along(rel)) {
      framsteg((i - 1) / length(rel), sprintf("Gör miniatyr %d av %d", i, length(rel)))
      url <- tryCatch(.miniatyr(abs[i], cachemapp), error = function(e) NULL)
      if (!is.null(url)) ut[[i]] <- url
      framsteg(i / length(rel), sprintf("%d av %d miniatyrer är klara", i, length(rel)), ut[seq_len(i)])
    }
    ut
  },

  # Resultatet är [{ id, status, meddelande }]. En karta som inte går att publicera får status "fel"
  # och stoppar inte de andra; varningar (till exempel om katalog.csv) blir meddelandet.
  publicera = function(arg, framsteg) {
    ids <- .textlista(arg$ids)
    katalog <- .text_ur(arg$katalog)
    filrot <- .text_ur(arg$filrot)
    mal <- mal_lokal(.text_ur(arg$data))
    lapply(seq_along(ids), function(i) {
      framsteg((i - 1) / length(ids), sprintf("Publicerar %s (%d av %d)", ids[i], i, length(ids)))
      res <- tryCatch(.med_varningar(function() publicera(ids[i], katalog, filrot, mal)), error = function(e) e)
      if (inherits(res, "error")) {
        list(id = ids[i], status = "fel", meddelande = conditionMessage(res))
      } else {
        list(id = ids[i], status = res$varde$status, meddelande = paste(res$varningar, collapse = "\n"))
      }
    })
  },

  skicka = function(arg, framsteg) {
    res <- skicka_allt(.inst_ur(arg$inst), framsteg)
    list(data = as.character(res$data),
         main = list(skickat = isTRUE(res$main$skickat), sha = as.character(res$main$sha)),
         bygge = isTRUE(res$bygge))
  },

  # Resultatet är { fil, mapp, kopior }: Excelfilen med de egna raderna (null när inga rader behövde
  # sparas), mappen mina-andringar (null när inget kopierades) och alla kopierade filer.
  borja_om = function(arg, framsteg) {
    framsteg(0.1, "Sparar dina ändringar och hämtar kollegans version")
    res <- borja_om(.inst_ur(arg$inst))
    list(fil = res$fil, mapp = res$mapp, kopior = I(as.character(res$kopior)))
  },

  # Fil för fil, så att varje hash sparas i cachen direkt och en oläsbar fil inte stoppar resten.
  # Resultatet är { antal, fel, olasbara }: en text och sökvägen för varje fil som inte gick att läsa.
  hasha = function(arg, framsteg) {
    filer <- .textlista(arg$filer)
    cache <- .text_ur(arg$cache)
    fel <- olasbara <- character(0)
    for (i in seq_along(filer)) {
      framsteg((i - 1) / length(filer), sprintf("Kontrollerar källfil %d av %d", i, length(filer)))
      r <- tryCatch(kallhash(filer[i], cache = cache), error = function(e) e)
      if (inherits(r, "error")) {
        fel <- c(fel, sprintf("%s: %s", filer[i], conditionMessage(r)))
        olasbara <- c(olasbara, filer[i])
      }
    }
    list(antal = length(filer) - length(fel), fel = I(fel), olasbara = I(olasbara))
  },

  # Hämtar dataträdet till en mapp som saknas eller är tom; grundfilerna i en annars tom mapp tas
  # bort först (hamta_data() vägrar en mapp som inte är tom).
  hamta_data = function(arg, framsteg) {
    mapp <- .text_ur(arg$mapp)
    framsteg(0.1, "Hämtar dataträdet från GitHub")
    if (dir.exists(mapp) && .datamapp_tom(mapp)) unlink(file.path(mapp, .GRUNDFILER))
    hamta_data(.text_ur(arg$remote), mapp)
    list(mapp = mapp)
  }
)
