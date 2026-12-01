# Datorns egen mappdialog, för Bläddra-knapparna i Inställningar, och datorns filfönster för att välja
# rasterfiler. En webbsida får inte veta var en mapp eller fil ligger på datorn, så servern (som kör på
# samma dator) öppnar dialogen och svarar med sökvägen.
# Dialogen blockerar servern tills den stängs; det är bara användaren själv som anropar den.

# Sant där verktyget kan öppna en mappdialog: Windows (PowerShell, annars R:s choose.dir) och macOS
# (osascript). Inte på Linux, där testmiljön och CI kör: där visas ingen Bläddra-knapp.
.mappdialog_finns <- function() {
  if (identical(.Platform$OS.type, "windows")) return(TRUE)
  identical(Sys.info()[["sysname"]], "Darwin") && nzchar(Sys.which("osascript"))
}

#' Öppnar datorns mappdialog och svarar med den valda mappen (med `/`), eller NA om man avbryter.
#' `start` är mappen dialogen börjar i, om den finns.
valj_mapp <- function(start = NA_character_, rubrik = "Välj en mapp") {
  if (!.mappdialog_finns()) {
    stop("Mappdialogen finns bara på Windows och macOS. Skriv sökvägen i rutan.", call. = FALSE)
  }
  if (length(start) != 1 || is.na(start) || !dir.exists(start)) start <- NA_character_
  if (!is.na(start)) start <- normalizePath(start, winslash = "\\", mustWork = FALSE)
  svar <- if (identical(.Platform$OS.type, "windows")) .valj_mapp_windows(start, rubrik) else
    .valj_mapp_mac(start, rubrik)
  .mappsvar(svar)
}

# Tom text eller NA betyder att man avbröt. Annars snedstreck framåt och inget avslutande snedstreck
# (osascript slutar mappar med /), utom i en enhetsrot som C:/ eller /.
.mappsvar <- function(x) {
  if (!length(x) || is.na(x[1])) return(NA_character_)
  x <- trimws(x[1])
  if (!nzchar(x)) return(NA_character_)
  x <- gsub("\\", "/", x, fixed = TRUE)
  if (nchar(x) > 1 && !grepl("^[A-Za-z]:/$", x)) x <- sub("/+$", "", x)
  x
}

# PowerShell-skriptet för Windows. Rubriken och startmappen kommer in som base64 av UTF-8-JSON och
# sökvägen går ut som base64 av UTF-8, och själva skriptet skickas med -EncodedCommand: hela
# kommandoraden är ASCII, så å, ä och ö i sökvägar och användarnamn klarar sig oavsett teckentabell.
# Ett osynligt ägarfönster med TopMost gör att dialogen hamnar framför webbläsaren.
.mappdialog_ps <- function(start, rubrik) {
  indata <- jsonlite::base64_enc(charToRaw(enc2utf8(as.character(
    jsonlite::toJSON(list(rubrik = rubrik, start = if (is.na(start)) "" else start), auto_unbox = TRUE)
  ))))
  indata <- gsub("[\r\n]", "", indata)
  paste(
    "$ErrorActionPreference = 'Stop'",
    "Add-Type -AssemblyName System.Windows.Forms",
    "[System.Windows.Forms.Application]::EnableVisualStyles()",
    sprintf("$a = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('%s')) | ConvertFrom-Json", indata),
    "$d = New-Object System.Windows.Forms.FolderBrowserDialog",
    "$d.Description = $a.rubrik",
    "$d.ShowNewFolderButton = $true",
    "if ($a.start) { $d.SelectedPath = $a.start }",
    "$f = New-Object System.Windows.Forms.Form",
    "$f.TopMost = $true",
    "$r = $d.ShowDialog($f)",
    "$f.Dispose()",
    "if ($r -eq [System.Windows.Forms.DialogResult]::OK) { [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($d.SelectedPath)) }",
    sep = "\n"
  )
}

.powershell <- function() {
  p <- file.path(Sys.getenv("SystemRoot", "C:/Windows"), "System32", "WindowsPowerShell", "v1.0", "powershell.exe")
  if (file.exists(p)) p else unname(Sys.which("powershell.exe"))
}

