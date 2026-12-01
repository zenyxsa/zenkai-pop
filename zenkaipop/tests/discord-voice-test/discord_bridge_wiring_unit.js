// Verifies the Rust Discord voice bridge launcher & zero-dependency Cargo crate wiring.
const assert = require("assert");
const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");

const dvDir = path.join(__dirname, "..", "..", "scripts", "discordVoice");
const launcher = path.join(dvDir, "run-discord-bridge.sh");
const cargoToml = path.join(dvDir, "discord-voice-bridge-rs", "Cargo.toml");
const mainRs = path.join(dvDir, "discord-voice-bridge-rs", "src", "main.rs");
const jsonRs = path.join(dvDir, "discord-voice-bridge-rs", "src", "json.rs");
const buildAll = path.join(__dirname, "..", "..", "scripts", "build-native.sh");

for (const f of [launcher, cargoToml, mainRs, jsonRs, buildAll]) {
    assert.ok(fs.existsSync(f), `missing expected file: ${f}`);
}
execFileSync("sh", ["-n", launcher]);
execFileSync("bash", ["-n", buildAll]);

const txt = fs.readFileSync(launcher, "utf8");
assert.ok(txt.includes("discord-voice-bridge") && txt.includes("discord_voice_bridge.py"),
    "launcher must prefer Rust binary and fall back to Python");
console.log("discord_bridge_wiring_unit: all checks passed");
