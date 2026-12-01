#!/usr/bin/env sh
# Drop-in launcher for Zenkai Pop's 60fps audio analyzer:
# uses the compiled native Rust binary if built (scripts/cava/zenkai-analyzer),
# otherwise falls back cleanly to python3 + numpy (zenkai_analyzer.py).
DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
if [ -x "$DIR/zenkai-analyzer" ]; then
    exec "$DIR/zenkai-analyzer" "$@"
fi
exec python3 "$DIR/zenkai_analyzer.py" "$@"
