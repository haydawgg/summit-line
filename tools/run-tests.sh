#!/bin/sh
# Run every headless test suite in ski_game/tests, each in a throwaway Godot
# user-data folder so no test can read or overwrite a player's profile.
#
#   tools/run-tests.sh                 all suites
#   tools/run-tests.sh race_pacing ... only the named suites
#
# Set GODOT_BIN to the Godot 4.8 executable if it is not `godot` on PATH.
set -u

root="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"
project="$root/ski_game"
godot_bin=${GODOT_BIN:-godot}
suite_timeout=${SUITE_TIMEOUT:-900}

if ! command -v "$godot_bin" >/dev/null 2>&1; then
    printf '%s\n' "Godot not found. Put godot on PATH or set GODOT_BIN." >&2
    exit 2
fi
case "$("$godot_bin" --version 2>/dev/null)" in
    4.8.*) ;;
    *) printf 'Warning: Summit Line targets Godot 4.8; found %s\n' "$("$godot_bin" --version 2>/dev/null)" >&2 ;;
esac

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT INT TERM
export XDG_DATA_HOME="$scratch/data" XDG_CONFIG_HOME="$scratch/config" HOME="$scratch/home"
mkdir -p "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$HOME"

# Headless suites instantiate parts of the game manually; a player launches the
# project scene. On a fresh CI checkout, also cover the launcher's import and
# script check. Godot can return zero even if a script failed to load.
smoke_world() {
    mode=$1
    shift
    log="$scratch/launch-$mode.log"
    p="$scratch/launch-$mode"
    mkdir -p "$p/home" "$p/data" "$p/config" "$p/cache" || return 1
    if HOME="$p/home" XDG_DATA_HOME="$p/data" XDG_CONFIG_HOME="$p/config" XDG_CACHE_HOME="$p/cache" \
            timeout "$suite_timeout" "$@" --headless --fixed-fps 60 --quit-after 8 -- --autoplay "--$mode" >"$log" 2>&1 \
            && ! grep -Eq 'SCRIPT ERROR|^ERROR:' "$log" \
            && grep -Fq "world ($mode) built" "$log"; then
        printf 'PASS  %s launch\n' "$mode"
    else
        printf 'FAIL  %s launch\n' "$mode" >&2
        cat "$log" >&2
        return 1
    fi
}

if [ "$#" -eq 0 ]; then
    export GODOT_BIN="$godot_bin"
    smoke_world park "$root/play-summit-line.sh" || exit 2
    smoke_world race "$godot_bin" --path "$project" || exit 2
else
    printf '%s\n' "Importing project..."
    if ! "$godot_bin" --headless --path "$project" --import >"$scratch/import.log" 2>&1; then
        cat "$scratch/import.log" >&2
        exit 2
    fi
fi

if [ "$#" -gt 0 ]; then
    suites="$*"
else
    suites=""
    for f in "$project"/tests/*.gd; do
        # Helpers and libraries are not runnable suites.
        head -n 3 "$f" | grep -q '^extends SceneTree' || continue
        suites="$suites $(basename "$f" .gd)"
    done
fi

failed=""
for t in $suites; do
    log="$scratch/$t.log"
    start=$(date +%s)
    if timeout "$suite_timeout" "$godot_bin" --headless --path "$project" --script "res://tests/$t.gd" >"$log" 2>&1 \
            && ! grep -q 'SCRIPT ERROR' "$log"; then
        printf 'PASS  %-22s %3ss\n' "$t" "$(( $(date +%s) - start ))"
    else
        printf 'FAIL  %-22s %3ss\n' "$t" "$(( $(date +%s) - start ))"
        grep -E 'ERROR|SCRIPT ERROR|failed' "$log" | head -n 20 | sed 's/^/      /'
        failed="$failed $t"
    fi
done

if [ -n "$failed" ]; then
    printf '\nFailed:%s\n' "$failed"
    exit 1
fi
printf '\nAll suites passed.\n'