.valj_mapp_windows <- function(start, rubrik) {
  ps <- .powershell()
  if (nzchar(ps)) {
    kommando <- jsonlite::base64_enc(iconv(.mappdialog_ps(start, rubrik), "UTF-8", "UTF-16LE", toRaw = TRUE)[[1]])
    kommando <- gsub("[\r\n]", "", kommando)
    ut <- suppressWarnings(tryCatch(
      system2(ps, c("-NoProfile", "-NonInteractive", "-STA", "-ExecutionPolicy", "Bypass",
                    "-EncodedCommand", kommando), stdout = TRUE, stderr = FALSE),
      error = function(e) structure(character(0), status = 1L)
    ))
    status <- attr(ut, "status")
    if (is.null(status) || identical(as.integer(status), 0L)) {
      ut <- trimws(ut[nzchar(trimws(ut))])
      if (!length(ut)) return(NA_character_)
      s <- rawToChar(jsonlite::base64_dec(ut[length(ut)]))
      Encoding(s) <- "UTF-8"
      return(s)
    }
  }
  # Utan PowerShell (eller om det misslyckades): R:s egen dialog, som kan hamna bakom webbläsaren.
  utils::choose.dir(default = if (is.na(start)) "" else start, caption = rubrik)
}

# AppleScript; rubriken och startmappen skickas som argument (UTF-8 på macOS). Avbryt ger fel -128.
.valj_mapp_mac <- function(start, rubrik) {
  rader <- c(
    "on run argv",
    "activate",
    "if (count of argv) > 1 then",
    "set p to choose folder with prompt (item 1 of argv) default location (POSIX file (item 2 of argv))",
    "else",
    "set p to choose folder with prompt (item 1 of argv)",
    "end if",
    "return POSIX path of p",
    "end run"
  )
  arg <- c(as.vector(rbind("-e", shQuote(rader))), shQuote(rubrik), if (!is.na(start)) shQuote(start))
  ut <- suppressWarnings(system2("osascript", arg, stdout = TRUE, stderr = FALSE))
  status <- attr(ut, "status")
  if (!is.null(status) && !identical(as.integer(status), 0L)) return(NA_character_)
  ut <- ut[nzchar(ut)]
  if (!length(ut)) return(NA_character_)
  s <- ut[length(ut)]
  Encoding(s) <- "UTF-8"
  s
}

# ---- Filfönstret för rasterfiler ---------------------------------------------------------------------

#' Öppnar datorns filfönster för rasterfiler (.tif/.tiff) och svarar med de valda filernas sökvägar (med
#' `/`), eller character(0) om man avbryter. Med `flera` kan man välja flera filer i samma mapp. `start`
#' är mappen fönstret börjar i, om den finns. Filfönstret visar bara .tif och .tiff, men den som skriver
#' ett annat filnamn får det med; den som anropar sållar.
valj_filer <- function(start = NA_character_, rubrik = "Välj rasterfiler", flera = FALSE) {
  if (!.mappdialog_finns()) {
    stop("Filfönstret finns bara på Windows och macOS.", call. = FALSE)
  }
  if (length(start) != 1 || is.na(start) || !dir.exists(start)) start <- NA_character_
  if (!is.na(start)) start <- normalizePath(start, winslash = "\\", mustWork = FALSE)
  svar <- if (identical(.Platform$OS.type, "windows")) .valj_filer_windows(start, rubrik, isTRUE(flera)) else
    .valj_filer_mac(start, rubrik, isTRUE(flera))
  .filsvar(svar)
}

# Valda filer med snedstreck framåt; tomma rader bort.
.filsvar <- function(x) {
  x <- trimws(as.character(x))
  x <- x[!is.na(x) & nzchar(x)]
  unique(gsub("\\", "/", x, fixed = TRUE))
}

