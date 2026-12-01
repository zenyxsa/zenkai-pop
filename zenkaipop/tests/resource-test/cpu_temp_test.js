// node tests/resource-test/cpu_temp_test.js
//
// The CPU's temperature in the bar pill (docs/RESOURCE-ICONS.md). Two halves:
//
//   1. scripts/system/cpu-temp.sh is run for real against a fake
//      /sys/class/hwmon tree (HWMON_ROOT), so the sensor preference order —
//      coretemp / k10temp / zenpower package label first, then the hottest
//      core of those chips, then acpitz, then anything — is checked by
//      actually reading files rather than by grepping the script.
//   2. The QML that consumes it is read as source, since node cannot load QML:
//      ResourceSource.qml must run the script, and the pill and popup must
//      hide the figure (rather than print 0°) when there is no sensor.
const assert = require("assert")
const fs = require("fs")
const os = require("os")
const path = require("path")
const { execFileSync } = require("child_process")
const locate = require("../lib/locate")

const script = locate("scripts/system/cpu-temp.sh")

// ===== 1. the script =====
// A scratch hwmon tree: each chip is a directory with a `name` plus tempN_input
// (millidegrees) and optional tempN_label.
let scratch = null
let chipNo = 0

function resetTree() {
    if (scratch) fs.rmSync(scratch, { recursive: true, force: true })
    scratch = fs.mkdtempSync(path.join(os.tmpdir(), "zenkai-hwmon-"))
    chipNo = 0
}

// sensors: [[label, millidegrees], ...] — a label of null means none is written.
function addChip(name, sensors) {
    const dir = path.join(scratch, "hwmon" + chipNo++)
    fs.mkdirSync(dir, { recursive: true })
    fs.writeFileSync(path.join(dir, "name"), name + "\n")
    sensors.forEach(([label, milli], i) => {
        const n = i + 1
        if (label !== null)
            fs.writeFileSync(path.join(dir, "temp" + n + "_label"), label + "\n")
        fs.writeFileSync(path.join(dir, "temp" + n + "_input"), milli + "\n")
    })
}

function read() {
    const out = execFileSync("sh", [script], {
        env: { ...process.env, HWMON_ROOT: scratch },
        encoding: "utf8",
    })
    // The contract: one integer, or nothing at all.
    if (out.trim() === "")
        return null
    assert.ok(/^\d+$/.test(out.trim()), "the script prints one integer, got \"" + out + "\"")
    return Number(out.trim())
}

// Intel: the package label wins over the hotter individual core.
resetTree()
addChip("coretemp", [["Package id 0", 51000], ["Core 0", 62000], ["Core 1", 61000]])
assert.strictEqual(read(), 51, "coretemp: \"Package id 0\" over the hotter cores")

// AMD: Tctl is the label, and a warmer NVMe does not get picked instead.
resetTree()
addChip("nvme", [["Composite", 78000]])
addChip("k10temp", [["Tctl", 61500], ["Tccd1", 60000]])
assert.strictEqual(read(), 62, "k10temp: Tctl wins, rounded to the nearest degree")

// zenpower is a k10temp relative and gets the same treatment.
resetTree()
addChip("zenpower", [["Tdie", 44400], ["Core 0", 45000]])
assert.strictEqual(read(), 44, "zenpower: Tdie is the die reading")

// No package label on the CPU chip: fall back to its hottest core, not to the
// NVMe's (higher) Composite, since the CPU chip is asked about first.
resetTree()
addChip("coretemp", [["Core 0", 48000], ["Core 1", 53000]])
addChip("nvme", [["Composite", 70000]])
assert.strictEqual(read(), 53, "no package label: the chip's hottest core")

// No CPU chip at all: acpitz before an arbitrary other chip.
resetTree()
addChip("acpitz", [["", 49000]])
addChip("iwlwifi_1", [["", 60000]])
assert.strictEqual(read(), 49, "acpitz before an unrelated chip")

// Nothing recognisable: the hottest reading anywhere, so a laptop that only
// exposes the CPU through a platform driver still gets a figure.
resetTree()
addChip("someplatform", [["", 41500], ["", 44000]])
assert.strictEqual(read(), 44, "last resort: the hottest reading of any chip")

// No sensors at all: prints nothing, exits 0 (not "0", which would read as 0 °C).
resetTree()
assert.strictEqual(read(), null, "no sensor: prints nothing at all")

resetTree()
fs.rmSync(scratch, { recursive: true, force: true })
scratch = null

// ===== 2. the QML that consumes it =====
const source = fs.readFileSync(locate("services/ResourceSource.qml"), "utf8")
assert.ok(/Directories\.script\("system\/cpu-temp\.sh"\)/.test(source), "ResourceSource runs cpu-temp.sh")
assert.ok(/property real cpuTemp: -1/.test(source), "cpuTemp starts at -1 (no sensor yet)")
assert.ok(/cpuTemp = isNaN\(v\) \? -1 : v/.test(source), "an empty answer stays -1, not 0")

const bar = fs.readFileSync(locate("modules/zenkai/bar/ResourceIndicator.qml"), "utf8")
assert.ok(/property real cpuTemp: -1/.test(bar), "the pill takes cpuTemp with a -1 default")
assert.ok(/readonly property bool hasTemp: root\.cpuTemp >= 0/.test(bar), "the pill knows when there is no sensor")
assert.ok(/"device_thermostat"/.test(bar), "the temperature has its own thermometer icon")
assert.ok(/root\.hasTemp \? " · " \+ root\.tempLabel \+ "C" : ""/.test(bar), "the hover tag drops the segment when there is no sensor")
assert.ok(/visible: root\.hasTemp/.test(bar), "the figure hides itself when there is no sensor")
// Only the CPU and RAM figures may pair an icon with a percentage (issue #168).
const cpuUses = bar.match(/name: root\.cpuGlyphName(?:(?!MaterialIcon)[\s\S])*?text: root\.cpuPercent/g) || []
const memUses = bar.match(/name: root\.memGlyphName(?:(?!MaterialIcon)[\s\S])*?text: root\.memPercent/g) || []
assert.strictEqual(cpuUses.length, 2, "still exactly two CPU figure/icon pairs")
assert.strictEqual(memUses.length, 2, "still exactly two RAM figure/icon pairs")

const popup = fs.readFileSync(locate("modules/zenkai/bar/ResourcePopup.qml"), "utf8")
assert.ok(/property real cpuTemp: -1/.test(popup), "the card takes cpuTemp with a -1 default")
assert.ok(/visible: root\.hasTemp/.test(popup), "the temperature row hides itself when there is no sensor")
assert.ok(/Math\.round\(root\.cpuTemp\) \+ "°"/.test(popup), "the keycap shows the rounded degrees")

const settings = fs.readFileSync(locate("services/SettingsService.qml"), "utf8")
assert.ok(/"bar\.resourceWarnTemp": 85/.test(settings), "the temperature alert threshold has a default")

const page = fs.readFileSync(locate("modules/zenkai/settings/SettingsPageBar.qml"), "utf8")
assert.ok(/SettingsService\.set\("bar\.resourceWarnTemp"/.test(page), "Settings > Bar can change the temperature threshold")

console.log("cpu_temp_test: ok")
