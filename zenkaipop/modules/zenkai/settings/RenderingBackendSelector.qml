import QtQuick
import qs.services

// Rendering backend selector filtered by what the selected GPU actually supports.
SettingChoice {
    id: root

    readonly property var supported: GpuEngineService.engineState.supportedRenderBackends || ["auto", "opengl", "software"]
    readonly property var allOptions: [
        { id: "auto", label: "Automatic", icon: "auto_awesome" },
        { id: "vulkan", label: "Vulkan", icon: "local_fire_department" },
        { id: "opengl", label: "OpenGL", icon: "layers" },
        { id: "software", label: "Software", icon: "developer_board" }
    ]

    label: "Rendering backend"
    sublabel: "Only backends supported by " + (GpuEngineService.engineState.gpuVendor || "your GPU") + " are shown"
    current: GpuEngineService.config.rendering.backend
    options: root.allOptions.filter(o => root.supported.indexOf(o.id) !== -1)
    onPicked: id => GpuEngineService.setRenderBackend(id)
}
