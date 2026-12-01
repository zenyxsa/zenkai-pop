import QtQuick
import Quickshell
import qs.services
import qs.modules.common

// Cute Bongo Cat companion that drums on two mini bongos whenever music plays.
// Static cat contours paint once on theme/size change into a cached Canvas;
// only lightweight QML paw/drum/head items animate so CPU/GPU cost stays tiny
// even on low-end devices.
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    property bool playing: false
    property bool active: true
    property bool compact: false
    property color accent: mt.accentCyan
    property color accent2: mt.accentMint
    readonly property color blush: (mt.attributeColors && mt.attributeColors.length > 1)
        ? mt.attributeColors[1] : root.accent2

    implicitWidth: root.compact ? 78 : 84
    implicitHeight: 68

    readonly property real s: Math.min(width / 84, height / 58)
    readonly property bool animating: root.active && root.playing && SettingsService.animationsEnabled

    // Cadence pattern: left, right, left, both, right, left -> expressive drumming without monotony.
    property int beatStep: 0
    readonly property int pat: root.beatStep % 6
    readonly property bool leftDown: root.animating && (pat === 0 || pat === 2 || pat === 3 || pat === 5)
    readonly property bool rightDown: root.animating && (pat === 1 || pat === 3 || pat === 4)
    readonly property bool headBob: root.animating && (pat % 2 === 1)

    onPlayingChanged: if (!playing) beatStep = 0
    onActiveChanged: if (!active) beatStep = 0

    Timer {
        id: beatTimer
        interval: SettingsService.reducedEffects ? 230 : 175
        repeat: true
        running: root.animating
        triggeredOnStart: true
        onTriggered: root.beatStep += 1
    }

    Rectangle {
        id: stage
        anchors.fill: parent
        radius: 12
        color: mt.surfaceHover
        border.width: 2
        border.color: mt.line
        antialiasing: true
        clip: true

        // Subtle animated head + torso
        Item {
            id: catGroup
            width: 84 * root.s
            height: 58 * root.s
            anchors.centerIn: parent

            transform: Translate {
                y: root.headBob ? 1.5 * root.s : 0
                Behavior on y {
                    enabled: SettingsService.animationsEnabled
                    NumberAnimation { duration: SettingsService.animMs(95); easing.type: Easing.OutCubic }
                }
            }

            // Static fur silhouette, ears, face and whiskers — repaints only on size/theme change.
            Canvas {
                id: catCanvas
                anchors.fill: parent
                antialiasing: true
                renderStrategy: Canvas.Cooperative

                readonly property color furColor: root.mt.textWhite
                readonly property color inkColor: root.mt.colBorder
                readonly property color cheekColor: root.blush

                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onFurColorChanged: requestPaint()
                onInkColorChanged: requestPaint()
                onCheekColorChanged: requestPaint()

                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset()
                    ctx.scale(root.s, root.s)
                    ctx.lineJoin = "round"
                    ctx.lineCap = "round"

                    // Chubby cat head + pointed ears
                    ctx.beginPath()
                    ctx.moveTo(21, 39)
                    ctx.quadraticCurveTo(21, 24, 26, 20)
                    ctx.lineTo(25, 10)
                    ctx.quadraticCurveTo(25, 7.5, 28, 9.5)
                    ctx.lineTo(35, 15.5)
                    ctx.quadraticCurveTo(42, 13.5, 49, 15.5)
                    ctx.lineTo(56, 9.5)
                    ctx.quadraticCurveTo(59, 7.5, 59, 10)
                    ctx.lineTo(58, 20)
                    ctx.quadraticCurveTo(63, 24, 63, 39)
                    ctx.closePath()

                    ctx.fillStyle = furColor.toString()
                    ctx.fill()
                    ctx.lineWidth = 2.2
                    ctx.strokeStyle = inkColor.toString()
                    ctx.stroke()

                    // Soft blush cheeks
                    ctx.save()
                    ctx.globalAlpha = 0.55
                    ctx.fillStyle = cheekColor.toString()
                    ctx.beginPath()
                    ctx.ellipse(26.5, 24.5, 6.5, 4.2)
                    ctx.fill()
                    ctx.beginPath()
                    ctx.ellipse(51, 24.5, 6.5, 4.2)
                    ctx.fill()
                    ctx.restore()

                    // Eyes
                    ctx.fillStyle = inkColor.toString()
                    ctx.beginPath()
                    ctx.arc(34.5, 23.5, 1.9, 0, Math.PI * 2)
                    ctx.arc(49.5, 23.5, 1.9, 0, Math.PI * 2)
                    ctx.fill()

                    // Classic ':3' cat mouth
                    ctx.strokeStyle = inkColor.toString()
                    ctx.lineWidth = 1.6
                    ctx.beginPath()
                    ctx.arc(40, 26.2, 2.2, 0.1 * Math.PI, 0.95 * Math.PI)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(44.2, 26.2, 2.2, 0.05 * Math.PI, 0.9 * Math.PI)
                    ctx.stroke()

                    // Tiny whiskers
                    ctx.lineWidth = 1.25
                    ctx.beginPath()
                    ctx.moveTo(24, 24)
                    ctx.lineTo(18.5, 22.8)
                    ctx.moveTo(24, 27)
                    ctx.lineTo(18.5, 27.6)
                    ctx.moveTo(60, 24)
                    ctx.lineTo(65.5, 22.8)
                    ctx.moveTo(60, 27)
                    ctx.lineTo(65.5, 27.6)
                    ctx.stroke()
                }
            }
        }

        // Desk surface across foreground
        Rectangle {
            id: desk
            x: -6
            y: 35 * root.s
            width: parent.width + 12
            height: parent.height - y + 6
            rotation: -1.5
            color: mt.surface
            border.width: 2
            border.color: mt.line
            antialiasing: true
        }

        // Left & Right mini bongo drums
        Item {
            id: bongoL
            x: 10 * root.s
            y: (root.leftDown ? 35.5 : 33.5) * root.s
            width: 22 * root.s
            height: 15 * root.s
            rotation: -7
            scale: root.leftDown ? 0.94 : 1.0

            Behavior on y {
                enabled: SettingsService.animationsEnabled
                NumberAnimation { duration: SettingsService.animMs(70); easing.type: Easing.OutCubic }
            }
            Behavior on scale {
                enabled: SettingsService.animationsEnabled
                NumberAnimation { duration: SettingsService.animMs(70); easing.type: Easing.OutCubic }
            }

            Rectangle {
                anchors.fill: parent
                radius: 5 * root.s
                color: mt.chipFill
                border.width: 1.8
                border.color: mt.colBorder
                antialiasing: true
            }
            Rectangle {
                x: 0
                y: 0
                width: parent.width
                height: 6.5 * root.s
                radius: 3.5 * root.s
                color: root.accent
                border.width: 1.8
                border.color: mt.colBorder
                antialiasing: true
            }
        }

        Item {
            id: bongoR
            x: 52 * root.s
            y: (root.rightDown ? 35.5 : 33.5) * root.s
            width: 22 * root.s
            height: 15 * root.s
            rotation: 7
            scale: root.rightDown ? 0.94 : 1.0

            Behavior on y {
                enabled: SettingsService.animationsEnabled
                NumberAnimation { duration: SettingsService.animMs(70); easing.type: Easing.OutCubic }
            }
            Behavior on scale {
                enabled: SettingsService.animationsEnabled
                NumberAnimation { duration: SettingsService.animMs(70); easing.type: Easing.OutCubic }
            }

            Rectangle {
                anchors.fill: parent
                radius: 5 * root.s
                color: mt.chipFill
                border.width: 1.8
                border.color: mt.colBorder
                antialiasing: true
            }
            Rectangle {
                x: 0
                y: 0
                width: parent.width
                height: 6.5 * root.s
                radius: 3.5 * root.s
                color: root.accent2
                border.width: 1.8
                border.color: mt.colBorder
                antialiasing: true
            }
        }

        // Articulated left paw
        Rectangle {
            id: pawL
            x: (root.leftDown ? 17.5 : 14.5) * root.s
            y: (root.leftDown ? 26.5 : 18.5) * root.s
            width: 12.5 * root.s
            height: 14.5 * root.s
            radius: 6.2 * root.s
            rotation: root.leftDown ? 14 : -22
            transformOrigin: Item.Top
            color: mt.textWhite
            border.width: 2
            border.color: mt.colBorder
            antialiasing: true

            Behavior on y {
                enabled: SettingsService.animationsEnabled
                NumberAnimation { duration: SettingsService.animMs(75); easing.type: Easing.OutCubic }
            }
            Behavior on x {
                enabled: SettingsService.animationsEnabled
                NumberAnimation { duration: SettingsService.animMs(75); easing.type: Easing.OutCubic }
            }
            Behavior on rotation {
                enabled: SettingsService.animationsEnabled
                NumberAnimation { duration: SettingsService.animMs(75); easing.type: Easing.OutCubic }
            }

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 2.5 * root.s
                width: 6 * root.s
                height: 4.5 * root.s
                radius: 2.5 * root.s
                color: root.blush
                opacity: 0.75
            }
        }

        // Articulated right paw
        Rectangle {
            id: pawR
            x: (root.rightDown ? 54 : 57) * root.s
            y: (root.rightDown ? 26.5 : 18.5) * root.s
            width: 12.5 * root.s
            height: 14.5 * root.s
            radius: 6.2 * root.s
            rotation: root.rightDown ? -14 : 22
            transformOrigin: Item.Top
            color: mt.textWhite
            border.width: 2
            border.color: mt.colBorder
            antialiasing: true

            Behavior on y {
                enabled: SettingsService.animationsEnabled
                NumberAnimation { duration: SettingsService.animMs(75); easing.type: Easing.OutCubic }
            }
            Behavior on x {
                enabled: SettingsService.animationsEnabled
                NumberAnimation { duration: SettingsService.animMs(75); easing.type: Easing.OutCubic }
            }
            Behavior on rotation {
                enabled: SettingsService.animationsEnabled
                NumberAnimation { duration: SettingsService.animMs(75); easing.type: Easing.OutCubic }
            }

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 2.5 * root.s
                width: 6 * root.s
                height: 4.5 * root.s
                radius: 2.5 * root.s
                color: root.blush
                opacity: 0.75
            }
        }

        // Playful floating music note while actively drumming
        Text {
            id: noteMark
            visible: root.playing
            x: parent.width - width - 5
            y: root.headBob ? 3 : 5
            text: "\u266a"
            color: root.accent
            font.family: mt.fontFamily
            font.pixelSize: 12
            font.weight: Font.ExtraBold
            opacity: root.animating ? 0.9 : 0.65

            Behavior on y {
                enabled: SettingsService.animationsEnabled && !SettingsService.reducedEffects
                NumberAnimation { duration: SettingsService.animMs(110); easing.type: Easing.InOutSine }
            }
        }
    }
}
