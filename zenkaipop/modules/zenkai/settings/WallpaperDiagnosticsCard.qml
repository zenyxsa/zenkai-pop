import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Live playback diagnostics, process descriptor/library isolation check, and configuration test runner.
Rectangle {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)
    readonly property var st: GpuEngineService.engineState
    readonly property var live: GpuEngineService.primaryStats
    readonly property var testRes: GpuEngineService.testResult
    readonly property var activeGpu: st.gpu || null
    readonly property var pwr: activeGpu && activeGpu.power ? activeGpu.power : ({})
    readonly property var procRep: GpuEngineService.liveProcessReport
    readonly property var firstProc: (procRep.processes && procRep.processes.length > 0) ? procRep.processes[0] : null

    readonly property var nvidiaGpu: {
        const list = GpuEngineService.probe.gpus || []
        for (let i = 0; i < list.length; i++) {
            if (list[i].vendor_id === "0x10de")
                return list[i]
        }
        return null
    }
    readonly property var nvPwr: nvidiaGpu && nvidiaGpu.power ? nvidiaGpu.power : ({})

    width: parent ? parent.width : 600
    implicitHeight: diagCol.implicitHeight + 28
    radius: 20
    color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.07)
    border.width: 2
    border.color: Qt.rgba(mt.pLine.r, mt.pLine.g, mt.pLine.b, 0.55)

    function findTestVideoPath() {
        const cur = WallpaperService.currentPath
        if (cur && WallpaperService.isVideo(cur))
            return cur
        const keys = Object.keys(WallpaperService.pathsByScreen || {})
        for (let i = 0; i < keys.length; i++) {
            const p = WallpaperService.pathsByScreen[keys[i]]
            if (p && WallpaperService.isVideo(p))
                return p
        }
        return ""
    }

    Column {
        id: diagCol
        x: 18
        y: 14
        width: parent.width - 36
        spacing: 10

        Row {
            width: parent.width
            spacing: 8

            MaterialIcon {
                anchors.verticalCenter: parent.verticalCenter
                name: "monitoring"
                size: 18
                color: mt.accentCyan
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Live Diagnostics & NVIDIA Isolation"
                color: mt.pInk
                font.family: mt.fontFamily
                font.pixelSize: 16
                font.weight: Font.ExtraBold
                font.styleName: mt.fontStyleBold
            }
        }

        Grid {
            width: parent.width
            columns: 2
            columnSpacing: 16
            rowSpacing: 6

            readonly property real colW: Math.floor((width - columnSpacing) / 2)

            Text {
                width: parent.colW
                elide: Text.ElideRight
                text: "Detected GPU: " + (st.gpuName || "Unknown")
                color: mt.pInk
                font.family: mt.fontFamily
                font.pixelSize: 13
            }
            Text {
                width: parent.colW
                elide: Text.ElideRight
                text: "Configured: " + st.renderBackend + " / " + st.decoderBackend
                    + (st.vaapiDevice ? " (" + st.vaapiDevice + ")" : "")
                color: mt.pInk
                font.family: mt.fontFamily
                font.pixelSize: 13
            }
            Text {
                width: parent.colW
                elide: Text.ElideRight
                text: "Active Render: " + (live && live.gpuApi ? live.gpuApi : "idle")
                    + (live && live.vo ? " (" + live.vo + ")" : "")
                color: mt.pInk
                font.family: mt.fontFamily
                font.pixelSize: 13
            }
            Text {
                width: parent.colW
                elide: Text.ElideRight
                text: "Active Decoder: " + (live && live.hwdecCurrent ? live.hwdecCurrent : "idle")
                    + (live && live.videoCodec ? " · " + live.videoCodec : "")
                color: mt.pInk
                font.family: mt.fontFamily
                font.pixelSize: 13
            }
            Text {
                width: parent.colW
                elide: Text.ElideRight
                text: "GL Renderer: " + (testRes.actual_renderer || GpuEngineService.probe.default_gl_renderer || "run test to verify")
                color: mt.pInkSub
                font.family: mt.fontFamily
                font.pixelSize: 12
            }
            Text {
                width: parent.colW
                elide: Text.ElideRight
                text: "Playback: " + (live && live.width > 0 ? (live.width + "×" + live.height + " @ " + live.fps + " fps · drop " + live.droppedFrames) : "Idle / paused")
                color: mt.pInkSub
                font.family: mt.fontFamily
                font.pixelSize: 12
            }
            Text {
                width: parent.colW
                elide: Text.ElideRight
                text: "Render FDs: " + (firstProc
                    ? (firstProc.dri_fds.length > 0 ? firstProc.dri_fds.join(", ") : "none")
                    : "no mpvpaper running")
                color: mt.pInkSub
                font.family: mt.fontFamily
                font.pixelSize: 12
            }
            Text {
                width: parent.colW
                elide: Text.ElideRight
                text: "NVIDIA in mpvpaper: " + (firstProc
                    ? (firstProc.nvidia_fds.length + " FDs · " + firstProc.nvidia_libs.length + " libs")
                    : "0 FDs · 0 libs")
                color: (firstProc && (firstProc.nvidia_fds.length > 0 || firstProc.nvidia_libs.length > 0))
                    ? ScrapbookTheme.accentPink : mt.pInkSub
                font.family: mt.fontFamily
                font.pixelSize: 12
            }
            Text {
                visible: root.nvidiaGpu !== null
                width: parent.colW
                elide: Text.ElideRight
                text: "NVIDIA Power: " + (nvPwr.effective || nvPwr.runtime_status || "unknown")
                    + (nvPwr.power_watts !== null && nvPwr.power_watts !== undefined ? " (" + nvPwr.power_watts + "W)" : "")
                color: mt.pInkSub
                font.family: mt.fontFamily
                font.pixelSize: 12
            }
            Text {
                width: parent.colW
                elide: Text.ElideRight
                text: "Selected GPU Power: " + (pwr.effective || pwr.runtime_status || "unknown")
                color: mt.pInkSub
                font.family: mt.fontFamily
                font.pixelSize: 12
            }
        }

        // Test result banner (actual verified renderer + hwdec from mpv)
        Rectangle {
            visible: testRes.done || testRes.running
            width: parent.width
            implicitHeight: testTxt.implicitHeight + 16
            radius: 12
            color: testRes.running
                ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.14)
                : testRes.ok
                    ? Qt.rgba(mt.accentMint.r, mt.accentMint.g, mt.accentMint.b, 0.18)
                    : Qt.rgba(0.88, 0.34, 0.36, 0.18)

            Text {
                id: testTxt
                x: 12
                y: 8
                width: parent.width - 24
                wrapMode: Text.WordWrap
                color: mt.pInk
                font.family: mt.fontFamily
                font.pixelSize: 12
                text: testRes.running ? "Testing selected GPU, renderer, and video decoder with mpv..."
                    : testRes.ok
                        ? ("Verified: API=" + (testRes.actual_api || st.renderBackend)
                           + (testRes.actual_vulkan_device ? " · Vulkan=" + testRes.actual_vulkan_device : "")
                           + (testRes.actual_renderer ? " · Renderer=" + testRes.actual_renderer : "")
                           + " · Decoder=" + (testRes.actual_hwdec || "no"))
                        : ("Verification failed: " + (testRes.error || "unknown error"))
            }
        }

        Flow {
            width: parent.width
            spacing: 10

            SettingChip {
                icon: testRes.running ? "hourglass_top" : "play_circle"
                label: testRes.running ? "Testing..." : "Test Selected Configuration"
                selected: false
                onClicked: {
                    if (testRes.running)
                        return
                    const vp = root.findTestVideoPath()
                    if (vp === "") {
                        GpuEngineService.testResult = {
                            running: false, done: true, ok: false,
                            actual_renderer: "", actual_vulkan_device: "", actual_hwdec: "", actual_api: "",
                            error: "Select a video wallpaper first so mpv can verify decoding",
                            previousConfig: null
                        }
                        return
                    }
                    GpuEngineService.testConfiguration(vp)
                }
            }

            SettingChip {
                icon: procRep.loading ? "hourglass_top" : "search"
                label: procRep.loading ? "Inspecting..." : "Inspect Live Process"
                selected: false
                onClicked: GpuEngineService.inspectLiveProcesses()
            }

            SettingChip {
                visible: testRes.done && testRes.previousConfig !== null
                icon: "undo"
                label: "Revert"
                selected: false
                onClicked: GpuEngineService.revertTest()
            }

            SettingChip {
                visible: testRes.done && testRes.ok
                icon: "check_circle"
                label: "Keep Applied"
                selected: true
                onClicked: GpuEngineService.clearTestResult()
            }

            SettingChip {
                icon: GpuEngineService.probing ? "sync" : "refresh"
                label: GpuEngineService.probing ? "Detecting..." : "Refresh GPUs"
                selected: false
                onClicked: GpuEngineService.probeNow()
            }
        }
    }
}
