#!/bin/bash
# Déploiement d'iWorkout sur appareils physiques (iPhone + Apple Watch jumelée).
# Procédure unique : audit d'environnement, build signé, installation, lancement.
# Aucune désinstallation : l'installation remplace l'app SUR PLACE (même bundle ID),
# les données de l'app et la confiance développeur existantes sont conservées.
# Le certificat de signature est comparé au build précédent : tout changement
# déclenche un avertissement explicite (re-confiance développeur requise).
# Aucun UDID ni chemin codés en dur : les appareils sont détectés via devicectl.
# Prérequis : Xcode complet, compte Apple connecté dans Xcode, iPhone appairé
# (mode développeur activé), montre éveillée et déverrouillée pour l'installation.
# Usage :
#   ./scripts/deploy-devices.sh check    -> audit d'environnement uniquement
#   ./scripts/deploy-devices.sh build    -> build appareils (Release, signature auto)
#   ./scripts/deploy-devices.sh install  -> installation + lancement sur les appareils
#   ./scripts/deploy-devices.sh all      -> build + install + lancement
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCHEME_IOS="iWorkout"
SCHEME_WATCH="iWorkout-Watch"
BUNDLE_IOS="fr.belmokhtar.iworkout"
BUNDLE_WATCH="fr.belmokhtar.iworkout.watchapp"
# Release : code optimisé. En Debug, les calculs de l'app sont plusieurs fois plus lents.
CONFIG="Release"
DERIVED="$ROOT/.deploy-derived"
SIGNING_STATE="$ROOT/.deploy-signing-state"
LOCK_DIR="$ROOT/.deploy-lock"
MODE="${1:-check}"

banner() {
    printf '\n=== %s ===\n' "$1"
}

fail() {
    printf '\nERREUR : %s\n' "$1" >&2
    exit 1
}

# Verrou anti-concurrence (mkdir atomique) : un seul build/déploiement à la fois
# sur ce working tree. Des compilations concurrentes mélangent les révisions et
# corrompent l'état incrémental (observé le 20/12 entre deux correctives).
# Un verrou de plus de 2 h est considéré orphan et repris avec avertissement.
acquire_lock() {
    local holder_age=0 acquired=0
    if mkdir "$LOCK_DIR" 2>/dev/null; then
        acquired=1
    else
        holder_age=$(( $(date +%s) - $(stat -f %m "$LOCK_DIR" 2>/dev/null || echo 0) ))
        if [ "$holder_age" -gt 7200 ]; then
            echo "AVERTISSEMENT : verrou stale (ancienneté ${holder_age}s > 7200s) pris en charge."
            rm -rf "$LOCK_DIR"
            if mkdir "$LOCK_DIR" 2>/dev/null; then
                acquired=1
            fi
        fi
    fi
    if [ "$acquired" -eq 1 ]; then
        printf 'pid=%s\ndemarré=%s\n' "$$" "$(date '+%Y-%m-%d %H:%M:%S')" > "$LOCK_DIR/info.txt"
        trap 'rm -rf "$LOCK_DIR"' EXIT
        return 0
    fi
    fail "un autre build/déploiement est déjà en cours sur ce working tree (verrou $LOCK_DIR) ; attendez sa fin, ou supprimez le dossier si le processus est terminé."
}

require_xcode() {
    if xcodebuild -version >/dev/null 2>&1; then
        return 0
    fi
    fail "xcodebuild inopérant. Installez un Xcode COMPLET (Mac App Store ou developer.apple.com), puis : sudo xcode-select -s /Applications/Xcode.app/Contents/Developer && sudo xcodebuild -license accept"
}

# Retourne l'identifiant devicectl du premier appareil physique appairé et
# démarré du type donné ("iPhone" ou "appleWatch") ; vide sinon.
fetch_device_id() {
    local device_type="$1"
    local json_file device_id=""
    json_file="$(mktemp /tmp/iworkout-devices.XXXXXX.json)"
    if xcrun devicectl list devices --json-output "$json_file" >/dev/null 2>&1; then
        device_id="$(python3 - "$json_file" "$device_type" <<'EOF'
import json, sys
data = json.load(open(sys.argv[1]))
wanted = sys.argv[2]
for device in data["result"]["devices"]:
    hardware = device.get("properties", {}).get("hardware", {})
    connection = device.get("properties", {}).get("connection", {})
    software = device.get("deviceProperties", {})
    if hardware.get("deviceType") != wanted:
        continue
    if hardware.get("fidelity") != "physical":
        continue
    if connection.get("pairingState") != "paired":
        continue
    if software.get("bootState") != "booted":
        continue
    print(device["identifier"])
    break
EOF
)"
    fi
    rm -f "$json_file"
    printf '%s' "$device_id"
}

