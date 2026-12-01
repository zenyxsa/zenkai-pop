import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../../common/functions/LyricsMath.js" as LM

// Compact live-lyrics strip for music popups/cards (MediaPopup.qml & DockMediaCard.qml).
// Only requests lyrics and polls the player position while `active` is true (card open).
Rectangle {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    property var player: null
    property bool playing: false
    property bool active: false
    property bool hasTrack: false
    property color accent: mt.accentCyan

    implicitHeight: 68
    radius: 12
    color: mt.surfaceHover
    border.width: 2
    border.color: mt.line
    antialiasing: true
    clip: true

    readonly property bool working: root.active && root.hasTrack && root.player !== null && root.player !== undefined

    readonly property string trackTitle: root.player ? String(root.player.trackTitle ?? "") : ""
    readonly property string trackArtist: root.player ? String(root.player.trackArtist ?? "") : ""
    readonly property string trackAlbum: root.player ? String(root.player.trackAlbum ?? "") : ""
    readonly property real trackLength: (root.player && root.player.lengthSupported) ? Number(root.player.length) : 0
    readonly property string trackUrl: {
        const md = root.player ? root.player.metadata : null
        const u = md ? md["xesam:url"] : undefined
        return typeof u === "string" ? u : ""
    }
    readonly property string trackSig: [root.trackTitle, root.trackArtist, root.trackAlbum, Math.round(root.trackLength), root.trackUrl].join("\u241f")
    readonly property string identSig: [root.trackTitle, root.trackArtist, root.trackUrl].join("\u241f")

    onTrackSigChanged: reqTimer.restart()
    onWorkingChanged: reqTimer.restart()

    Timer {
        id: reqTimer
        interval: 300
        onTriggered: {
            if (root.working && root.trackTitle !== "")
                LyricsService.request(root.trackArtist, root.trackTitle, root.trackAlbum, root.trackLength, root.trackUrl)
        }
    }

    // ===== sync clock =====
    property var clk: LM.clockReset(0, 0)
    property real now: Date.now()
    property real lastPolled: -1
    property int stalePolls: 0

    function poll() {
        const p = root.player
        if (!p || !p.positionSupported)
            return
        p.positionChanged()
        const polled = Number(p.position)
        if (!isFinite(polled))
            return
        const trust = LM.pollTrust(root.lastPolled, polled, root.stalePolls, root.playing)
        root.lastPolled = polled
        root.stalePolls = trust.stale
        if (trust.use)
            root.clk = LM.observe(root.clk, polled, Date.now(), root.playing)
        root.now = Date.now()
    }

    onIdentSigChanged: {
        root.clk = LM.clockReset(0, Date.now())
        root.lastPolled = -1
        root.stalePolls = 0
        root.poll()
    }

    onPlayingChanged: {
        const now = Date.now()
        root.clk = LM.clockReset(LM.estimate(root.clk, now, !root.playing), now)
        root.lastPolled = -1
        root.stalePolls = 0
        root.now = now
        root.poll()
    }

    onActiveChanged: {
        if (root.active) {
            root.lastPolled = -1
            root.stalePolls = 0
            root.poll()
        }
    }

    readonly property var lines: LyricsService.lines
    readonly property bool haveLines: root.working && LyricsService.status === "ready" && root.lines.length > 0

    Timer {
        interval: 250
        repeat: true
        running: root.working
        onTriggered: root.poll()
    }

    Timer {
        interval: SettingsService.reducedEffects ? 250 : 120
        repeat: true
        running: root.haveLines && root.playing && root.active
        onTriggered: root.now = Date.now()
    }

    readonly property real clockT: LM.estimate(root.clk, root.now, root.playing) + 0.2 + LyricsService.syncTotal / 1000
    readonly property int curIndex: root.haveLines ? LM.lineIndexAt(root.lines, root.clockT) : -1

    function textAt(i) {
        const l = (i >= 0 && i < root.lines.length) ? root.lines[i] : null
        return l ? String(l.text ?? "").trim() : ""
    }

    function nextText(i) {
        for (let j = i + 1; j < root.lines.length && j <= i + 3; j++) {
            const t = root.textAt(j)
            if (t !== "")
                return t
        }
        return ""
    }

    readonly property string curLine: {
        if (!root.hasTrack || root.trackTitle === "")
            return "Play a track for live lyrics"
        if (root.haveLines) {
            if (root.curIndex < 0)
                return root.textAt(0) || "\u266a  \u266a  \u266a"
            return root.textAt(root.curIndex) || "\u266a  \u266a  \u266a"
        }
        if (LyricsService.status === "loading")
            return "Fetching lyrics..."
        if (LyricsService.status === "instrumental")
            return "Instrumental track"
        if (LyricsService.status === "offline")
            return "Lyrics offline"
        return "No synced lyrics"
    }

    readonly property string nextLine: {
        if (!root.haveLines)
            return ""
        if (root.curIndex < 0)
            return root.textAt(1)
        return root.nextText(root.curIndex)
    }

    readonly property bool retryable: root.working && !root.haveLines && LyricsService.status !== "loading"

    // Left accent bar
    Rectangle {
        x: 6
        anchors.verticalCenter: parent.verticalCenter
        width: 3
        height: parent.height - 14
        radius: 1.5
        color: root.haveLines ? root.accent : mt.line
        opacity: root.haveLines ? 0.9 : 0.45
    }

    Column {
        anchors.left: parent.left
        anchors.leftMargin: 15
        anchors.right: refreshBtn.visible ? refreshBtn.left : parent.right
        anchors.rightMargin: refreshBtn.visible ? 6 : 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2

        Text {
            id: curText
            width: parent.width
            text: root.curLine
            wrapMode: root.nextLine === "" ? Text.Wrap : Text.NoWrap
            maximumLineCount: root.nextLine === "" ? 2 : 1
            elide: Text.ElideRight
            color: root.haveLines ? mt.ink : mt.inkSub
            font.family: mt.fontFamily
            font.pixelSize: 13
            font.weight: root.haveLines ? Font.ExtraBold : Font.DemiBold
            opacity: root.playing || !root.haveLines ? 1 : 0.72

            Behavior on opacity {
                enabled: SettingsService.animationsEnabled
                NumberAnimation { duration: SettingsService.animMs(140) }
            }
        }

        Text {
            visible: root.nextLine !== ""
            width: parent.width
            text: root.nextLine
            elide: Text.ElideRight
            color: mt.inkSub
            font.family: mt.fontFamily
            font.pixelSize: 12
            font.weight: Font.Medium
        }
    }

    MouseArea {
        id: stripArea
        anchors.fill: parent
        enabled: root.working
        hoverEnabled: true
        cursorShape: root.retryable ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: {
            if (root.retryable)
                LyricsService.refresh()
        }
    }

    Item {
        id: refreshBtn
        visible: root.working && (stripArea.containsMouse || root.retryable)
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        width: 22
        height: 22

        MaterialIcon {
            anchors.centerIn: parent
            name: "refresh"
            size: 14
            color: refreshArea.containsMouse ? mt.ink : mt.inkSub
        }

        MouseArea {
            id: refreshArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: LyricsService.refresh()
        }
    }
}
