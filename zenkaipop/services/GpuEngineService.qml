pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import "../modules/common/functions/GpuEngineMath.js" as EngineMath

// Live Wallpaper GPU & Rendering Manager service.
//
// Owns:
//   - Async hardware GPU / Vulkan / VA-API / NVDEC detection (cached)
//   - Lightweight PCI runtime power monitoring (active only while UI is open)
//   - Dedicated JSON configuration persistence (~/.config/zenkaipop/live-wallpaper-engine.json)
//   - Live mpvpaper playback diagnostics & non-blocking configuration test runner
//   - Safe fallback / rollback if a selected backend fails at runtime
Scope {
    id: root

    readonly property string probeScript: Directories.script("wallpapers/gpu_probe.py")
    readonly property string configDir: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/zenkaipop"
    readonly property string configPath: root.configDir + "/live-wallpaper-engine.json"

    property var config: EngineMath.defaultConfig()
    property bool configLoaded: false
    property bool configTouched: false

    property var probe: ({
        timestamp: 0,
        hybrid: false,
        gpus: [],
        mpv: { mpvpaper: true, mpv: true, gpu_contexts: [], hwdecs: [], egl_vendors: {} },
        vulkan: { available: false, icd_files: {} },
        default_gl_renderer: "",
        tools: {}
    })
    property bool probed: false
    property bool probing: false

    property bool runtimeFailed: false
    property string runtimeError: ""

    // Active when the Live Wallpaper Engine settings card is open (drives 4s power polling)
    property int monitorConsumers: 0
    readonly property bool monitoring: root.monitorConsumers > 0

    // Live mpvpaper IPC diagnostics keyed by screen name
    property var liveStatsByScreen: ({})
    readonly property var primaryStats: {
        const keys = Object.keys(root.liveStatsByScreen)
        if (keys.length === 0)
            return null
        for (let i = 0; i < keys.length; i++) {
            const s = root.liveStatsByScreen[keys[i]]
            if (s && s.running)
                return s
        }
        return root.liveStatsByScreen[keys[0]]
    }

    // Configuration test state
    property var testResult: ({
        running: false,
        done: false,
        ok: false,
        actual_renderer: "",
        actual_vulkan_device: "",
        actual_hwdec: "",
        actual_api: "",
        error: "",
        previousConfig: null
    })

    // Live /proc/<pid>/{fd,maps,environ} inspection for running mpvpaper processes
    property var liveProcessReport: ({
        loading: false,
        timestamp: 0,
        processes: []
    })

    readonly property var engineState: EngineMath.resolveEngine(
        root.config,
        root.probe,
        root.runtimeFailed
    )

    function registerMonitor() {
        root.monitorConsumers = root.monitorConsumers + 1
        if (!root.probed && !root.probing)
            root.probeNow()
        else if (!powerProc.running)
            powerProc.running = true
        root.inspectLiveProcesses()
    }

    function inspectLiveProcesses() {
        if (inspectProc.running)
            return
        root.liveProcessReport = Object.assign({}, root.liveProcessReport, { loading: true })
        inspectProc.running = true
    }

    function unregisterMonitor() {
        root.monitorConsumers = Math.max(0, root.monitorConsumers - 1)
    }

    function probeNow() {
        if (probeProc.running)
            return
        root.probing = true
        probeProc.running = true
    }

    function saveConfig() {
        const clean = EngineMath.normalizeConfig(root.config)
        root.config = clean
        Quickshell.execDetached(["mkdir", "-p", root.configDir])
        configFile.setText(JSON.stringify(clean, null, 2) + "\n")
    }

    function clearRuntimeFailure() {
        root.runtimeFailed = false
        root.runtimeError = ""
    }

    function reportRuntimeFailure(reason) {
        root.runtimeError = String(reason || "Selected backend failed")
        if (!root.runtimeFailed)
            root.runtimeFailed = true
    }

    function setSimpleMode(modeId) {
        root.configTouched = true
        root.clearRuntimeFailure()
        if (modeId === "intel-vaapi") {
            root.config = EngineMath.normalizeConfig({
                profile: "balanced",
                gpu: { mode: "integrated", pci_id: "" },
                rendering: { backend: "opengl" },
                decoding: { backend: "vaapi", device: "" },
                performance: { target_fps: 60, hardware_decoding: true }
            })
        } else if (modeId === "dgpu") {
            root.config = EngineMath.normalizeConfig({
                profile: "performance",
                gpu: { mode: "dedicated", pci_id: "" },
                rendering: { backend: "auto" },
                decoding: { backend: "auto", device: "" },
                performance: { target_fps: 60, hardware_decoding: true }
            })
        } else if (modeId === "cpu") {
            root.config = EngineMath.normalizeConfig({
                profile: "custom",
                gpu: { mode: "integrated", pci_id: "" },
                rendering: { backend: "opengl" },
                decoding: { backend: "software", device: "" },
                performance: { target_fps: 60, hardware_decoding: false }
            })
        }
        root.saveConfig()
    }

    function setProfile(profileId) {
        root.configTouched = true
        root.clearRuntimeFailure()
        root.config = EngineMath.applyProfile(root.config, profileId, root.probe)
        root.saveConfig()
    }

    function setGpuMode(mode, pciId) {
        root.configTouched = true
        root.clearRuntimeFailure()
        const next = EngineMath.normalizeConfig(root.config)
        next.profile = "custom"
        next.gpu.mode = EngineMath.normalizeGpuMode(mode)
        next.gpu.pci_id = EngineMath.isValidPciId(pciId) ? String(pciId).trim().toLowerCase() : ""
        root.config = next
        root.saveConfig()
    }

    function setRenderBackend(backend) {
        root.configTouched = true
        root.clearRuntimeFailure()
        const next = EngineMath.normalizeConfig(root.config)
        next.profile = "custom"
        next.rendering.backend = EngineMath.normalizeRenderBackend(backend)
        root.config = next
        root.saveConfig()
    }

    function setDecoderBackend(backend, device) {
        root.configTouched = true
        root.clearRuntimeFailure()
        const next = EngineMath.normalizeConfig(root.config)
        next.profile = "custom"
        next.decoding.backend = EngineMath.normalizeDecoderBackend(backend)
        next.decoding.device = EngineMath.isValidDrmPath(device) ? String(device).trim() : ""
        root.config = next
        root.saveConfig()
    }

    function setTargetFps(fps) {
        root.configTouched = true
        const next = EngineMath.normalizeConfig(root.config)
        next.profile = "custom"
        const n = Number(fps)
        next.performance.target_fps = isFinite(n) && n >= 0 && n <= 240 ? Math.round(n) : 60
        root.config = next
        root.saveConfig()
    }

    function setHardwareDecoding(enabled) {
        root.configTouched = true
        root.clearRuntimeFailure()
        const next = EngineMath.normalizeConfig(root.config)
        next.profile = "custom"
        next.performance.hardware_decoding = !!enabled
        if (!enabled)
            next.decoding.backend = "software"
        else if (next.decoding.backend === "software")
            next.decoding.backend = "auto"
        root.config = next
        root.saveConfig()
    }

    function resetDefaults() {
        root.configTouched = true
        root.clearRuntimeFailure()
        root.config = EngineMath.defaultConfig()
        root.saveConfig()
    }

    function updateLiveStats(screenName, stats) {
        if (!screenName)
            return
        const next = Object.assign({}, root.liveStatsByScreen)
        if (!stats)
            delete next[screenName]
        else
            next[screenName] = stats
        root.liveStatsByScreen = next
    }

    function testConfiguration(videoPath) {
        if (testProc.running)
            return
        const st = root.engineState
        const snap = EngineMath.normalizeConfig(root.config)
        root.testResult = {
            running: true,
            done: false,
            ok: false,
            actual_renderer: "",
            actual_vulkan_device: "",
            actual_hwdec: "",
            actual_api: "",
            error: "",
            previousConfig: snap
        }
        testProc.command = [
            "python3",
            root.probeScript,
            "--test",
            String(videoPath || ""),
            JSON.stringify(st.mpvArgs || []),
            JSON.stringify(st.env || {})
        ]
        testProc.running = true
    }

    function revertTest() {
        const prev = root.testResult && root.testResult.previousConfig
        if (prev) {
            root.clearRuntimeFailure()
            root.config = EngineMath.normalizeConfig(prev)
            root.saveConfig()
        }
        root.testResult = {
            running: false,
            done: false,
            ok: false,
            actual_renderer: "",
            actual_vulkan_device: "",
            actual_hwdec: "",
            actual_api: "",
            error: "",
            previousConfig: null
        }
    }

    function clearTestResult() {
        root.testResult = {
            running: false,
            done: false,
            ok: false,
            actual_renderer: "",
            actual_vulkan_device: "",
            actual_hwdec: "",
            actual_api: "",
            error: "",
            previousConfig: null
        }
    }

    // ===== persistence =====
    FileView {
        id: configFile
        path: root.configPath
        onLoaded: {
            const txt = configFile.text()
            if (!root.configTouched && txt.trim() !== "") {
                try {
                    const parsed = JSON.parse(txt)
                    root.config = EngineMath.normalizeConfig(parsed)
                } catch (e) {
                    console.warn("GpuEngineService: invalid config JSON, backing up to .bak:", e)
                    Quickshell.execDetached(["cp", "-f", root.configPath, root.configPath + ".bak"])
                    root.config = EngineMath.defaultConfig()
                    root.saveConfig()
                }
            }
            root.configLoaded = true
        }
        onLoadFailed: {
            // First run: persist safe defaults (Battery Saver -> iGPU)
            root.config = EngineMath.defaultConfig()
            root.configLoaded = true
            root.saveConfig()
        }
    }

    // ===== async hardware detection =====
    Process {
        id: probeProc
        command: ["python3", root.probeScript]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text)
                    if (parsed && Array.isArray(parsed.gpus)) {
                        root.probe = parsed
                        root.probed = true
                    }
                } catch (e) {
                    console.warn("GpuEngineService: failed to parse gpu_probe.py output:", e)
                }
                root.probing = false
            }
        }
        onExited: code => {
            if (code !== 0)
                root.probing = false
        }
    }

    // ===== lightweight power monitor (active only while UI is open) =====
    Process {
        id: powerProc
        command: ["python3", root.probeScript, "--power"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text)
                    if (parsed && Array.isArray(parsed.gpus) && Array.isArray(root.probe.gpus)) {
                        const powerByPci = {}
                        for (let i = 0; i < parsed.gpus.length; i++) {
                            const g = parsed.gpus[i]
                            powerByPci[g.pci_id] = g.power
                        }
                        const updatedGpus = root.probe.gpus.map(g => {
                            if (powerByPci[g.pci_id]) {
                                const copy = Object.assign({}, g)
                                copy.power = powerByPci[g.pci_id]
                                return copy
                            }
                            return g
                        })
                        const nextProbe = Object.assign({}, root.probe)
                        nextProbe.gpus = updatedGpus
                        nextProbe.timestamp = parsed.timestamp || nextProbe.timestamp
                        root.probe = nextProbe
                    }
                } catch (e) {
                }
            }
        }
    }

    Timer {
        interval: 4000
        repeat: true
        running: root.monitoring && root.probed
        onTriggered: {
            if (!powerProc.running)
                powerProc.running = true
            if (!inspectProc.running)
                inspectProc.running = true
        }
    }

    // ===== live mpvpaper process inspector =====
    Process {
        id: inspectProc
        command: ["python3", root.probeScript, "--inspect-live"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text)
                    root.liveProcessReport = {
                        loading: false,
                        timestamp: parsed.timestamp || 0,
                        processes: Array.isArray(parsed.processes) ? parsed.processes : []
                    }
                } catch (e) {
                    root.liveProcessReport = Object.assign({}, root.liveProcessReport, { loading: false })
                }
            }
        }
        onExited: code => {
            if (code !== 0)
                root.liveProcessReport = Object.assign({}, root.liveProcessReport, { loading: false })
        }
    }

    // ===== test runner =====
    Process {
        id: testProc
        stdout: StdioCollector {
            onStreamFinished: {
                const prev = root.testResult ? root.testResult.previousConfig : null
                try {
                    const parsed = JSON.parse(text)
                    root.testResult = {
                        running: false,
                        done: true,
                        ok: !!parsed.ok,
                        actual_renderer: parsed.actual_renderer || "",
                        actual_vulkan_device: parsed.actual_vulkan_device || "",
                        actual_hwdec: parsed.actual_hwdec || "no",
                        actual_api: parsed.actual_api || "",
                        error: parsed.error || "",
                        previousConfig: prev
                    }
                } catch (e) {
                    root.testResult = {
                        running: false,
                        done: true,
                        ok: false,
                        actual_renderer: "",
                        actual_vulkan_device: "",
                        actual_hwdec: "",
                        actual_api: "",
                        error: "Failed to parse test output",
                        previousConfig: prev
                    }
                }
            }
        }
        onExited: code => {
            if (code !== 0 && root.testResult.running) {
                const prev = root.testResult ? root.testResult.previousConfig : null
                root.testResult = {
                    running: false,
                    done: true,
                    ok: false,
                    actual_renderer: "",
                    actual_vulkan_device: "",
                    actual_hwdec: "",
                    actual_api: "",
                    error: "Test process exited with code " + code,
                    previousConfig: prev
                }
            }
        }
    }

    Component.onCompleted: {
        // Defer initial hardware probe slightly so startup stays instant
        startupProbeTimer.start()
    }

    Timer {
        id: startupProbeTimer
        interval: 800
        onTriggered: root.probeNow()
    }
}
