#!/bin/sh
# Safe argument-based reaper for leftover mpvpaper processes matching a socket path.
# Usage: mpvpaper-reap.sh <socket_path>

set -u
[ "$#" -ge 1 ] || exit 0
SOCK=$1

for p in $(pgrep -x mpvpaper 2>/dev/null); do
    [ -r "/proc/$p/cmdline" ] || continue
    if tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null | grep -qF -- "input-ipc-server=$SOCK"; then
        kill -9 "$p" 2>/dev/null || true
    fi
done
