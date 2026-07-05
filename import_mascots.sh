#!/bin/bash
# Import mascot images from ./Mascots into the widget's asset catalog.
# Each image becomes mascot1, mascot2, ... (numbered in alphabetical order).
# Re-running clears the previous set first.
set -e

PROJ="$(cd "$(dirname "$0")" && pwd)"
SRC="$PROJ/Mascots"
CAT="$PROJ/ClaudeMeterWidget/Assets.xcassets"

[ -d "$SRC" ] || { echo "No Mascots/ folder found at $SRC"; exit 1; }
[ -d "$CAT" ] || { echo "No asset catalog at $CAT"; exit 1; }

# Clear previously generated mascot imagesets (leaves AppIcon/AccentColor alone).
find "$CAT" -maxdepth 1 -type d -name 'mascot*.imageset' -exec rm -rf {} +

i=0
shopt -s nullglob nocaseglob
for f in "$SRC"/*.png "$SRC"/*.jpg "$SRC"/*.jpeg; do
  [ -e "$f" ] || continue
  i=$((i + 1))
  ext="${f##*.}"
  set_dir="$CAT/mascot$i.imageset"
  mkdir -p "$set_dir"
  cp "$f" "$set_dir/mascot$i.$ext"
  printf '{\n  "images" : [ { "filename" : "mascot%s.%s", "idiom" : "universal" } ],\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n' "$i" "$ext" > "$set_dir/Contents.json"
  echo "imported mascot$i  <-  $(basename "$f")"
done

if [ "$i" -eq 0 ]; then
  echo "No images found in $SRC (add some .png files, then re-run)."
else
  echo "Done: $i mascot(s) imported. Rebuild the widget to see them."
fi
