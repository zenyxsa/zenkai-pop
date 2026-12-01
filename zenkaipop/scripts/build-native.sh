#!/usr/bin/env bash
# Builds Zenkai Pop's optional zero-dependency Rust helpers:
#   1. scripts/cava/zenkai-analyzer           (~389 KB, replaces python3+numpy at 60fps)
#   2. scripts/discordVoice/discord-voice-bridge  (~400 KB, replaces python3+asyncio IPC bridge)
# Zero external crates required — compiles offline in seconds.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
if ! command -v cargo >/dev/null 2>&1; then
    echo "cargo not found; Zenkai Pop will continue using the Python fallbacks." >&2
    exit 0
fi
bash "$ROOT/cava/zenkai-analyzer-rs/build.sh"
bash "$ROOT/discordVoice/discord-voice-bridge-rs/build.sh"
