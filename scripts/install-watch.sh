#!/bin/zsh
# Réinstalle et relance l'app watch sur l'Apple Watch physique.
# L'installation depuis l'app Watch est bloquée (profil équipe gratuite
# sans plateforme watchOS) : ce script est le chemin fiable.
# Prérequis : montre éveillée et déverrouillée, à proximité du Mac.
# Usage : ./scripts/install-watch.sh
set -euo pipefail

DEVICE="00008301-489A79210E47402E"
APP=".deploy-derived/Build/Products/Release-watchos/iWorkout.app"

cd "$(dirname "$0")/.."

xcrun devicectl device install app --device "$DEVICE" --timeout 240 "$APP"
/usr/bin/python3 scripts/renew-signature.py save montre || echo "Version non gardée pour le renouvellement."
sleep 3
xcrun devicectl device process launch --device "$DEVICE" fr.belmokhtar.iworkout.watchapp
echo "App watch installée et lancée."
