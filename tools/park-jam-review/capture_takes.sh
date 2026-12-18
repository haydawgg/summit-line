#!/usr/bin/env bash
# Native A/B: identical inputs on pre-review Park Jam and this build. Both
# project arguments are Godot project directories. Output must not exist.
set -euo pipefail
before=$(realpath "${1:?usage: capture_takes.sh BASE_PROJECT CANDIDATE_PROJECT NEW_OUTPUT}")
after=$(realpath "${2:?}")
out=$(realpath -m "${3:?}")
[[ -d "$before" && -d "$after" && ! -e "$out" ]] || { echo "Need two projects and a fresh output" >&2; exit 2; }
mkdir -p "$out"
here=$(cd "$(dirname "$0")" && pwd)
scratch=$(mktemp -d); trap 'rm -rf "$scratch"' EXIT
gd=$(command -v "${GODOT_BIN:-godot}")
record() {
  local label=$1 project=$2 expected=$3
  local d="$scratch/$label"
  mkdir -p "$d"/{frames,data,config,cache}
  export XDG_DATA_HOME="$d/data" XDG_CONFIG_HOME="$d/config" XDG_CACHE_HOME="$d/cache"
  export SUMMIT_JAM_FRAMES="$d/frames" SUMMIT_JAM_EXPECT_TAKE="$expected"
  "$gd" --headless --path "$project" --import > "$out/$label-import.log" 2>&1
  "$gd" --windowed --resolution 960x540 --disable-vsync --audio-driver Dummy \
    --fixed-fps 12 --rendering-driver vulkan --rendering-method forward_plus --path "$project" \
    --script "$here/capture_takes.gd" -- --quality=1 > "$out/$label-game.log" 2>&1
  grep TAKE_REVIEW_CAPTURE "$out/$label-game.log"
  if grep -E 'SCRIPT ERROR|SHADER ERROR|^ERROR:' "$out/$label-"{game,import}.log; then return 1; fi
  for name in final selection replay-result; do cp "$d/frames/$name.jpg" "$out/$label-$name.jpg"; done
  local banner="Before  |  D-pad Right, then L3"
  [[ "$label" == after ]] && banner="After  |  D-pad Right, then L3"
  ffmpeg -nostdin -loglevel error -framerate 12 -i "$d/frames/frame-%04d.jpg" -an \
    -vf "pad=iw:ih+40:0:40:color=0x101e2c,drawtext=text='$banner':fontcolor=white:fontsize=21:x=16:y=7" \
    -c:v libx264 -pix_fmt yuv420p -crf 19 -preset veryfast "$d/segment.mp4"
}
record before "$before" 3
record after "$after" 1
printf "file '%s/before/segment.mp4'\nfile '%s/after/segment.mp4'\n" "$scratch" "$scratch" > "$scratch/segments"
ffmpeg -nostdin -v error -f concat -safe 0 -i "$scratch/segments" -c copy -movflags +faststart "$out/take-review.mp4"
ffmpeg -nostdin -v error -i "$out/take-review.mp4" -f null -
ffprobe -v error -select_streams v:0 -show_entries stream=width,height,nb_frames,r_frame_rate,duration -of json "$out/take-review.mp4" > "$out/video.json"