# PowerShell-skriptet för Windows, som .mappdialog_ps(): indata som base64 av UTF-8-JSON, och varje vald
# fil som en egen rad med base64 av UTF-8.
.fildialog_ps <- function(start, rubrik, flera) {
  indata <- jsonlite::base64_enc(charToRaw(enc2utf8(as.character(jsonlite::toJSON(
    list(rubrik = rubrik, start = if (is.na(start)) "" else start, flera = isTRUE(flera)), auto_unbox = TRUE
  )))))
  indata <- gsub("[\r\n]", "", indata)
  paste(
    "$ErrorActionPreference = 'Stop'",
    "Add-Type -AssemblyName System.Windows.Forms",
    "[System.Windows.Forms.Application]::EnableVisualStyles()",
    sprintf("$a = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('%s')) | ConvertFrom-Json", indata),
    "$d = New-Object System.Windows.Forms.OpenFileDialog",
    "$d.Title = $a.rubrik",
    "$d.Filter = 'Rasterfiler (*.tif, *.tiff)|*.tif;*.tiff'",
    "$d.Multiselect = [bool]$a.flera",
    "$d.CheckFileExists = $true",
    "if ($a.start) { $d.InitialDirectory = $a.start }",
    "$f = New-Object System.Windows.Forms.Form",
    "$f.TopMost = $true",
    "$r = $d.ShowDialog($f)",
    "$f.Dispose()",
    # En nätverksenhet (S:) skrivs om till sin serversökväg (//server/resurs), som är densamma på allas
    # datorer även när de har kopplat in resursen på olika bokstäver.
    "function Unc($n) {",
    "  try {",
    "    if ($n -match '^[A-Za-z]:') {",
    "      $k = Get-CimInstance -ClassName Win32_LogicalDisk -Filter (\"DeviceID='\" + $n.Substring(0, 2) + \"'\")",
    "      if ($k -and $k.DriveType -eq 4 -and $k.ProviderName) { return $k.ProviderName.TrimEnd('\\') + $n.Substring(2) }",
    "    }",
    "  } catch {}",
    "  return $n",
    "}",
    "if ($r -eq [System.Windows.Forms.DialogResult]::OK) { foreach ($n in $d.FileNames) { [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes((Unc $n))) } }",
    sep = "\n"
  )
}

.valj_filer_windows <- function(start, rubrik, flera) {
  ps <- .powershell()
  if (nzchar(ps)) {
    kommando <- jsonlite::base64_enc(iconv(.fildialog_ps(start, rubrik, flera), "UTF-8", "UTF-16LE", toRaw = TRUE)[[1]])
    kommando <- gsub("[\r\n]", "", kommando)
    ut <- suppressWarnings(tryCatch(
      system2(ps, c("-NoProfile", "-NonInteractive", "-STA", "-ExecutionPolicy", "Bypass",
                    "-EncodedCommand", kommando), stdout = TRUE, stderr = FALSE),
      error = function(e) structure(character(0), status = 1L)
    ))
    status <- attr(ut, "status")
    if (is.null(status) || identical(as.integer(status), 0L)) {
      ut <- trimws(ut[nzchar(trimws(ut))])
      ut <- ut[grepl("^[A-Za-z0-9+/=]+$", ut)]
      return(vapply(ut, function(b) {
        s <- rawToChar(jsonlite::base64_dec(b))
        Encoding(s) <- "UTF-8"
        s
      }, "", USE.NAMES = FALSE))
    }
  }
  # Utan PowerShell (eller om det misslyckades): R:s eget filfönster, som kan hamna bakom webbläsaren.
  utils::choose.files(default = if (is.na(start)) "" else paste0(start, "\\*.tif"), caption = rubrik, multi = flera,
                      filters = cbind("Rasterfiler (*.tif, *.tiff)", "*.tif;*.tiff"))
}

# AppleScript med rubriken, "1"/"0" för flera och startmappen som argument. Avbryt ger fel -128. Varje
# vald fil skrivs på en egen rad.
.valj_filer_mac <- function(start, rubrik, flera) {
  rader <- c(
    "on run argv",
    "activate",
    "set m to (item 2 of argv) is \"1\"",
    "if (count of argv) > 2 then",
    "set p to choose file with prompt (item 1 of argv) of type {\"public.tiff\"} default location (POSIX file (item 3 of argv)) multiple selections allowed m",
    "else",
    "set p to choose file with prompt (item 1 of argv) of type {\"public.tiff\"} multiple selections allowed m",
    "end if",
    "if class of p is not list then set p to {p}",
    "set ut to {}",
    "repeat with f in p",
    "set end of ut to POSIX path of f",
    "end repeat",
    "set AppleScript's text item delimiters to linefeed",
    "return ut as text",
    "end run"
  )
  arg <- c(as.vector(rbind("-e", shQuote(rader))), shQuote(rubrik), if (flera) "1" else "0",
           if (!is.na(start)) shQuote(start))
  ut <- suppressWarnings(system2("osascript", arg, stdout = TRUE, stderr = FALSE))
  status <- attr(ut, "status")
  if (!is.null(status) && !identical(as.integer(status), 0L)) return(character(0))
  ut <- ut[nzchar(ut)]
  Encoding(ut) <- "UTF-8"
  ut
}

# Rubriken i dialogen för varje fält i Inställningar.
.MAPPRUBRIK <- c(
  repo = "Välj mappen där du klonat fiskkartor (den med katalog/katalog.xlsx).",
  filrot = "Välj mappen där kartornas rasterfiler (.tif) ligger.",
  data = "Välj mappen för dataträdet. Den ska ligga utanför repot."
)
