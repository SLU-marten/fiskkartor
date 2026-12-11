#' Fält som inte kan ändras i flera kartor åt gången: id och titel är kartans egna, och filerna
#' byts karta för karta.
FLERA_SPARRADE <- c("id", "titel", "fil_klassad", "fil_kontinuerlig", "lager")

# Fältets värde som text, så som gränssnittet visar det. visas blir ja, nej eller utkast.
.falt_text <- function(df, k) {
  x <- df[[k]]
  if (k != "visas") return(as.character(x))
  utkast <- if ("utkast" %in% names(df)) df$utkast %in% TRUE else rep(FALSE, nrow(df))
  t <- ifelse(is.na(x), NA_character_, ifelse(x, "ja", "nej"))
  t[utkast] <- "utkast"
  t
}

# Tolkar en ny textuppgift till fältets typ. visas ger både visas och utkast; ar blir ett heltal.
.tolka_falt <- function(k, text) {
  if (k == "visas") {
    v <- .tolka_visas(text)
    if (!is.na(v$fel[1])) stop(v$fel[1], call. = FALSE)
    return(list(varde = v$varde[1], utkast = v$utkast[1]))
  }
  if (k == "ar") {
    n <- suppressWarnings(as.numeric(text))
    if (is.na(n) || n != round(n)) {
      stop(sprintf("ar måste vara ett heltal, inte '%s'", text), call. = FALSE)
    }
    return(list(varde = as.integer(n), utkast = FALSE))
  }
  list(varde = text, utkast = FALSE)
}

.satt_falt <- function(ny, k, rader, konv) {
  if (k == "visas") {
    ny$visas[rader] <- konv$varde
    ny$utkast[rader] <- konv$utkast
  } else {
    ny[[k]][rader] <- konv$varde
  }
  ny
}

#' Värdena i varje fält för de valda kartorna: en data.frame (varde, antal) per fält, med vanligast
#' först. NA räknas som ett eget värde.
sammanfatta_falt <- function(df, ids) {
  rader <- df$id %in% ids
  kolumner <- setdiff(KATALOG_KOLUMNER, FLERA_SPARRADE)
  res <- lapply(kolumner, function(k) {
    v <- .falt_text(df, k)[rader]
    u <- unique(v)
    antal <- vapply(u, function(x) sum(if (is.na(x)) is.na(v) else !is.na(v) & v == x), integer(1))
    out <- data.frame(varde = u, antal = unname(antal), stringsAsFactors = FALSE)
    out <- out[order(-out$antal, out$varde), , drop = FALSE]
    rownames(out) <- NULL
    out
  })
  names(res) <- kolumner
  res
}

#' Ändrar fält i de valda kartorna. `andringar` är en namngiven lista kolumn -> nytt värde; NULL eller
#' "" betyder behåll. Ger den nya data.frame:n, en data.frame (id, falt, fore, efter) med bara de
#' värden som verkligen ändras och `utkast`: de valda utkast vars visas lämnades orört. visas kan bara
#' bli ja eller nej, och ett utkast behåller sitt visas: som i kartans egen vy blir det ja eller nej
#' först när det publiceras, efter kontrollen. Skriver inga filer.
andra_flera <- function(df, ids, andringar) {
  if (is.null(andringar)) andringar <- list()
  if (length(andringar) && (is.null(names(andringar)) || any(!nzchar(names(andringar))))) {
    stop("Varje ändring måste ha ett fältnamn", call. = FALSE)
  }
  nya <- list()
  for (k in names(andringar)) {
    v <- andringar[[k]]
    if (is.null(v)) next
    t <- .text_kolumn(v)[1]
    if (is.na(t)) next
    nya[[k]] <- t
  }
  spärrade <- intersect(names(nya), FLERA_SPARRADE)
  if (length(spärrade)) {
    stop(sprintf("Fältet %s kan bara ändras en karta i taget", spärrade[1]), call. = FALSE)
  }
  okanda <- setdiff(names(nya), KATALOG_KOLUMNER)
  if (length(okanda)) stop(sprintf("Okänt fält %s", okanda[1]), call. = FALSE)

  rader <- which(df$id %in% ids)
  ar_utkast <- .utkast_kolumn(df)
  utkast <- character(0)
  ny <- df
  if ("visas" %in% names(nya)) {
    if (!("utkast" %in% names(ny))) ny$utkast <- FALSE
    utkast <- df$id[rader[ar_utkast[rader]]]
  }
  for (k in names(nya)) {
    konv <- .tolka_falt(k, nya[[k]])
    if (k == "visas" && isTRUE(konv$utkast)) {
      stop("Visas kan bara bli ja eller nej när flera kartor ändras.", call. = FALSE)
    }
    ny <- .satt_falt(ny, k, if (k == "visas") rader[!ar_utkast[rader]] else rader, konv)
  }

  lista <- list()
  for (k in names(nya)) {
    f0 <- .falt_text(df, k)
    f1 <- .falt_text(ny, k)
    andrad <- which(xor(is.na(f0), is.na(f1)) | (!is.na(f0) & !is.na(f1) & f0 != f1))
    if (length(andrad)) {
      lista[[k]] <- data.frame(id = df$id[andrad], falt = k, fore = f0[andrad], efter = f1[andrad],
                               stringsAsFactors = FALSE)
    }
  }
  andr <- if (length(lista)) {
    do.call(rbind, unname(lista))
  } else {
    data.frame(id = character(), falt = character(), fore = character(), efter = character(),
               stringsAsFactors = FALSE)
  }
  rownames(andr) <- NULL
  list(df = ny, andringar = andr, utkast = utkast)
}

# Meddelandet när valda utkast behöll sitt visas (andra_flera()$utkast). Tomt annars.
.utkast_kvar_text <- function(df, utkast) {
  if (!length(utkast)) return(character(0))
  vem <- if (length(utkast) == 1) {
    titel <- df$titel[match(utkast, df$id)]
    sprintf("%s är ett utkast, så Visas ändras inte för den.", if (is.na(titel)) utkast else titel)
  } else {
    sprintf("%d av kartorna är utkast, så Visas ändras inte för dem.", length(utkast))
  }
  paste(vem, "Ett utkast får Visas ja eller nej när det publiceras från kartans egen sida.")
}
