#!/bin/bash
# Validation des tests unitaires du module partagé sur l'hôte macOS (sans simulateur).
# Compile la partie pure de iWorkoutShared (sans HealthKit/WeatherKit) pour macOS
# puis exécute les tests Swift Testing de Tests/iWorkoutSharedTests.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/.host-tests"
rm -rf "$OUT"
mkdir -p "$OUT"

# Chemins de l'environnement de build (Xcode 27 partiel + CommandLineTools).
XCODE_DIR="/Applications/Xcode.app/Contents/Developer"
TC="$XCODE_DIR/Toolchains/XcodeDefault.xctoolchain"
SC="$TC/usr/bin/swiftc"
SDK="$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX*.sdk | sort -V | tail -1)"
TESTING_FW="/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
TESTING_INTEROP_LIB="/Library/Developer/CommandLineTools/Library/Developer/usr/lib"
TEST_PLUGIN_PATH="$TC/usr/lib/swift/host/plugins/testing"

if [ ! -x "$SC" ]; then
    echo "ERREUR : swiftc introuvable dans $TC" >&2
    exit 1
fi

# Sous-ensembles du module compilables sur macOS (HealthKit seul, pour HealthKitSafeUnits).
# Les fichiers purs hors des dossiers listés sont ajoutés explicitement ci-dessous ;
# les services (Location/Compass/Weather) ne sont couverts que par compile-check.sh.
SOURCES="$(find "$ROOT/Shared/Models" "$ROOT/Shared/Metrics" "$ROOT/Shared/Formats" "$ROOT/Shared/Store" "$ROOT/Shared/GPS" "$ROOT/Shared/Export" "$ROOT/Shared/Demo" -name '*.swift' 2>/dev/null)"
SOURCES="$SOURCES $ROOT/Shared/Engine/WorkoutState.swift"
# Conversions d'unités HealthKit sûres (import HealthKit : disponible sur macOS).
SOURCES="$SOURCES $ROOT/Shared/Engine/HealthKitSafeUnits.swift"
SOURCES="$SOURCES $ROOT/Shared/Compass/HeadingTracker.swift"
SOURCES="$SOURCES $ROOT/Shared/Weather/WeatherPresentation.swift"
# Météo historique Open-Meteo : fichier pur Foundation (testable sur hôte).
SOURCES="$SOURCES $ROOT/Shared/Weather/ArchiveWeatherService.swift"
# Sync : fichiers purs (le coordinateur importe WatchConnectivity, iOS/watchOS uniquement).
SOURCES="$SOURCES $ROOT/Shared/Sync/SyncMessage.swift"
SOURCES="$SOURCES $ROOT/Shared/Sync/SyncChunker.swift"
SOURCES="$SOURCES $ROOT/Shared/Sync/SessionConflictResolver.swift"
if [ -z "$SOURCES" ]; then
    echo "ERREUR : aucun fichier source pur trouvé dans Shared/" >&2
    exit 1
fi

echo "→ Compilation du module iWorkoutShared (cible macOS hôte)…"
# -DDEBUG : les fixtures de vérification (#if DEBUG, isolées des builds Release)
# sont compilées et testables sur l'hôte.
# shellcheck disable=SC2086
"$SC" -sdk "$SDK" -DDEBUG $SOURCES \
    -emit-module -emit-library -module-name iWorkoutShared \
    -emit-module-path "$OUT/iWorkoutShared.swiftmodule" \
    -o "$OUT/libiWorkoutShared.dylib"

cat > "$OUT/TestRunner.swift" <<'EOF'
import Foundation
import Testing

@main struct TestRunner {
    static func main() async {
        let code: Int32 = await __swiftPMEntryPoint()
        exit(code)
    }
}
EOF

echo "→ Compilation des tests (Swift Testing)…"
TEST_SOURCES="$(find "$ROOT/Tests/iWorkoutSharedTests" -name '*.swift')"
# -DDEBUG : les tests des fixtures (#if DEBUG) sont compilés comme le module.
# shellcheck disable=SC2086
"$SC" -sdk "$SDK" -DDEBUG -F "$TESTING_FW" \
    -plugin-path "$TEST_PLUGIN_PATH" \
    $TEST_SOURCES "$OUT/TestRunner.swift" \
    -I "$OUT" -L "$OUT" -liWorkoutShared \
    -Xlinker -rpath -Xlinker "$TESTING_FW" \
    -Xlinker -rpath -Xlinker "$TESTING_INTEROP_LIB" \
    -Xlinker -rpath -Xlinker "$OUT" \
    -o "$OUT/iworkout-shared-tests"

echo "→ Exécution des tests…"
"$OUT/iworkout-shared-tests"
