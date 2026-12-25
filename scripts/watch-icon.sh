#!/bin/bash
# Nom de l'icône choisie sur l'iPhone, à passer à xcodebuild : WATCH_ICON="$(scripts/watch-icon.sh <iPhone>)".
# iPhone injoignable ou choix inconnu : AppIcon (Sentier), avec un avertissement.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
folder="$(mktemp -d)"; trap 'rm -rf "$folder"' EXIT
name=""
if [ -n "${1:-}" ] && xcrun devicectl device copy from --device "$1" --domain-type appDataContainer \
    --domain-identifier fr.belmokhtar.iworkout --source "Library/Application Support/iWorkout/app-icon.txt" \
    --destination "$folder/app-icon.txt" --timeout 60 >/dev/null 2>&1; then
    name="$(tr -cd 'A-Za-z0-9' < "$folder/app-icon.txt")"
fi
if [ "$name" = "Sentier" ]; then echo AppIcon
elif [ -n "$name" ] && [ -d "$ROOT/AppIcons.xcassets/AppIcon-$name.appiconset" ]; then echo "AppIcon-$name"
else echo "Icône de l'iPhone illisible : la montre garde Sentier." >&2; echo AppIcon; fi