# Vérifie la date d'expiration du profil embarqué dans un bundle ; avertit si < 3 jours.
check_profile_expiration() {
    local bundle_path="$1"
    local profile="$bundle_path/embedded.mobileprovision"
    if [ ! -f "$profile" ]; then
        echo "AVERTISSEMENT : aucun embedded.mobileprovision dans $(basename "$bundle_path")"
        return 0
    fi
    local decoded expiry=""
    decoded="$(mktemp /tmp/iworkout-profile.XXXXXX.plist)"
    if security cms -D -i "$profile" > "$decoded" 2>/dev/null; then
        expiry="$(plutil -p "$decoded" | awk '/"ExpirationDate"/ {print $3, $4, $5}')"
    fi
    rm -f "$decoded"
    if [ -z "$expiry" ]; then
        echo "AVERTISSEMENT : aucune date d'expiration lisible dans le profil de $(basename "$bundle_path")"
        return 0
    fi
    local expiry_epoch days_left
    expiry_epoch="$(date -j -f "%Y-%m-%d %H:%M:%S %z" "$expiry" +%s 2>/dev/null || true)"
    if [ -n "$expiry_epoch" ]; then
        days_left=$(( (expiry_epoch - $(date +%s)) / 86400 ))
        if [ "$days_left" -lt 3 ]; then
            echo "AVERTISSEMENT : profil de $(basename "$bundle_path") expire dans ${days_left} jour(s) (${expiry}) — reconstruire avant expiration."
        else
            echo "Profil de $(basename "$bundle_path") valide jusqu'au ${expiry}."
        fi
    fi
    return 0
}

# Capture l'empreinte de signature d'un bundle (certificat, team, bundle ID,
# profil) et la compare à celle du build précédent. Toute variation de
# certificat ou de team signifie que l'iPhone demandera une re-confiance du
# développeur ; un simple renouvellement de profil est signalé à titre
# informatif. L'état est conservé dans .deploy-signing-state/ (hors Git).
check_signing_stability() {
    local label="$1"
    local bundle_path="$2"
    local state_file="$SIGNING_STATE/$label.txt"
    local current previous="" changed
    mkdir -p "$SIGNING_STATE"
    current="$(python3 "$ROOT/scripts/signing-fingerprint.py" "$bundle_path")" || {
        echo "AVERTISSEMENT : extraction de l'empreinte de signature impossible pour $label."
        return 0
    }
    if [ -f "$state_file" ]; then
        previous="$(cat "$state_file")"
    fi
    printf '%s\n' "$current" > "$state_file"
    if [ -z "$previous" ]; then
        echo "Empreinte de signature $label enregistrée (premier build)."
        return 0
    fi
    changed="$(diff <(printf '%s\n' "$previous") <(printf '%s\n' "$current") || true)"
    if [ -z "$changed" ]; then
        echo "Signature $label stable depuis le build précédent (certificat, team, bundle ID, profil)."
        return 0
    fi
    echo "ATTENTION : la signature $label a CHANGÉ depuis le build précédent :"
    printf '%s\n' "$changed"
    if printf '%s\n' "$changed" | grep -qE "^[<>] (signing_cert_sha1|team_id)="; then
        echo "→ Identité de signature modifiée : re-confiance du développeur REQUISE sur l'iPhone"
        echo "  (Réglages → Général → VPN et gestion des appareils → Faire confiance)."
    elif printf '%s\n' "$changed" | grep -qE "^[<>] profile_uuid="; then
        echo "→ Nouveau profil de provisioning (renouvellement automatique, certificat inchangé)."
    fi
    return 0
}

# L'app iPhone ne doit contenir qu'UNE app de montre, dans Watch/. Une ancienne copie
# restée dans PlugIns/ (même bundle ID, build antérieur) a été livrée le 25/12.
check_single_watch_app() {
    local app_bundle="$1"
    local found
    found="$(cd "$app_bundle" && find . -mindepth 1 -type d -name '*.app' -prune | sort)"
    if [ "$found" != "./Watch/iWorkout.app" ]; then
        fail "apps embarquées inattendues dans $app_bundle (attendu : ./Watch/iWorkout.app seul) : ${found:-aucune}. Relancez ./scripts/deploy-devices.sh build"
    fi
    echo "Une seule app de montre embarquée : Watch/iWorkout.app"
}

