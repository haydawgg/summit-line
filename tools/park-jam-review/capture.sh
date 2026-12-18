#!/usr/bin/env bash
# Native viewport, 20 fps. Software Vulkan on CI is not a graphics benchmark.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
out=$(realpath -m "${1:?usage: capture.sh NEW_OUTPUT_DIRECTORY}")
if [[ -e "$out" ]]; then echo 'Use a fresh output directory' >&2; exit 2; fi
mkdir -p "$out"
scratch=$(mktemp -d); trap 'rm -rf "$scratch"' EXIT
export XDG_DATA_HOME="$scratch/profile" XDG_CONFIG_HOME="$scratch/config" XDG_CACHE_HOME="$scratch/cache"
export SUMMIT_JAM_FRAMES="$scratch/frames" SUMMIT_JAM_PROFILE="$XDG_DATA_HOME"
mkdir -p "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$SUMMIT_JAM_FRAMES"
gd=$(command -v "${GODOT_BIN:-godot}")
"$gd" --headless --path "$root/ski_game" --import > "$out/import.log" 2>&1
"$gd" --windowed --resolution 960x540 --disable-vsync --audio-driver Dummy \
  --fixed-fps 20 --rendering-driver vulkan --rendering-method forward_plus --path "$root/ski_game" \
  --script "$root/tools/park-jam-review/capture.gd" -- --quality=1 > "$out/game.log" 2>&1
grep -E 'LIVE_JAM_CAPTURE|NATIVE_JAM_FRAMES' "$out/game.log"
if grep -E 'SCRIPT ERROR|SHADER ERROR|^ERROR:' "$out/"{game,import}.log; then exit 1; fi
cp "$SUMMIT_JAM_FRAMES/forks.jpg" "$out/forks.jpg"
cp "$SUMMIT_JAM_FRAMES/frame-0010.jpg" "$out/title.jpg"
cp "$SUMMIT_JAM_FRAMES/frame-0170.jpg" "$out/approach.jpg"
cp "$(find "$SUMMIT_JAM_FRAMES" -name 'frame-*.jpg' | sort | tail -1)" "$out/scorecard.jpg"
if [[ "${SUMMIT_JAM_STILLS:-0}" == 1 ]]; then exit 0; fi
ffmpeg -nostdin -loglevel error -framerate 20 -i "$SUMMIT_JAM_FRAMES/frame-%04d.jpg" \
  -an -c:v libx264 -preset veryfast -crf 20 -pix_fmt yuv420p -movflags +faststart "$out/park-jam.mp4"
ffmpeg -nostdin -v error -i "$out/park-jam.mp4" -f null -
ffprobe -v error -select_streams v:0 -show_entries stream=width,height,nb_frames,r_frame_rate,duration -of json "$out/park-jam.mp4" > "$out/video.json"
cat "$out/video.json"
