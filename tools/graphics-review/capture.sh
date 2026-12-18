#!/usr/bin/env bash
# Capture the same recorded route in two checkouts. Requires a real display
# (Xvfb and Mesa work on CI), Godot 4.8, ffmpeg, and ordinary GNU tools.
set -euo pipefail
if [[ $# != 4 || ( "$4" != park && "$4" != race ) ]]; then
  echo "usage: $0 BASE_CHECKOUT CANDIDATE_CHECKOUT NEW_OUTPUT_DIR park|race" >&2
  exit 2
fi
base=$(realpath "$1"); candidate=$(realpath "$2"); out=$(realpath -m "$3"); mode=$4
if [[ -e "$out" ]]; then echo "Use a new output directory" >&2; exit 2; fi
# Match the actual F3 tier in both checkouts. The default stays High for art reviews.
quality=${SUMMIT_CAPTURE_QUALITY:-2}
case "$quality" in 0|1|2) ;; *) echo "SUMMIT_CAPTURE_QUALITY must be 0, 1 or 2" >&2; exit 2;; esac
export SUMMIT_CAPTURE_QUALITY="$quality"
capture=$(realpath "$(dirname "$0")/capture.gd")
godot_bin=$(command -v "${GODOT_BIN:-godot}")
mkdir -p "$out"
scratch=$(mktemp -d); trap 'rm -rf "$scratch"' EXIT
isolated() {
  local profile=$1; shift
  mkdir -p "$scratch/$profile"/{data,config,cache}
  XDG_DATA_HOME="$scratch/$profile/data" XDG_CONFIG_HOME="$scratch/$profile/config" \
    XDG_CACHE_HOME="$scratch/$profile/cache" "$@"
}
for spec in before after; do
  tree="$base"; [[ "$spec" == before ]] || tree="$candidate"
  isolated "$spec" "$godot_bin" --headless --path "$tree/ski_game" --import > "$out/$spec-import.log" 2>&1
done
route=(--startz=190 --vtarget=18)
if [[ "$mode" == park ]]; then route=(--startz=72 --vtarget=15 --trick=grab=r); fi
isolated record "$godot_bin" --headless --path "$base/ski_game" --fixed-fps 24 -- \
  --autoplay "--$mode" --assist=0 "--quality=$quality" "${route[@]}" --quit=6.5 \
  "--record=$out/route.replay" > "$out/record.log" 2>&1
test -s "$out/route.replay"
for spec in before after; do
  tree="$base"; [[ "$spec" == before ]] || tree="$candidate"
  export SUMMIT_CAPTURE_DIR="$scratch/$spec/frames"; mkdir -p "$SUMMIT_CAPTURE_DIR"
  isolated "$spec" "$godot_bin" --windowed --resolution 960x540 --disable-vsync \
    --fixed-fps 24 --audio-driver Dummy --rendering-driver vulkan --rendering-method forward_plus \
    --path "$tree/ski_game" --script "$capture" -- "--replay=$out/route.replay" "--quality=$quality" \
    > "$out/$spec-capture.log" 2>&1
  grep -q VISUAL_REVIEW "$out/$spec-capture.log"
  if grep -E 'SCRIPT ERROR|SHADER ERROR|^ERROR:' "$out/$spec-capture.log"; then exit 1; fi
  ffmpeg -nostdin -loglevel error -framerate 24 -i "$SUMMIT_CAPTURE_DIR/frame-%03d.jpg" \
    -frames:v 120 -an -c:v libx264 -preset veryfast -crf 18 -pix_fmt yuv420p -movflags +faststart "$out/$spec.mp4"
  cp "$SUMMIT_CAPTURE_DIR/still.png" "$out/$spec.png"
  cp "$SUMMIT_CAPTURE_DIR/render.json" "$out/$spec.json"
  cp "$SUMMIT_CAPTURE_DIR/states.txt" "$out/$spec-states.txt"
done
cmp "$out/before-states.txt" "$out/after-states.txt"
echo "$mode: all 120 frames follow the same physics ticks and camera."
