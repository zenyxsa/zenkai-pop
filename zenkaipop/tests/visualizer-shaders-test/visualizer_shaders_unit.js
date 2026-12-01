// Regression test for custom visualizer shaders (ventilator, ocean, tide, etc.)
// Ensures every shader source under shaders/ and shaders/visualizer/ has a
// non-empty compiled .qsb companion and passes check-shaders.sh.
const assert = require("assert");
const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");

const shadersDir = path.join(__dirname, "..", "..", "shaders");
const vizDir = path.join(shadersDir, "visualizer");

const out = execFileSync("bash", [path.join(shadersDir, "check-shaders.sh")], { encoding: "utf8" });
assert.ok(out.includes("every shader source has a .qsb"), `check-shaders.sh unexpected output: ${out}`);

for (const name of ["ventilator.frag", "ocean.frag", "tide.frag"]) {
    const src = path.join(vizDir, name);
    const qsb = src + ".qsb";
    assert.ok(fs.existsSync(src), `missing shader source: ${name}`);
    assert.ok(fs.existsSync(qsb) && fs.statSync(qsb).size > 0, `missing or empty compiled shader: ${name}.qsb`);
}
console.log("visualizer_shaders_unit: all checks passed");
