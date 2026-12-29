#!/bin/bash
# Nom de l'icône choisie sur l'iPhone, à passer à xcodebuild : WATCH_ICON="$(scripts/watch-icon.sh [iPhone])".
# Un iPhone qui sort de veille ne répond pas tout de suite : plusieurs essais, puis le dernier choix connu.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KNOWN="$ROOT/.deploy-icon"
folder="$(mktemp -d)"; trap 'rm -rf "$folder"' EXIT

# Tout iPhone physique jumelé, même s'il n'est pas encore annoncé comme démarré.
find_iphone() {
    xcrun devicectl list devices --json-output "$folder/devices.json" >/dev/null 2>&1 || return 0
    /usr/bin/python3 - "$folder/devices.json" <<'PY'
import json, sys
for device in json.load(open(sys.argv[1]))["result"]["devices"]:
    properties = device.get("properties", {})
    hardware = properties.get("hardware", {})
    if hardware.get("deviceType") == "iPhone" and hardware.get("fidelity") == "physical" and properties.get("connection", {}).get("pairingState") == "paired":
        print(device["identifier"])
        break
PY
}

catalog() {
    if [ "$1" = "Sentier" ]; then echo AppIcon
    elif [ -n "$1" ] && [ -d "$ROOT/AppIcons.xcassets/AppIcon-$1.appiconset" ]; then echo "AppIcon-$1"
    fi
}

for attempt in 1 2 3 4 5 6; do
    device="${1:-$(find_iphone)}"
    if [ -n "$device" ] && xcrun devicectl device copy from --device "$device" --domain-type appDataContainer \
        --domain-identifier fr.belmokhtar.iworkout --source "Library/Application Support/iWorkout/app-icon.txt" \
        --destination "$folder/app-icon.txt" --timeout 20 >/dev/null 2>&1; then
        name="$(tr -cd 'A-Za-z0-9' < "$folder/app-icon.txt")"
        icon="$(catalog "$name")"
        if [ -n "$icon" ]; then echo "$name" > "$KNOWN"; echo "$icon"; exit 0; fi
    fi
    [ "$attempt" = 6 ] || sleep 5
done
icon="$(catalog "$(cat "$KNOWN" 2>/dev/null)")"
if [ -n "$icon" ]; then echo "iPhone injoignable : la montre garde le dernier choix connu ($icon)." >&2; echo "$icon"
else echo "Icône de l'iPhone illisible : la montre prend Sentier." >&2; echo AppIcon; fi
