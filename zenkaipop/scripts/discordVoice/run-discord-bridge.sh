#!/usr/bin/env sh
# Drop-in launcher for Zenkai Pop's Discord voice bridge:
# uses the compiled native Rust binary if built (scripts/discordVoice/discord-voice-bridge),
# otherwise falls back cleanly to python3 (discord_voice_bridge.py).
DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
if [ -x "$DIR/discord-voice-bridge" ]; then
    exec "$DIR/discord-voice-bridge" "$@"
fi
exec python3 "$DIR/discord_voice_bridge.py" "$@"
