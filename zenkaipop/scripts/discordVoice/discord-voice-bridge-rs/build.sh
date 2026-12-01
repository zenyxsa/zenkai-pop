#!/usr/bin/env bash
# Builds the zero-dependency Rust Discord voice bridge into scripts/discordVoice/discord-voice-bridge.
set -euo pipefail
cd "$(dirname "$0")"
cargo build --release
cp -f target/release/discord-voice-bridge ../discord-voice-bridge
chmod +x ../discord-voice-bridge
echo "Built $(ls -lh ../discord-voice-bridge | awk '{print $5, $9}')"
