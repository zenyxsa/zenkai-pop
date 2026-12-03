import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// GPU mode selector (Auto / Integrated / Dedicated / Custom) + detected GPU status cards.
Column {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)
    width: parent ? parent.width : 600
    spacing: 14

    readonly property var cfg: GpuEngineService.config
    readonly property var gpus: GpuEngineService.probe.gpus || []
    readonly property string selectedPci: GpuEngineService.engineState.gpuPciId || ""

    SettingChoice {
        width: root.width
        label: "GPU selection"
        sublabel: cfg.gpu.mode === "integrated" ? "Force integrated GPU to save battery and keep dGPU suspended"
            : cfg.gpu.mode === "dedicated" ? "Prefer dedicated GPU for rendering"
            : cfg.gpu.mode === "custom" ? "Pick a specific GPU card below"
            : "Automatically chooses integrated GPU on hybrid laptops"
        current: cfg.gpu.mode
        options: [
            { id: "auto", label: "Auto", icon: "auto_awesome" },
            { id: "integrated", label: "Integrated GPU", icon: "memory" },
            { id: "dedicated", label: "Dedicated GPU", icon: "developer_board" },
            { id: "custom", label: "Custom", icon: "tune" }
        ]
        onPicked: id => GpuEngineService.setGpuMode(id, id === "custom" ? root.selectedPci : "")
    }

    Column {
        width: root.width
        spacing: 10
        visible: root.gpus.length > 0

        Repeater {
            model: root.gpus

            delegate: Rectangle {
                required property var modelData
                readonly property bool activePick: modelData.pci_id === root.selectedPci
                readonly property var pwr: modelData.power || ({})
                readonly property bool suspended: pwr.runtime_status === "suspended"

                width: root.width
                implicitHeight: cardCol.implicitHeight + 22
                radius: 18
                color: activePick
                    ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.14)
                    : Qt.rgba(mt.colBorder.r, mt.colBorder.g, mt.colBorder.b, 0.04)
                border.width: activePick ? 2.5 : 1.5
                border.color: activePick ? mt.accentCyan : Qt.rgba(mt.pLine.r, mt.pLine.g, mt.pLine.b, 0.45)

                Behavior on border.color { ColorAnimation { duration: 150 } }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: GpuEngineService.setGpuMode("custom", modelData.pci_id)
                }

                Column {
                    id: cardCol
                    x: 16
                    y: 11
                    width: parent.width - 32
                    spacing: 4

                    Row {
                        width: parent.width
                        spacing: 8

                        MaterialIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: modelData.role === "dedicated" ? "developer_board" : "memory"
                            size: 18
                            color: activePick ? mt.accentCyan : mt.pInk
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.name || modelData.pci_id
                            color: mt.pInk
                            font.family: mt.fontFamily
                            font.pixelSize: 15
                            font.weight: Font.ExtraBold
                            font.styleName: mt.fontStyleBold
                            elide: Text.ElideRight
                            width: Math.min(implicitWidth, parent.width - 170)
                        }

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            height: 22
                            width: badgeTxt.implicitWidth + 14
                            radius: 11
                            color: suspended
                                ? Qt.rgba(mt.accentMint.r, mt.accentMint.g, mt.accentMint.b, 0.22)
                                : Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.22)

                            Text {
                                id: badgeTxt
                                anchors.centerIn: parent
                                text: pwr.effective || pwr.runtime_status || "unknown"
                                color: mt.pInk
                                font.family: mt.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                            }
                        }
                    }

                    Text {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: modelData.vendor + " (" + modelData.role + ") · driver: " + (modelData.driver || "none")
                            + " · node: " + (modelData.render_node || "none")
                            + " · PCI: " + modelData.pci_id
                            + (pwr.utilization !== null && pwr.utilization !== undefined ? " · util: " + pwr.utilization + "%" : "")
                            + (pwr.power_watts !== null && pwr.power_watts !== undefined ? " · " + pwr.power_watts + "W" : "")
                        color: mt.pInkSub
                        font.family: mt.fontFamily
                        font.pixelSize: 12
                    }

                    Text {
                        visible: !!(pwr.awake_reason && pwr.awake_reason !== "" && !suspended)
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: pwr.awake_reason
                        color: mt.pInkSub
                        font.family: mt.fontFamily
                        font.pixelSize: 11
                    }
                }
            }
        }
    }
}
