@echo off
rem Dubbelklicka for att starta redigeringsverktyget for fiskkartor.
rem Filen hittar den senaste Rscript.exe och laser in verktyg\starta-redigering.R med source().
rem Inga goto eller call med etiketter: de kan sluta fungera i en fil med UTF-8 och chcp 65001.
chcp 65001 >nul
setlocal
cd /d "%~dp0"

rem Kopierad till skrivbordet? Då hittas inte startskriptet.
if not exist "%~dp0verktyg\starta-redigering.R" (
  echo Startfilen måste ligga i mappen fiskkartor. Skapa en genväg till den i stället.
  pause
  exit /b 1
)

rem R ligger sallan i PATH. FISKKARTOR_R_ROT byter mapparna som genomsoks (anvands av testet i CI).
set "FK_ROT1=%ProgramFiles%\R"
set "FK_ROT2=%LOCALAPPDATA%\Programs\R"
if defined FISKKARTOR_R_ROT set "FK_ROT1=%FISKKARTOR_R_ROT%"
if defined FISKKARTOR_R_ROT set "FK_ROT2="

rem Versionsmapparna (R-4.9.0, R-4.10.0) sorteras som versionsnummer, inte i bokstavsordning.
set "RSCRIPT="
for /f "usebackq delims=" %%I in (`powershell -NoProfile -ExecutionPolicy Bypass -Command "$r = @($env:FK_ROT1, $env:FK_ROT2) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }; $c = foreach ($x in $r) { Get-ChildItem -LiteralPath $x -Directory -Filter 'R-*' -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^R-\d+\.\d+' -and (Test-Path -LiteralPath (Join-Path $_.FullName 'bin\Rscript.exe')) } }; $s = @($c) | Where-Object { $_ } | Sort-Object { [version]($_.Name -replace '^R-(\d+(\.\d+)*).*$', '$1') } | Select-Object -Last 1; if ($s) { Join-Path $s.FullName 'bin\Rscript.exe' }"`) do set "RSCRIPT=%%I"

if not defined RSCRIPT (
  echo Hittar inte R. Installera R från https://cran.r-project.org och försök igen.
  if /i not "%~1"=="--kontroll" pause
  exit /b 1
)

if /i "%~1"=="--kontroll" echo %RSCRIPT%& exit /b 0

rem Skriptet lases in med source(), som stanger filen innan koden kors. Kor Rscript filen direkt halls
rem den oppen medan verktyget kor, och da kan Windows inte byta ut den nar verktyget hamtar en ny version.
rem Resten star i ett block som cmd laser in i sin helhet: byts den har filen ut medan verktyget kor,
rem laser cmd aldrig vidare i den nya filen.
set "FISKKARTOR_START=%~dp0verktyg\starta-redigering.R"
(
  "%RSCRIPT%" -e "source(Sys.getenv('FISKKARTOR_START'), encoding = 'UTF-8')"
  if errorlevel 1 (
    echo.
    echo Något gick fel. Läs meddelandena ovan, rätta felet och dubbelklicka på filen igen.
    pause
    exit /b 1
  )
  exit /b 0
)
