import QtQuick
import Quickshell
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import "../../common/functions/LoadGlyphs.js" as LG

// Pure UI (no Quickshell imports): Status_Bar.qml feeds this the two
// numbers from ResourceSource.qml. Two small badges — CPU and RAM,
// same "icon + text" shape as BatteryIndicator.qml — sitting inside
// one Pill so they read as one widget rather than two separate ones.
// Click opens ResourcePopup.qml with the fuller breakdown.
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    property real cpuPercent: 0
    property real memPercent: 0
    property int cpuWarnThreshold: 85
    property int memWarnThreshold: 85
    property string memUsedLabel: "--"
    property string memTotalLabel: "--"

    // The chip's temperature, whole °C, or -1 when the machine has no readable
    // sensor (ResourceSource.qml returns -1 there). The figure hides itself in
    // that case rather than showing a fake 0°.
    property real cpuTemp: -1
    property int tempWarnThreshold: 85
    readonly property bool hasTemp: root.cpuTemp >= 0
    readonly property string tempLabel: Math.round(root.cpuTemp) + "°"

    // True on a standing bar (left / right edge): the two figures stack,
    // each one an icon over its number.
    property bool vertical: false

    // Which edge the bar is on, so the hover tag opens towards the screen.
    property string barPosition: "top"

    // What the hover tag says. The temperature segment drops out on a machine
    // that has no sensor, so the tag never reads "· --".
    readonly property string tipText: "CPU " + Math.round(root.cpuPercent) + "%"
        + (root.hasTemp ? " · " + root.tempLabel + "C" : "")
        + " · RAM " + Math.round(root.memPercent) + "%"

    signal clicked()

    // True once either figure is running hot enough to flag — used to
    // tint the glyph instead of adding a third color nobody asked for.
    readonly property bool cpuHot: root.cpuWarnThreshold > 0 && cpuPercent >= root.cpuWarnThreshold
    readonly property bool memHot: root.memWarnThreshold > 0 && memPercent >= root.memWarnThreshold
    readonly property bool tempHot: root.tempWarnThreshold > 0 && root.hasTemp && root.cpuTemp >= root.tempWarnThreshold

    // CPU is the chip, RAM the pie that fills with it (LoadGlyphs.js, issue #168).
    readonly property string cpuGlyphName: LG.cpu()
    readonly property string memGlyphName: LG.ram(root.memPercent)
    // The thermometer for the temperature — not a LoadGlyphs pie: a die
    // temperature is not a share of anything, so a filling pie would lie.
    readonly property string tempGlyphName: "device_thermostat"

    implicitWidth: pill.implicitWidth
    implicitHeight: pill.implicitHeight

    Pill {
        id: pill
        anchors.fill: parent
        cornerRadius: mt.radiusBadge
        fillColor: mt.chipFill
        pressed: area.pressed
        hovered: area.containsMouse
        ringWidth: 6   // the bar's pills all share the Utility pill's ring (it was 8 when lying flat)
        implicitWidth: root.vertical ? pill.barVWidth : row.implicitWidth + (pill.capsule ? 20 : 24)
        implicitHeight: root.vertical
            ? vcol.implicitHeight + (pill.capsule ? 4 : 2 * ringWidth) + 12 + mt.shadowOffset
            : mt.pillHeight + mt.shadowOffset

        // Standing bar version: CPU, then RAM, each an icon over its number.
        Column {
            id: vcol
            visible: root.vertical
            anchors.centerIn: parent
            spacing: 6

            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 1
                MaterialIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: root.cpuGlyphName
                    size: 18
                    color: root.cpuHot ? "#e0575b" : mt.chipInk
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.cpuPercent + "%"
                    color: root.cpuHot ? "#e0575b" : mt.chipInk
                    font.family: mt.fontFamily
                    font.pixelSize: mt.fontSizeInfo
                    font.weight: Font.ExtraBold
                    font.styleName: mt.fontStyleBold
                }
            }

            // The chip's temperature sits between CPU and RAM: it belongs to
            // the CPU figure above it. Absent (not zero) on a machine without
            // a sensor, so the stack closes up instead of leaving a hole.
            Column {
                visible: root.hasTemp
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 1
                MaterialIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: root.tempGlyphName
                    size: 18
                    color: root.tempHot ? "#e0575b" : mt.chipInk
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.tempLabel
                    color: root.tempHot ? "#e0575b" : mt.chipInk
                    font.family: mt.fontFamily
                    font.pixelSize: mt.fontSizeInfo
                    font.weight: Font.ExtraBold
                    font.styleName: mt.fontStyleBold
                }
            }

            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 1
                MaterialIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: root.memGlyphName
                    size: 18
                    color: root.memHot ? "#e0575b" : mt.chipInk
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.memPercent + "%"
                    color: root.memHot ? "#e0575b" : mt.chipInk
                    font.family: mt.fontFamily
                    font.pixelSize: mt.fontSizeInfo
                    font.weight: Font.ExtraBold
                    font.styleName: mt.fontStyleBold
                }
            }
        }

        RowLayout {
            id: row
            visible: !root.vertical
            anchors.centerIn: parent
            spacing: 10

            RowLayout {
                spacing: 5
                MaterialIcon {
                    Layout.alignment: Qt.AlignVCenter
                    name: root.cpuGlyphName
                    size: 18
                    color: root.cpuHot ? "#e0575b" : mt.chipInk
                }
                Text {
                    text: root.cpuPercent + "%"
                    color: root.cpuHot ? "#e0575b" : mt.chipInk
                    font.family: mt.fontFamily
                    font.pixelSize: mt.fontSizeInfo
                    font.weight: Font.ExtraBold
                    font.styleName: mt.fontStyleBold
                }
            }

            // Temperature, tucked against the CPU figure it belongs to. Hidden
            // where there is no sensor (see the vertical version above).
            RowLayout {
                visible: root.hasTemp
                spacing: 5
                MaterialIcon {
                    Layout.alignment: Qt.AlignVCenter
                    name: root.tempGlyphName
                    size: 18
                    color: root.tempHot ? "#e0575b" : mt.chipInk
                }
                Text {
                    text: root.tempLabel
                    color: root.tempHot ? "#e0575b" : mt.chipInk
                    font.family: mt.fontFamily
                    font.pixelSize: mt.fontSizeInfo
                    font.weight: Font.ExtraBold
                    font.styleName: mt.fontStyleBold
                }
            }

            RowLayout {
                spacing: 5
                MaterialIcon {
                    Layout.alignment: Qt.AlignVCenter
                    name: root.memGlyphName
                    size: 18
                    color: root.memHot ? "#e0575b" : mt.chipInk
                }
                Text {
                    text: root.memPercent + "%"
                    color: root.memHot ? "#e0575b" : mt.chipInk
                    font.family: mt.fontFamily
                    font.pixelSize: mt.fontSizeInfo
                    font.weight: Font.ExtraBold
                    font.styleName: mt.fontStyleBold
                }
            }
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }

    // The hover tag (BarTip.qml): what the popup behind the click would tell you, at a glance.
    BarTip {
        shown: area.containsMouse
        pressed: area.pressed
        text: root.tipText
        barPosition: root.barPosition
    }
}
