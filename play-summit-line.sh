#!/bin/sh
set -eu

project="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)/ski_game"
godot_bin=${GODOT_BIN:-godot}
if ! command -v "$godot_bin" >/dev/null 2>&1; then
    printf '%s\n' 'Godot 4.8 not found. Put godot on PATH or set GODOT_BIN to the executable.' >&2
    exit 1
fi
case "$("$godot_bin" --version 2>/dev/null)" in
    4.8.*) ;;
    *) printf 'Warning: Summit Line is made for Godot 4.8; found %s. It may not run correctly.\n' \
        "$("$godot_bin" --version 2>/dev/null)" >&2 ;;
esac

# Import is incremental. Recheck rather than trusting an old .godot cache
# after the player pulls an update with new script classes or resources.
printf '%s\n' 'Preparing Summit Line. The first launch can take a little longer.'
if ! "$godot_bin" --headless --path "$project" --import ||
   ! "$godot_bin" --headless --path "$project" --check-only --script res://scripts/main.gd; then
    printf '%s\n' 'Godot could not prepare Summit Line. Check that the project folder is writable, then open ski_game/project.godot in the Godot 4.8 editor to see the error.' >&2
    exit 1
fi

exec "$godot_bin" --path "$project" "$@"
