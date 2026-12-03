import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import "../../common/functions/GpuEngineMath.js" as EngineMath

// Video wallpaper through mpvpaper instead of QtMultimedia.
//
// mpvpaper draws the video on its own Background-layer surface, so the shell's GPU work for a
// video wallpaper is zero and mpv can use hardware decoding + GPU selection. This item draws
// nothing itself: it only owns the mpvpaper process for one output. It has the same `path` /
// `paused` / `restartOnPause` interface as VideoWallpaper.qml, so WallpaperLayer can use either.
Item {
    id: root

    property string path: ""
    property string screenName: ""
    property bool paused: false
    property bool restartOnPause: false
    property bool hidden: false

    signal frameReady(string path)
    signal failed()

    // Extra mpv options; the defaults are the ones a wallpaper wants.
    // load-scripts=no prevents /etc/mpv/scripts/mpris.so from exposing live wallpapers as music/media.
    // hwdec-software-fallback=yes allows clean recovery on unsupported codecs/frames.
    property string baseMpvOptions: "no-audio load-scripts=no loop=inf panscan=1.0 terminal=no screenshot-format=jpg screenshot-jpeg-quality=95 hwdec-software-fallback=yes scale=bilinear dscale=bilinear dither-depth=no"

    readonly property string launcherScript: Directories.script("wallpapers/mpvpaper-run.sh")
    readonly property string reaperScript: Directories.script("wallpapers/mpvpaper-reap.sh")
    readonly property var engineState: GpuEngineService.engineState
    readonly property string mpvOptions: EngineMath.buildEngineMpvOptions(root.baseMpvOptions, root.engineState)
    // Environment overrides (DRI_PRIME=, LIBVA_DRIVER_NAME=, __EGL_VENDOR_LIBRARY_FILENAMES=,
    // VK_ICD_FILENAMES=) are built by GpuEngineMath.js and passed via mpvpaper-run.sh.
    readonly property string envSignature: (root.engineState && Array.isArray(root.engineState.envPairs))
        ? root.engineState.envPairs.join("|") : ""
    readonly property string argsSignature: (root.engineState && Array.isArray(root.engineState.mpvArgs))
        ? root.engineState.mpvArgs.join("|") : ""

    // Track the GPU/rendering/decoder spec the running mpvpaper process was launched with
    property string activeEnvSig: ""
    property string activeArgsSig: ""
    property string activeDecoder: ""
    property bool activeFallback: false
    property bool restarting: false
    property int hwdecVerifyTries: 0

    // Live diagnostics read from mpv IPC
    property string liveHwdec: ""
    property string liveVo: ""
    property string liveGpuApi: ""
    property string liveCodec: ""
    property int liveWidth: 0
    property int liveHeight: 0
    property real liveFps: 0
    property int liveDropped: 0

    // mpv's control socket (one per output)
    readonly property string socketPath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp")
        + "/zenkaipop-mpvpaper-" + root.screenName + ".sock"

    property bool ipcFailed: false
    readonly property bool stopOnPause: root.restartOnPause || root.ipcFailed

    // The saved frame, and where the video was when it was saved.
    readonly property string framePath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp")
        + "/zenkaipop-mpvpaper-" + root.screenName + "-frame.jpg"
    property real resumeAt: 0
    property real startAt: 0

    property bool gone: false
    property bool capturing: false

    readonly property bool wanted: root.path !== "" && root.screenName !== ""
        && !root.gone && !root.restarting && (!root.paused || !root.stopOnPause)

    property double startedAt: 0
    property int connectTries: 0

    function publishStats() {
        if (!root.screenName)
            return
        GpuEngineService.updateLiveStats(root.screenName, {
            screen: root.screenName,
            running: proc.running,
            gpuName: root.engineState.gpuName,
            gpuVendor: root.engineState.gpuVendor,
            gpuPciId: root.engineState.gpuPciId,
            renderBackend: root.engineState.renderBackend,
            decoderBackend: root.engineState.decoderBackend,
            hwdecCurrent: root.liveHwdec || "none",
            vo: root.liveVo,
            gpuApi: root.liveGpuApi,
            videoCodec: root.liveCodec,
            width: root.liveWidth,
            height: root.liveHeight,
            fps: root.liveFps,
            droppedFrames: root.liveDropped
        })
    }

    function sendCommand(args, id) {
        sock.write(JSON.stringify({ command: args, request_id: id }) + "\n")
    }

    function queryDiagnostics() {
        if (!proc.running || !sock.connected)
            return
        root.sendCommand(["get_property", "hwdec-current"], 20)
        root.sendCommand(["get_property", "estimated-vf-fps"], 21)
        root.sendCommand(["get_property", "frame-drop-count"], 22)
        root.sendCommand(["get_property", "video-params/w"], 23)
        root.sendCommand(["get_property", "video-params/h"], 24)
        root.sendCommand(["get_property", "video-codec"], 25)
        root.sendCommand(["get_property", "current-vo"], 26)
        root.sendCommand(["get_property", "gpu-api"], 27)
        sock.flush()
    }

    function startCapture() {
        root.capturing = true
        root.resumeAt = 0
        root.sendCommand(["set_property", "pause", true], 10)
        root.sendCommand(["get_property", "time-pos"], 1)
        root.sendCommand(["screenshot-to-file", root.framePath, "video"], 2)
        sock.flush()
        captureTimer.restart()
    }

    function finishCapture(ok) {
        captureTimer.stop()
        if (!root.capturing)
            return
        root.capturing = false
        if (!root.hidden)
            return
        root.startAt = (!root.restartOnPause && root.resumeAt > 0.05) ? root.resumeAt : 0
        if (ok)
            root.frameReady(root.framePath)
        else
            console.warn("MpvpaperWallpaper: could not save the current frame for Edit Desktop; showing the first frame")
        root.sendCommand(["quit"], 3)
        sock.flush()
        root.gone = true
    }

    onHiddenChanged: {
        if (root.hidden) {
            if (proc.running && sock.connected && !root.stopOnPause)
                root.startCapture()
            else
                root.gone = true
        } else {
            captureTimer.stop()
            root.capturing = false
            root.gone = false
        }
    }

    onPausedChanged: root.sendPause()

    function sendPause() {
        if (!sock.connected)
            return
        sock.write(JSON.stringify({ command: ["set_property", "pause", root.paused] }) + "\n")
        sock.flush()
    }

    function onLine(line) {
        try {
            const r = JSON.parse(line)
            if (r.request_id === 1 && r.error === "success" && typeof r.data === "number")
                root.resumeAt = r.data
            else if (r.request_id === 2)
                root.finishCapture(r.error === "success")
            else if (r.request_id === 4) {
                const cur = typeof r.data === "string" ? r.data : ""
                root.liveHwdec = cur || "no"
                root.publishStats()
                if (root.activeDecoder === "vaapi" || root.activeDecoder === "nvdec" || root.activeDecoder === "vulkan") {
                    if (cur !== "" && cur !== "no") {
                        root.hwdecVerifyTries = 0
                    } else {
                        root.hwdecVerifyTries++
                        if (root.hwdecVerifyTries < 4 && proc.running && sock.connected) {
                            hwdecVerifyTimer.restart()
                        } else if (r.error !== "success" || cur === "" || cur === "no") {
                            if (root.activeDecoder === "vaapi")
                                WallpaperService.reportHwdecFailure("mpv hwdec-current=" + (cur || "none"))
                        }
                    }
                }
            } else if (r.request_id === 5 && r.error === "success" && typeof r.data === "number" && r.data > 0.05) {
                root.startAt = r.data
            } else if (r.request_id === 20 && r.error === "success") {
                root.liveHwdec = String(r.data || "no")
                root.publishStats()
            } else if (r.request_id === 21 && r.error === "success" && typeof r.data === "number") {
                root.liveFps = Math.round(r.data * 10) / 10
                root.publishStats()
            } else if (r.request_id === 22 && r.error === "success" && typeof r.data === "number") {
                root.liveDropped = Math.round(r.data)
                root.publishStats()
            } else if (r.request_id === 23 && r.error === "success" && typeof r.data === "number") {
                root.liveWidth = Math.round(r.data)
            } else if (r.request_id === 24 && r.error === "success" && typeof r.data === "number") {
                root.liveHeight = Math.round(r.data)
                root.publishStats()
            } else if (r.request_id === 25 && r.error === "success") {
                root.liveCodec = String(r.data || "")
            } else if (r.request_id === 26 && r.error === "success") {
                root.liveVo = String(r.data || "")
            } else if (r.request_id === 27 && r.error === "success") {
                root.liveGpuApi = String(r.data || "")
                root.publishStats()
            }
        } catch (e) {
        }
    }

    function applyHwdecLive() {
        if (!proc.running)
            return
        if (root.envSignature === root.activeEnvSig && root.argsSignature === root.activeArgsSig)
            return
        // Any GPU, rendering backend, decoder, or env override changed: restart mpvpaper cleanly without restarting the shell.
        if (sock.connected) {
            root.sendCommand(["get_property", "time-pos"], 5)
            root.sendCommand(["quit"], 12)
            sock.flush()
        }
        root.restarting = true
        engineRestartTimer.restart()
    }

    onEnvSignatureChanged: root.applyHwdecLive()
    onArgsSignatureChanged: root.applyHwdecLive()

    Timer {
        id: engineRestartTimer
        interval: 90
        onTriggered: root.restarting = false
    }

    Timer {
        id: hwdecVerifyTimer
        interval: 700
        onTriggered: {
            if (proc.running && sock.connected) {
                root.sendCommand(["get_property", "hwdec-current"], 4)
                sock.flush()
            }
        }
    }

    Timer {
        id: diagTimer
        interval: 2000
        repeat: true
        running: proc.running && sock.connected && GpuEngineService.monitoring
        onTriggered: root.queryDiagnostics()
    }

    Process {
        id: reaper
    }

    Timer {
        id: lateRestack
        interval: 800
        onTriggered: WallpaperService.restackWidgets()
    }

    Timer {
        id: laterRestack
        interval: 2500
        onTriggered: WallpaperService.restackWidgets()
    }

    Timer {
        interval: 1500
        running: !root.wanted && root.path !== "" && root.screenName !== ""
        onTriggered: {
            if (root.socketPath)
                reaper.exec(["sh", root.reaperScript, root.socketPath])
        }
    }

    Timer {
        id: captureTimer
        interval: 1000
        onTriggered: root.finishCapture(false)
    }

    Process {
        id: proc

        running: root.wanted
        command: [
            "sh",
            root.launcherScript,
            root.socketPath,
            root.screenName,
            root.path,
            root.mpvOptions
                + " input-ipc-server=" + root.socketPath
                + (root.paused ? " pause=yes" : "")
                + (root.startAt > 0 ? " start=" + root.startAt.toFixed(3) : "")
        ].concat(root.engineState.envPairs || [])

        onStarted: {
            root.startedAt = Date.now()
            root.connectTries = 0
            root.hwdecVerifyTries = 0
            root.startAt = 0
            root.activeEnvSig = root.envSignature
            root.activeArgsSig = root.argsSignature
            root.activeDecoder = root.engineState.decoderBackend
            root.activeFallback = !!root.engineState.fallback
            root.publishStats()
            lateRestack.restart()
            laterRestack.restart()
        }
        onExited: (code, status) => {
            sock.connected = false
            hwdecVerifyTimer.stop()
            root.publishStats()
            if (!root.wanted)
                return
            if (code !== 0) {
                if (!root.activeFallback && !GpuEngineService.runtimeFailed) {
                    GpuEngineService.reportRuntimeFailure("mpvpaper exited with code " + code + " (" + root.activeDecoder + ")")
                    return
                }
                if (Date.now() - root.startedAt < 3000) {
                    console.warn("MpvpaperWallpaper: mpvpaper exited with code " + code
                        + " right after starting; using the built-in player")
                    root.failed()
                }
            }
        }
    }

    Socket {
        id: sock

        path: root.socketPath
        connected: false

        onConnectedChanged: if (connected) {
            root.sendPause()
            hwdecVerifyTimer.restart()
            if (GpuEngineService.monitoring)
                root.queryDiagnostics()
            WallpaperService.restackWidgets()
        }

        parser: SplitParser {
            onRead: data => root.onLine(data)
        }
    }

    Timer {
        interval: 500
        repeat: true
        running: proc.running && !sock.connected && !root.stopOnPause
        onTriggered: {
            root.connectTries++
            if (root.connectTries > 10) {
                console.warn("MpvpaperWallpaper: mpv's control socket never appeared; pausing will stop and restart the video instead")
                root.ipcFailed = true
                return
            }
            sock.connected = true
        }
    }

    Component.onDestruction: {
        GpuEngineService.updateLiveStats(root.screenName, null)
    }
}
