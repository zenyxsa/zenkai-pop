#!/bin/sh
# Safe argument-based mpvpaper launcher for ZenkaiPop.
# Usage: mpvpaper-run.sh <socket_path> <output> <video_path> <mpv_options> [ENV_KEY=VAL ...]
#
# Reaps any leftover mpvpaper process holding <socket_path>, applies validated
# KEY=VAL environment overrides via `env`, and execs mpvpaper without shell-string
# interpolation.

set -u

[ "$#" -ge 4 ] || { echo "usage: mpvpaper-run.sh <socket> <output> <video> <mpv_opts> [ENV=VAL ...]" >&2; exit 2; }

SOCK=$1
OUTPUT=$2
VIDEO=$3
MPV_OPTS=$4
shift 4

# Reap any leftover mpvpaper for this output socket
for p in $(pgrep -x mpvpaper 2>/dev/null); do
    [ -r "/proc/$p/cmdline" ] || continue
    if tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null | grep -qF -- "input-ipc-server=$SOCK"; then
        kill -9 "$p" 2>/dev/null || true
    fi
done

# Collect only safe KEY=VAL environment assignments
set -- "$@"
if [ "$#" -gt 0 ]; then
    exec env "$@" mpvpaper -o "$MPV_OPTS" "$OUTPUT" "$VIDEO"
fi
exec mpvpaper -o "$MPV_OPTS" "$OUTPUT" "$VIDEO"
