// Verifies the Rust analyzer drop-in launcher & Cargo crate wiring.
const assert = require("assert");
const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");

const cavaDir = path.join(__dirname, "..", "..", "scripts", "cava");
const launcher = path.join(cavaDir, "run-analyzer.sh");
const cargoToml = path.join(cavaDir, "zenkai-analyzer-rs", "Cargo.toml");
const mainRs = path.join(cavaDir, "zenkai-analyzer-rs", "src", "main.rs");

assert.ok(fs.existsSync(launcher), "missing run-analyzer.sh");
assert.ok(fs.existsSync(cargoToml), "missing zenkai-analyzer-rs/Cargo.toml");
assert.ok(fs.existsSync(mainRs), "missing zenkai-analyzer-rs/src/main.rs");
execFileSync("sh", ["-n", launcher]);

const launcherText = fs.readFileSync(launcher, "utf8");
assert.ok(launcherText.includes("zenkai-analyzer") && launcherText.includes("zenkai_analyzer.py"),
    "launcher must prefer Rust binary and fall back to Python");
console.log("rust_analyzer_wiring_unit: all checks passed");
