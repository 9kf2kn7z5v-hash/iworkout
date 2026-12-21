#!/bin/sh
# Called after Info.plist processing and before code signing.
set -eu
plist="${TARGET_BUILD_DIR}/${INFOPLIST_PATH}"
revision=$(git -C "${SRCROOT}" rev-parse --short=12 HEAD 2>/dev/null || printf unknown)
if [ "$revision" != unknown ] && ! git -C "${SRCROOT}" diff --quiet HEAD -- 2>/dev/null; then
    revision="${revision}-dirty"
fi
/usr/libexec/PlistBuddy -c 'Delete :IWorkoutGitRevision' "$plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :IWorkoutGitRevision string $revision" "$plist"
