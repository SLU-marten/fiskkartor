#!/bin/bash
# Dubbelklicka i Finder för att starta redigeringsverktyget för fiskkartor.
cd "$(dirname "$0")" || exit 1
export LANG="${LANG:-en_US.UTF-8}"

if command -v Rscript >/dev/null 2>&1; then
  RSCRIPT="$(command -v Rscript)"
elif [ -x "/Library/Frameworks/R.framework/Resources/bin/Rscript" ]; then
  RSCRIPT="/Library/Frameworks/R.framework/Resources/bin/Rscript"
else
  echo "Hittar inte R. Installera R från https://cran.r-project.org och försök igen."
  read -r -p "Tryck Retur för att stänga ... " _
  exit 1
fi

if [ "$1" = "--kontroll" ]; then
  echo "$RSCRIPT"
  exit 0
fi

"$RSCRIPT" "verktyg/starta-redigering.R"
if [ $? -ne 0 ]; then
  echo
  echo "Något gick fel. Läs meddelandena ovan, rätta felet och dubbelklicka på filen igen."
  read -r -p "Tryck Retur för att stänga ... " _
  exit 1
fi
