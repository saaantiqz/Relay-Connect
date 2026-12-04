#!/bin/bash
# Builds an unsigned Cider Remote IPA from this fork.
# Usage: bash build-cider.sh                 (build the latest code from GitHub)
#        bash build-cider.sh changes.zip     (same, plus drop in a zip of changed files)
set -euo pipefail

REPO="${CIDER_REPO:-https://github.com/saaantiqz/Cider-Remote-Connect}"
FIX_ZIP="${1:-}"
WORK="$HOME/Cider-Remote-build"

if [ -n "$FIX_ZIP" ] && [ ! -f "$FIX_ZIP" ]; then echo "Zip not found at $FIX_ZIP"; exit 1; fi

# 1. Get the source (fresh copy every run)
rm -rf "$WORK"
git clone --depth 1 "$REPO" "$WORK"
cd "$WORK"
git submodule update --init --recursive

# 2. Optionally drop in changed files from a zip
if [ -n "$FIX_ZIP" ]; then
  unzip -o -q "$FIX_ZIP"
fi

# 2b. Remove old files that newer code replaced (no-op once the repo is up to date)
for f in \
  "Cider Remote/Data/Queue.swift" \
  "Cider Remote/Components/ConditionalSheet.swift" \
  "Cider Remote/Components/LibraryRow.swift" \
  "Cider Remote/Components/LibraryTrackRow.swift" \
  "Cider Remote/Data/MusicObjects/Browser/BrowserTab.swift" \
  "Cider Remote/Data/MusicObjects/Browser/LibraryElement.swift" \
  "Cider Remote/Views/Browser/BrowserTabView.swift" \
  "Cider Remote/Views/Browser/BrowserView.swift" \
  "Cider Remote/Views/Browser/LibraryAlbumView.swift" \
  "Cider Remote/Views/Browser/LibraryPlaylistView.swift" \
  "Cider Remote/Views/Library/RecentlyAddedView.swift" \
  "Cider Remote/Data/Library/LibraryService.swift"; do
  rm -f "$f"
done
rmdir "Cider Remote/Views/Browser" "Cider Remote/Data/Library" 2>/dev/null || true

# 4. Build (unsigned) with a progress bar.
# The bar counts the app's own Swift files as Xcode compiles them.
# (singlefile mode makes Xcode log each file separately so we can count them)
# Everything Xcode prints still goes to build.log if you need it.
TOTAL=$(find "$WORK" -name '*.swift' -not -path '*/.git/*' | wc -l | tr -d ' ')
DONE=0
START=$SECONDS
SPIN='|/-\'

draw_bar() {
  local percent=$(( DONE * 100 / TOTAL ))
  [ "$percent" -gt 99 ] && percent=99          # 100% only once the build really finishes
  local filled=$(( percent * 40 / 100 ))
  local bar=$(printf '%*s' "$filled" '' | tr ' ' '#')
  printf '\r  Compiling [%-40s] %3d%%  (%d/%d files, %ds)  ' "$bar" "$percent" "$DONE" "$TOTAL" $(( SECONDS - START ))
}

echo "Building... (first build also downloads Swift packages, that part shows a spinner)"
set +e
xcodebuild \
  -project "Cider Remote.xcodeproj" \
  -scheme "Cider Remote" \
  -sdk iphoneos \
  -configuration Release \
  -archivePath CiderRemote.xcarchive \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  SWIFT_COMPILATION_MODE=singlefile \
  archive > build.log 2>&1 &
BUILD_PID=$!

i=0
# Watch the log while xcodebuild runs and update the bar
while kill -0 "$BUILD_PID" 2>/dev/null; do
  DONE=$(grep -E '^(SwiftCompile|CompileSwift) ' build.log | grep 'Cider-Remote-build' | grep -c '\.swift')
  if [ "$DONE" -eq 0 ]; then
    i=$(( (i + 1) % 4 ))
    printf '\r  Preparing / downloading packages %s  (%ds)  ' "${SPIN:$i:1}" $(( SECONDS - START ))
  else
    draw_bar
  fi
  sleep 0.5
done
wait "$BUILD_PID"
STATUS=$?
set -e

if [ "$STATUS" -ne 0 ]; then
  echo; echo "BUILD FAILED. Errors:"
  # Only real compiler errors (skip graphics-driver noise like "Navi48Metal")
  grep -E "\.swift:[0-9]+:[0-9]+: error:|^error:|ld: |\*\* ARCHIVE FAILED" build.log | grep -v "Navi48Metal" | sort -u | head -30
  echo "Full log: $WORK/build.log"
  exit 1
fi
printf '\r  Compiling [%-40s] 100%%  done in %ds                    \n' "$(printf '%*s' 40 '' | tr ' ' '#')" $(( SECONDS - START ))

# 5. Package the IPA
APP="CiderRemote.xcarchive/Products/Applications/Cider Remote.app"
rm -rf Payload && mkdir Payload && cp -R "$APP" Payload/
zip -qr "$HOME/Desktop/CiderRemote-unsigned.ipa" Payload
echo; echo "Done: $HOME/Desktop/CiderRemote-unsigned.ipa"
