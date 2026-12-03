import QtQuick
import qs.services

// Hardware video decoder selector (independent from rendering backend).
SettingChoice {
    id: root

    readonly property var supported: GpuEngineService.engineState.supportedDecoders || ["auto", "software"]
    readonly property var allOptions: [
        { id: "auto", label: "Automatic", icon: "auto_awesome" },
        { id: "vaapi", label: "VA-API", icon: "memory" },
        { id: "nvdec", label: "NVDEC", icon: "developer_board" },
        { id: "vulkan", label: "Vulkan Video", icon: "local_fire_department" },
        { id: "software", label: "Software", icon: "speed" }
    ]

    label: "Video decoder"
    sublabel: "Independent from rendering; filtered to decoders supported by the selected GPU"
    current: GpuEngineService.config.decoding.backend
    options: root.allOptions.filter(o => root.supported.indexOf(o.id) !== -1)
    onPicked: id => GpuEngineService.setDecoderBackend(id, "")
}
