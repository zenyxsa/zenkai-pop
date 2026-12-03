import QtQuick
import qs.services
import qs.modules.common

// Performance profile selector + FPS & hardware-decode controls.
Column {
    id: root

    width: parent ? parent.width : 600
    spacing: 14

    readonly property var cfg: GpuEngineService.config

    SettingChoice {
        width: root.width
        label: "Performance profile"
        sublabel: cfg.profile === "battery-saver" ? "Prefer iGPU, hardware decode, 30 fps — keeps dGPU asleep"
            : cfg.profile === "balanced" ? "Prefer iGPU, hardware decode, smooth 60 fps playback"
            : cfg.profile === "performance" ? "Allow dedicated GPU + Vulkan for maximum smoothness"
            : "User-defined GPU, rendering, and decoder configuration"
        current: cfg.profile
        options: [
            { id: "battery-saver", label: "Battery Saver", icon: "battery_saver" },
            { id: "balanced", label: "Balanced", icon: "balance" },
            { id: "performance", label: "Performance", icon: "speed" },
            { id: "custom", label: "Custom", icon: "tune" }
        ]
        onPicked: id => GpuEngineService.setProfile(id)
    }

    SettingToggle {
        icon: "hardware"
        label: "Hardware decoding"
        detail: cfg.performance.hardware_decoding ? "Offload video decode to GPU" : "CPU software decode"
        checked: cfg.performance.hardware_decoding
        onToggled: GpuEngineService.setHardwareDecoding(!cfg.performance.hardware_decoding)
    }

    SettingSlider {
        width: Math.floor((root.width - 16) / 2)
        icon: "slow_motion_video"
        label: "Target FPS"
        from: 0
        to: 144
        step: 15
        suffix: " fps"
        specialValue: 0
        specialText: "Native"
        value: cfg.performance.target_fps
        onMoved: v => GpuEngineService.setTargetFps(v)
    }
}
