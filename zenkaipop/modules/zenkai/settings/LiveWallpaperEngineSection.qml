import QtQuick
import qs.services
import qs.modules.common

// Dedicated settings section for the Live Wallpaper GPU & Rendering Manager.
// Provides a simple 1-click switcher (Intel VA-API / Dedicated GPU / CPU) by
// default, with full profiles, backend controls, and diagnostics under Advanced.
SectionCard {
    id: root

    title: "Live Wallpaper Engine"
    icon: "memory"

    property bool showAdvanced: false

    readonly property var cfg: GpuEngineService.config
    readonly property var st: GpuEngineService.engineState
    readonly property bool hasDedicated: (GpuEngineService.probe.gpus || []).some(g => g.role === "dedicated")

    readonly property string simpleMode: {
        if (!cfg.performance.hardware_decoding || cfg.decoding.backend === "software" || cfg.rendering.backend === "software")
            return "cpu"
        if (cfg.gpu.mode === "dedicated")
            return "dgpu"
        if ((cfg.gpu.mode === "integrated" || cfg.gpu.mode === "auto")
                && (cfg.decoding.backend === "vaapi" || cfg.decoding.backend === "auto")
                && (cfg.rendering.backend === "opengl" || cfg.rendering.backend === "auto"))
            return "intel-vaapi"
        return "custom"
    }

    onVisibleChanged: {
        if (visible)
            GpuEngineService.registerMonitor()
        else
            GpuEngineService.unregisterMonitor()
    }

    Component.onDestruction: {
        if (visible)
            GpuEngineService.unregisterMonitor()
    }

    SettingChoice {
        width: root.innerWidth
        label: "Engine mode"
        sublabel: st.message
        current: root.simpleMode
        options: {
            const list = [
                { id: "intel-vaapi", label: "Intel VA-API", icon: "memory" }
            ]
            if (root.hasDedicated)
                list.push({ id: "dgpu", label: "Dedicated GPU", icon: "developer_board" })
            list.push({ id: "cpu", label: "CPU (Software)", icon: "speed" })
            if (root.simpleMode === "custom" || root.showAdvanced)
                list.push({ id: "custom", label: "Custom", icon: "tune" })
            return list
        }
        onPicked: id => {
            if (id === "custom") {
                root.showAdvanced = true
                return
            }
            GpuEngineService.setSimpleMode(id)
        }
    }

    SettingToggle {
        icon: "tune"
        label: "Advanced GPU & diagnostics"
        detail: root.showAdvanced ? "Showing profiles, backends, and live diagnostics" : "Show per-GPU controls and diagnostics"
        checked: root.showAdvanced
        onToggled: root.showAdvanced = !root.showAdvanced
    }

    Text {
        visible: GpuEngineService.engineState.fallback
        width: root.innerWidth
        wrapMode: Text.WordWrap
        text: GpuEngineService.engineState.message
        color: ScrapbookTheme.accentPink
        font.family: Theme.fontFamily
        font.pixelSize: 14
        font.weight: Font.DemiBold
    }

    Column {
        visible: root.showAdvanced
        width: root.innerWidth
        spacing: 16

        PerformanceProfileSelector {
            width: parent.width
        }

        GpuSelector {
            width: parent.width
        }

        RenderingBackendSelector {
            width: parent.width
        }

        DecoderSelector {
            width: parent.width
        }

        WallpaperDiagnosticsCard {
            width: parent.width
        }
    }
}
