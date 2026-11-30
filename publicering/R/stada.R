# Städning av cachen (tools::R_user_dir("fiskkartor", "cache")) när verktyget startar. En kontinuerlig
# förhandsvisning av en 25 m-karta kan vara runt 60 MB, så utan städning växer cachen i
# användarprofilen hela tiden.

# Den senaste ändringstiden bland filerna i en mapp (mappens egen tid när den saknar filer).
.senast_andrad <- function(dir) {
  filer <- list.files(dir, full.names = TRUE, recursive = TRUE, all.files = TRUE, no.. = TRUE)
  tider <- file.mtime(if (length(filer)) filer else dir)
  max(tider, na.rm = TRUE)
}

#' Städar cachen: jobbmappar som inte har ändrats på `jobb_dagar` dagar och förhandsvisningar som inte
#' har använts på `visning_dagar` dagar (kalla.json skrivs om varje gång en förhandsvisning används).
#' Ett pågående jobb rörs inte; ett vars process har dött räknas som avslutat (jobb_lage()). Miniatyrerna
#' är små och får ligga kvar. Ger antalet borttagna jobb och förhandsvisningar.
stada_cache <- function(cachemapp = .cachemapp(), jobb_dagar = 7, visning_dagar = 30, nu = Sys.time()) {
  gammal <- function(dir, dagar) as.numeric(difftime(nu, .senast_andrad(dir), units = "days")) > dagar
  bort <- function(dir) unlink(dir, recursive = TRUE) == 0 && !dir.exists(dir)

  n_jobb <- 0L
  mapp <- .jobbmapp(cachemapp)
  for (id in list.dirs(mapp, full.names = FALSE, recursive = FALSE)) {
    dir <- file.path(mapp, id)
    if (!gammal(dir, jobb_dagar)) next
    s <- tryCatch(jobb_lage(id, mapp), error = function(e) NULL)
    if (!is.null(s) && identical(s$tillstand, "pagar")) next
    if (bort(dir)) n_jobb <- n_jobb + 1L
  }

  n_visning <- 0L
  visningar <- file.path(cachemapp, "forhandsvisning")
  for (dir in list.dirs(visningar, full.names = TRUE, recursive = FALSE)) {
    if (gammal(dir, visning_dagar) && bort(dir)) n_visning <- n_visning + 1L
  }
  list(jobb = n_jobb, forhandsvisningar = n_visning)
}
