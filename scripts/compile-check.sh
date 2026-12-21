#!/bin/bash
# Vérification de compilation de l'ensemble du code sans xcodebuild.
# Compile chaque cible avec swiftc direct vers les SDKs simulateur :
#   - iWorkoutShared (framework) pour iOS 17 et watchOS 10
#   - app iOS (exécutable) pour le simulateur iOS
#   - extension watchOS (exécutable) pour le simulateur watchOS
# Mode langage Swift 6 strict, comme dans le projet Xcode.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/.host-tests/compile"
rm -rf "$OUT"
mkdir -p "$OUT/ios" "$OUT/watch"

DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
TC="$DEVELOPER_DIR/Toolchains/XcodeDefault.xctoolchain"
SC="$TC/usr/bin/swiftc"
IOS_SDK="$DEVELOPER_DIR/Platforms/iPhoneSimulator.platform/Developer/SDKs/iPhoneSimulator.sdk"
WATCH_SDK="$DEVELOPER_DIR/Platforms/WatchSimulator.platform/Developer/SDKs/WatchSimulator.sdk"

if [ ! -x "$SC" ]; then
    echo "ERREUR : swiftc introuvable dans $TC" >&2
    exit 1
fi

SHARED_SOURCES="$(find "$ROOT/Shared" -name '*.swift')"

echo "→ iWorkoutShared.framework (simulateur iOS 17)…"
# shellcheck disable=SC2086
"$SC" -sdk "$IOS_SDK" -target arm64-apple-ios17.0-simulator -swift-version 6 \
    $SHARED_SOURCES \
    -emit-module -emit-library -module-name iWorkoutShared \
    -emit-module-path "$OUT/ios/iWorkoutShared.swiftmodule" \
    -o "$OUT/ios/libiWorkoutShared.dylib"

echo "→ iWorkoutShared.framework (simulateur watchOS 10)…"
# shellcheck disable=SC2086
"$SC" -sdk "$WATCH_SDK" -target arm64-apple-watchos10.0-simulator -swift-version 6 \
    $SHARED_SOURCES \
    -emit-module -emit-library -module-name iWorkoutShared \
    -emit-module-path "$OUT/watch/iWorkoutShared.swiftmodule" \
    -o "$OUT/watch/libiWorkoutShared.dylib"

echo "→ Application iOS (exécutable simulateur)…"
IOS_SOURCES="$(find "$ROOT/iOS" -name '*.swift')"
# shellcheck disable=SC2086
"$SC" -sdk "$IOS_SDK" -target arm64-apple-ios17.0-simulator -swift-version 6 \
    $IOS_SOURCES \
    -I "$OUT/ios" -L "$OUT/ios" -liWorkoutShared \
    -o "$OUT/ios/iworkout-ios-app"

echo "→ Extension watchOS (exécutable simulateur)…"
WATCH_SOURCES="$(find "$ROOT/Watch/WatchAppExtension" -name '*.swift')"
# shellcheck disable=SC2086
"$SC" -sdk "$WATCH_SDK" -target arm64-apple-watchos10.0-simulator -swift-version 6 \
    $WATCH_SOURCES \
    -I "$OUT/watch" -L "$OUT/watch" -liWorkoutShared \
    -o "$OUT/watch/iworkout-watch-app"

echo "✓ Compilation réussie : framework iOS + watchOS, app iOS, extension watchOS."