stage_check() {
    banner "AUDIT ENVIRONNEMENT"
    if xcodebuild -version >/dev/null 2>&1; then
        xcodebuild -version
        echo "--- SDKs ---"
        xcodebuild -showsdks 2>/dev/null | grep -E "iOS|watchOS" || true
    else
        echo "xcodebuild inopérant : Xcode complet absent ou developer directory = CommandLineTools."
        echo "Action requise : installer Xcode complet, puis sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
    fi
    echo "--- Identités de signature ---"
    if security find-identity -v -p codesigning | grep -q "Apple Development"; then
        security find-identity -v -p codesigning
    else
        echo "AUCUNE identité 'Apple Development' valide : connectez le compte Apple dans Xcode (Comptes) et laissez générer le certificat."
    fi
    echo "--- Appareils (devicectl) ---"
    xcrun devicectl list devices 2>&1 || echo "(devicectl indisponible)"
}

stage_build() {
    require_xcode
    banner "GÉNÉRATION DU PROJET (xcodegen)"
    xcodegen generate || fail "xcodegen generate a échoué (source de vérité : project.yml)."

    # La montre reçoit l'icône choisie sur l'iPhone.
    local watch_icon
    watch_icon="$("$ROOT/scripts/watch-icon.sh" "$(fetch_device_id iPhone)")"
    echo "Icône de la montre : $watch_icon"

    # Xcode n'efface pas ce qui n'est plus embarqué : on repart d'un bundle iOS neuf.
    rm -rf "$DERIVED/Build/Products/$CONFIG-iphoneos/iWorkout.app"
    # Index de liens parfois périmé après l'ajout d'un type partagé : « Undefined symbols ». Xcode le recrée.
    rm -rf "$DERIVED/Build/Intermediates.noindex/EagerLinkingTBDs"

    banner "BUILD iOS ($SCHEME_IOS, $CONFIG, signature automatique)"
    xcodebuild \
        -project "$ROOT/iWorkout.xcodeproj" \
        -scheme "$SCHEME_IOS" \
        -configuration "$CONFIG" \
        -destination "generic/platform=iOS" \
        -derivedDataPath "$DERIVED" \
        -allowProvisioningUpdates \
        WATCH_ICON="$watch_icon" \
        IW_ADMIN=YES \
        build || fail "build iOS échoué : vérifier les erreurs de signature (team, entitlements) dans la sortie ci-dessus."

    banner "BUILD watchOS ($SCHEME_WATCH, $CONFIG, signature automatique)"
    xcodebuild \
        -project "$ROOT/iWorkout.xcodeproj" \
        -scheme "$SCHEME_WATCH" \
        -configuration "$CONFIG" \
        -destination "generic/platform=watchOS" \
        -derivedDataPath "$DERIVED" \
        -allowProvisioningUpdates \
        WATCH_ICON="$watch_icon" \
        build || fail "build watchOS échoué : vérifier les erreurs de signature (team, entitlements) dans la sortie ci-dessus."

    local app_bundle watch_standalone watch_embedded
    app_bundle="$DERIVED/Build/Products/$CONFIG-iphoneos/iWorkout.app"
    watch_standalone="$DERIVED/Build/Products/$CONFIG-watchos/iWorkout.app"
    watch_embedded="$app_bundle/Watch/iWorkout.app"
    [ -d "$app_bundle" ] || fail "bundle iOS absent : $app_bundle"
    [ -d "$watch_standalone" ] || fail "bundle watch autonome absent : $watch_standalone"
    [ -d "$watch_embedded" ] || fail "compagnon watch absent de Watch/ dans le bundle iOS : $watch_embedded"

    check_single_watch_app "$app_bundle"

    banner "VÉRIFICATION DES SIGNATURES"
    codesign --verify --deep --strict "$app_bundle" || fail "signature du bundle iOS invalide : $app_bundle"
    codesign --verify --deep --strict "$watch_standalone" || fail "signature du bundle watch invalide : $watch_standalone"
    echo "Signature OK : $app_bundle"
    echo "Signature OK : $watch_standalone"
    check_profile_expiration "$app_bundle"
    check_profile_expiration "$watch_standalone"

    banner "STABILITÉ DE LA SIGNATURE (comparaison au build précédent)"
    check_signing_stability ios "$app_bundle"
    check_signing_stability watch "$watch_standalone"

    banner "BUILD OK"
    echo "iOS : $app_bundle (compagnon embarqué : $watch_embedded)"
    echo "Watch : $watch_standalone"
}

# Signale si l'installation à venir est une mise à jour sur place (app déjà
# présente : données et profils conservés) ou une installation fraîche.
# Aucune désinstallation n'est effectuée en amont.
note_install_mode() {
    local device_id="$1"
    local bundle_id="$2"
    local label="$3"
    # Lue en entier avant la recherche : « grep -q » fermerait le tube trop tôt, et pipefail ferait croire l'app absente.
    local apps
    if ! apps=$(xcrun devicectl device info apps --device "$device_id" 2>/dev/null); then
        echo "Présence de l'app non vérifiée sur $label : liste des apps illisible."
    elif grep -q "$bundle_id" <<<"$apps"; then
        echo "Mise à jour sur place de $label : les données de l'app et la confiance existantes sont conservées."
    else
        echo "Installation fraîche de $label (app absente de l'appareil)."
    fi
}

# Installe le bundle sur l'appareil avec une seule relance (tunnel Mac↔montre capricieux).
install_with_retry() {
    local device_id="$1"
    local bundle_path="$2"
    local label="$3"
    if xcrun devicectl device install app --device "$device_id" --timeout 240 "$bundle_path"; then
        return 0
    fi
    echo "Première tentative d'installation échouée sur $label : nouvelle tentative (montre éveillée et déverrouillée ?)…"
    xcrun devicectl device install app --device "$device_id" --timeout 240 "$bundle_path"
}

stage_install() {
    require_xcode
    banner "DÉTECTION DES APPAREILS"
    xcrun devicectl list devices
    local iphone_id watch_id
    iphone_id="$(fetch_device_id iPhone)"
    watch_id="$(fetch_device_id appleWatch)"
    if [ -z "$iphone_id" ]; then
        fail "aucun iPhone physique appairé et démarré détecté (branchez le câble USB, accordez la confiance, activez le mode développeur)."
    fi
    if [ -z "$watch_id" ]; then
        fail "aucune Apple Watch appairée et démarrée détectée (montre éveillée, déverrouillée, proche de l'iPhone appairé au Mac)."
    fi
    echo "iPhone : $iphone_id"
    echo "Watch  : $watch_id"

    local app_bundle watch_standalone
    app_bundle="$DERIVED/Build/Products/$CONFIG-iphoneos/iWorkout.app"
    watch_standalone="$DERIVED/Build/Products/$CONFIG-watchos/iWorkout.app"
    [ -d "$app_bundle" ] || fail "bundle iOS absent : lancez d'abord ./scripts/deploy-devices.sh build"
    [ -d "$watch_standalone" ] || fail "bundle watch absent : lancez d'abord ./scripts/deploy-devices.sh build"
    check_single_watch_app "$app_bundle"

    banner "INSTALLATION SUR L'IPHONE ($iphone_id)"
    note_install_mode "$iphone_id" "$BUNDLE_IOS" "l'iPhone"
    install_with_retry "$iphone_id" "$app_bundle" "l'iPhone" || fail "installation iPhone échouée après 2 tentatives."
    if xcrun devicectl device info apps --device "$iphone_id" | grep -q "$BUNDLE_IOS"; then
        echo "App iOS présente sur l'appareil."
    else
        fail "app iOS absente de la liste des apps après installation."
    fi

    banner "INSTALLATION SUR L'APPLE WATCH ($watch_id)"
    note_install_mode "$watch_id" "$BUNDLE_WATCH" "la montre"
    install_with_retry "$watch_id" "$watch_standalone" "la montre" || fail "installation montre échouée après 2 tentatives (montre éveillée et déverrouillée obligatoire)."
    if xcrun devicectl device info apps --device "$watch_id" | grep -q "$BUNDLE_WATCH"; then
        echo "App watch présente sur l'appareil."
    else
        fail "app watch absente de la liste des apps après installation."
    fi

    # Version de référence pour le renouvellement des 7 jours (scripts/renew-signature.py).
    /usr/bin/python3 "$ROOT/scripts/renew-signature.py" save \
        || echo "AVERTISSEMENT : version non gardée, le renouvellement automatique ne la connaît pas."

    banner "LANCEMENT"
    xcrun devicectl device process launch --device "$iphone_id" "$BUNDLE_IOS" \
        || echo "warning : lancement CLI iOS non confirmé (l'icône reste sur l'écran d'accueil)."
    xcrun devicectl device process launch --device "$watch_id" "$BUNDLE_WATCH" \
        || echo "warning : lancement CLI watch non confirmé (tapez sur l'icône sur la montre)."

    banner "DÉPLOIEMENT TERMINÉ"
    echo "Vérifiez visuellement : app iOS ouverte sur l'iPhone, app iWorkout visible et lancée sur la montre."
}

acquire_lock

case "$MODE" in
    check)
        stage_check
        ;;
    build)
        stage_build
        ;;
    install)
        stage_install
        ;;
    all)
        stage_build
        stage_install
        ;;
    *)
        fail "mode inconnu : $MODE (check | build | install | all)"
        ;;
esac
