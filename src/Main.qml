import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import Tempo

ApplicationWindow {
    id: win
    width: 350
    height: 440
    minimumWidth: 330
    minimumHeight: 425
    visible: true
    title: "Tempo"
    color: backend.glass
           ? Qt.rgba(theme.background.r, theme.background.g, theme.background.b, 0.72)
           : theme.background

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: win.color
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft

    // The design's few values. Everything grows with the window, so a large
    // or full-screen window reads from across a room; text grows more slowly.
    readonly property real zoom: Math.max(1, Math.min(3, Math.min(width / 350, height / 440)))
    readonly property real textZoom: 1 + (zoom - 1) * 0.6
    readonly property real textL: 13 * textZoom
    readonly property real textM: 11 * textZoom
    readonly property real textS: 10 * textZoom
    readonly property real inkHigh: 0.95
    readonly property real inkMid: 0.65
    readonly property real inkLow: 0.4
    // The accent colour means the beat: accented beats and Play, nothing else.

    function tint(alpha) {
        return Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, alpha)
    }
    function timeLabel(totalSeconds) {
        const seconds = Math.max(0, totalSeconds)
        return Math.floor(seconds / 60) + ":" + (seconds % 60).toString().padStart(2, "0")
    }

    // Focus: while playing, everything but the tempo, the beats, the ramp
    // and Play fades away after a moment, and comes back on any move or change.
    Timer { id: wakeTimer; interval: 2500 }
    function wake() { wakeTimer.restart() }
    readonly property bool resting: backend.playing && !wakeTimer.running
                                    && !presetPopup.visible && !help.visible
    property real chromeOpacity: resting ? 0 : 1
    Behavior on chromeOpacity { NumberAnimation { duration: 400 } }
    Connections {
        target: backend
        function onPlayingChanged() { win.wake() }
        function onConfigRevisionChanged() { win.wake() }
        function onVolumeChanged() { win.wake() }
        function onVisualizationChanged() { win.wake() }
        function onGlassChanged() { win.wake() }
    }

    // Presets

    function presetIsSaved(slot) {
        backend.presetRevision
        return backend.preset(slot).saved === true
    }
    function presetBpmLabel(slot) {
        backend.presetRevision
        const saved = backend.preset(slot)
        if (!saved.saved)
            return qsTr("Empty")
        if (Number(saved.rampMode) === 0)
            return qsTr("%1 BPM").arg(saved.startBpm)
        return qsTr("%1 → %2 BPM").arg(saved.startBpm).arg(saved.endBpm)
    }
    function presetDetailLabel(slot) {
        backend.presetRevision
        const saved = backend.preset(slot)
        if (!saved.saved)
            return ""
        // Stored values come back as text.
        const mode = Number(saved.rampMode)
        const byTime = String(saved.rampByTime) === "true"
        if (mode === 1)
            return qsTr("Gradual") + " · " + (byTime ? qsTr("over %1").arg(timeLabel(Number(saved.rampSeconds)))
                                                     : qsTr("over %Ln bars", "", Number(saved.rampBars)))
        if (mode === 2)
            return qsTr("Stepwise") + " · " + (byTime ? qsTr("every %1").arg(timeLabel(Number(saved.stepSeconds)))
                                                      : qsTr("every %Ln bars", "", Number(saved.barsPerStep)))
        return qsTr("Constant")
    }
    function loadPresetSlot(slot) {
        if (!presetIsSaved(slot))
            return
        backend.loadPreset(slot)
        presetPopup.close()
    }
    // Saving asks for a name at once; Enter keeps it.
    function savePresetSlot(slot) {
        backend.savePreset(slot)
        notify(qsTr("Saved to slot %1").arg(slot + 1))
        if (presetPopup.opened)
            presetPopup.editing = slot
    }
    function togglePopup(popup, other) {
        if (popup.opened) {
            popup.close()
        } else {
            other.close()
            popup.open()
        }
    }

    // What the ramp strip says

    readonly property var modeNames: [qsTr("Constant"), qsTr("Gradual"), qsTr("Stepwise")]
    readonly property string rampIntervalLabel: {
        let interval = ""
        if (backend.rampMode === 1) {
            interval = backend.rampByTime ? qsTr("over %1").arg(backend.rampTimeLabel)
                                          : qsTr("over %Ln bars", "", backend.rampBars)
        } else if (backend.rampMode === 2) {
            const step = (backend.endBpm >= backend.startBpm ? "+" : "−") + backend.stepBpm
            interval = backend.rampByTime ? qsTr("%1 BPM every %2").arg(step).arg(backend.stepTimeLabel)
                                          : qsTr("%1 BPM every %Ln bars", "", backend.barsPerStep).arg(step)
        }
        if (backend.rampEnd === 1)
            return interval + " · " + qsTr("loops")
        if (backend.rampEnd === 2)
            return interval + " · " + qsTr("then stops")
        return interval
    }
    readonly property string rampRemainingLabel: {
        if (backend.rampMode === 0)
            return ""
        return qsTr("%1 left").arg(backend.rampByTime ? timeLabel(backend.rampRemaining)
                                                      : qsTr("%Ln bars", "", backend.rampRemaining))
    }
    // Where the tempo is between the start and the end, 0 to 1.
    readonly property real rampTempoFraction: {
        if (backend.rampMode === 0)
            return 0
        const span = backend.endBpm - backend.startBpm
        if (span === 0)
            return 1 - backend.rampFraction
        return Math.max(0, Math.min(1, (backend.bpm - backend.startBpm) / span))
    }
    readonly property var subdivisionNames: [qsTr("Quarter notes"), qsTr("Eighth notes"), qsTr("Eighth-note triplets"),
                                             qsTr("Sixteenth notes"), qsTr("Sixteenth-note quintuplets"),
                                             qsTr("Sixteenth-note sextuplets")]

    // , and . change how long the ramp runs (or how often it steps); Shift
    // changes it faster. Constant has no ramp, so they do nothing there.
    function nudgeRampLength(direction, big) {
        if (backend.rampMode === 1 && backend.rampByTime)
            backend.nudgeRampSeconds(direction * (big ? 60 : 30))
        else if (backend.rampMode === 1)
            backend.nudgeRampBars(direction * (big ? 4 : 1))
        else if (backend.rampMode === 2 && backend.rampByTime)
            backend.nudgeStepSeconds(direction * (big ? 5 : 1))
        else if (backend.rampMode === 2)
            backend.nudgeBarsPerStep(direction * (big ? 4 : 1))
    }

    function toggleFullScreen() {
        if (win.visibility === Window.FullScreen)
            win.showNormal()
        else
            win.showFullScreen()
    }

    // A short note at the top, for what nothing else on screen shows.
    function notify(text) {
        toast.text = text
        toastTimer.restart()
    }
    Timer { id: toastTimer; interval: 1400 }
    Connections {
        target: backend
        function onVisualizationChanged() {
            win.notify([qsTr("Tunnel"), qsTr("Drops"), qsTr("Trace"), qsTr("Polygon"), qsTr("Jelly"), qsTr("Fractal")][backend.visualization])
        }
        function onRampEndChanged() {
            win.notify(qsTr("At the end: %1").arg([qsTr("hold"), qsTr("loop"), qsTr("stop")][backend.rampEnd]))
        }
        function onSubdivisionChanged() { win.notify(win.subdivisionNames[backend.subdivision - 1]) }
        function onMutedChanged() { win.notify(backend.muted ? qsTr("Clicks muted") : qsTr("Clicks on")) }
        function onGapChanged() {
            win.notify(backend.gapMute > 0 ? qsTr("Gap: %1 bars on, %2 off").arg(backend.gapPlay).arg(backend.gapMute)
                                           : qsTr("Gap off"))
        }
        function onVisualOffsetChanged() {
            const ms = backend.visualOffset
            win.notify(ms === 0 ? qsTr("Beats in time with the clicks")
                       : ms > 0 ? qsTr("Beats %1 ms later").arg(ms) : qsTr("Beats %1 ms earlier").arg(-ms))
        }
        function onTapped(count) { win.notify(qsTr("Tap %1").arg(count)) }
        function onRampFinished() { win.notify(qsTr("Reached %1 BPM").arg(backend.endBpm)) }
    }

    // Shortcuts

    // While a preset's name is typed, the keys are letters.
    readonly property bool typing: presetPopup.editing >= 0
    Shortcut { sequence: "H"; context: Qt.ApplicationShortcut; enabled: !win.typing; onActivated: win.togglePopup(help, presetPopup) }
    Shortcut { sequence: "P"; context: Qt.ApplicationShortcut; enabled: !win.typing; onActivated: win.togglePopup(presetPopup, help) }
    Repeater {
        model: backend.presetSlots
        Item {
            required property int index
            Shortcut {
                sequence: String(index + 1)
                context: Qt.ApplicationShortcut
                enabled: presetPopup.opened && !win.typing
                onActivated: win.loadPresetSlot(index)
            }
            Shortcut {
                sequence: "Ctrl+" + (index + 1)
                context: Qt.ApplicationShortcut
                enabled: presetPopup.opened && !win.typing
                onActivated: win.savePresetSlot(index)
            }
        }
    }
    Shortcut { sequence: "Q"; onActivated: Qt.quit() }
    Shortcut { sequence: "F"; onActivated: win.toggleFullScreen() }
    Shortcut { sequence: "Space"; onActivated: backend.togglePlay() }
    Shortcut { sequences: ["Return", "Enter"]; onActivated: backend.tap() }
    Shortcut { sequence: "R"; onActivated: backend.cycleRampMode() }
    Shortcut { sequence: "T"; onActivated: backend.toggleRampByTime() }
    Shortcut { sequence: "E"; onActivated: backend.cycleRampEnd() }
    Shortcut { sequence: "M"; onActivated: backend.toggleMute() }
    Shortcut { sequence: "Shift+M"; onActivated: backend.cycleGap() }
    Shortcut { sequence: "G"; onActivated: backend.toggleGlass() }
    Shortcut { sequence: "D"; onActivated: backend.cycleSubdivision() }
    Shortcut { sequence: "V"; onActivated: backend.cycleVisualization() }
    Shortcut { sequence: "-"; onActivated: backend.nudgeVolume(-5) }
    Shortcut { sequences: ["=", "+"]; onActivated: backend.nudgeVolume(5) }
    Shortcut { sequence: "Up"; onActivated: backend.nudgeStartBpm(1) }
    Shortcut { sequence: "Down"; onActivated: backend.nudgeStartBpm(-1) }
    Shortcut { sequence: "Shift+Up"; onActivated: backend.nudgeStartBpm(5) }
    Shortcut { sequence: "Shift+Down"; onActivated: backend.nudgeStartBpm(-5) }
    Shortcut { sequence: "PgUp"; onActivated: backend.nudgeEndBpm(1) }
    Shortcut { sequence: "PgDown"; onActivated: backend.nudgeEndBpm(-1) }
    Shortcut { sequence: "Shift+PgUp"; onActivated: backend.nudgeEndBpm(5) }
    Shortcut { sequence: "Shift+PgDown"; onActivated: backend.nudgeEndBpm(-5) }
    Shortcut { sequence: "Ctrl+Left"; onActivated: backend.nudgeVisualOffset(-5) }
    Shortcut { sequence: "Ctrl+Right"; onActivated: backend.nudgeVisualOffset(5) }
    Shortcut { sequence: "Left"; onActivated: backend.nudgeBeatsPerBar(-1) }
    Shortcut { sequence: "Right"; onActivated: backend.nudgeBeatsPerBar(1) }
    Shortcut { sequence: ","; onActivated: win.nudgeRampLength(-1, false) }
    Shortcut { sequence: "."; onActivated: win.nudgeRampLength(1, false) }
    Shortcut { sequence: "Shift+,"; onActivated: win.nudgeRampLength(-1, true) }
    Shortcut { sequence: "Shift+."; onActivated: win.nudgeRampLength(1, true) }
    // [ and ] change how far each Stepwise step moves.
    Shortcut { sequence: "["; enabled: backend.rampMode === 2; onActivated: backend.nudgeStepBpm(-1) }
    Shortcut { sequence: "]"; enabled: backend.rampMode === 2; onActivated: backend.nudgeStepBpm(1) }

    // Pieces

    // Scrolling over a value changes it: a notch (or a touchpad's worth of
    // small moves) is one step, with Shift a bigger one.
    component WheelArea: MouseArea {
        signal stepped(int steps, bool big)
        property real pending: 0
        acceptedButtons: Qt.NoButton
        onWheel: wheel => {
            // Some desktops turn Shift+scroll sideways.
            pending += wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x
            const steps = pending > 0 ? Math.floor(pending / 120) : Math.ceil(pending / 120)
            if (steps !== 0) {
                pending -= steps * 120
                stepped(steps, (wheel.modifiers & Qt.ShiftModifier) !== 0)
            }
        }
    }

    // A value in the settings line: click it, or scroll over it.
    component SettingItem: Label {
        id: setting
        signal activated
        signal stepped(int steps, bool big)
        color: theme.foreground
        opacity: settingArea.containsMouse ? win.inkHigh : win.inkMid
        font.pixelSize: win.textM
        WheelArea {
            id: settingArea
            anchors.fill: parent
            anchors.margins: -4
            acceptedButtons: Qt.LeftButton
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: setting.activated()
            onStepped: (steps, big) => setting.stepped(steps, big)
        }
    }

    component Separator: Label {
        text: "  ·  "
        color: theme.foreground
        opacity: win.inkLow
        font.pixelSize: win.textM
    }

    component Keycap: Rectangle {
        property alias text: keyLabel.text
        implicitWidth: Math.max(implicitHeight, keyLabel.implicitWidth + 12)
        implicitHeight: 22 * win.textZoom
        radius: 5
        color: win.tint(0.035)
        border.color: win.tint(0.2)
        Label {
            id: keyLabel
            anchors.centerIn: parent
            color: theme.foreground
            opacity: win.inkHigh
            font.family: "monospace"
            font.pixelSize: win.textS
            font.bold: true
        }
    }

    // A key and what it opens, at the top; clicking it does the same.
    component Hint: Item {
        id: hint
        property string key
        property string label
        signal activated
        implicitWidth: hintRow.implicitWidth
        implicitHeight: hintRow.implicitHeight
        RowLayout {
            id: hintRow
            spacing: 5
            Keycap { text: hint.key }
            Label {
                text: hint.label
                color: theme.foreground
                opacity: hintArea.containsMouse ? win.inkHigh : win.inkMid
                font.pixelSize: win.textM
            }
        }
        MouseArea {
            id: hintArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: hint.activated()
        }
    }

    // A row of small dots, one per beat: where the bar is, and which beats
    // are accented.
    component BeatDots: Row {
        id: dots
        spacing: 3 * win.zoom
        Repeater {
            model: backend.beatsPerBar
            delegate: Item {
                id: dot
                required property int index
                readonly property bool accented: (backend.accents >> index) & 1
                readonly property bool silent: (backend.silentBeats >> index) & 1
                width: 12 * win.zoom
                height: width
                Rectangle {
                    anchors.centerIn: parent
                    width: (dot.accented ? 9 : 6) * win.zoom
                    height: width
                    radius: width / 2
                    // A silent beat is an empty ring.
                    color: dot.silent ? "transparent" : dot.accented ? theme.accent : theme.foreground
                    border.width: dot.silent ? 1 : 0
                    border.color: theme.foreground
                    opacity: (backend.playing && backend.beat === dot.index + 1 ? 0.95 : 0.3)
                             + (dotArea.containsMouse ? 0.2 : 0)
                }
                // Click a beat to accent it, silence it, or set it back.
                MouseArea {
                    id: dotArea
                    anchors.fill: parent
                    anchors.margins: -2
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: backend.cycleBeat(dot.index)
                }
            }
        }
    }

    // Ticks once a frame with the real time since the last one, in ms, so
    // motion keeps to the clock the clicks keep to, however often frames
    // come.
    component Clock: FrameAnimation {
        property real last: 0
        signal advanced(real ms)
        onRunningChanged: last = 0
        onTriggered: {
            const now = Date.now()
            const ms = last > 0 ? Math.min(100, now - last) : 16
            last = now
            advanced(ms)
        }
    }

    // A drawing that follows the theme. With a unit, draw() works on a
    // unit × unit grid, scaled to the icon's size.
    component Icon: Canvas {
        id: icon
        property var draw
        property real unit: 0
        width: 22
        height: 22
        onPaint: {
            const context = getContext("2d")
            context.setTransform(1, 0, 0, 1, 0, 0)
            context.clearRect(0, 0, width, height)
            if (unit > 0)
                context.scale(width / unit, height / unit)
            draw(context)
        }
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Component.onCompleted: requestPaint()
        Connections {
            target: theme
            function onChanged() { icon.requestPaint() }
        }
    }

    // A beat divided into notes, drawn as they are written: a quarter note;
    // eighths on one beam; sixteenths on two; and a tuplet's number over its
    // beam (an eighth-note triplet, a sixteenth-note quintuplet or sextuplet).
    component Rhythm: Icon {
        id: rhythm
        property int notes: 1
        property real size: 20
        // Drawn on a grid 24 units tall, a note every 9 units.
        readonly property real k: size / 24
        width: (7.6 + (notes - 1) * 9) * k
        height: size
        onNotesChanged: requestPaint()
        draw: context => {
            const n = rhythm.notes
            const beams = n === 1 ? 0 : n === 2 || n === 3 ? 1 : 2
            const tuplet = n === 3 || n === 5 || n === 6 ? n : 0
            const stemTop = 8
            const headY = 20.4
            const headX = i => 3.4 + i * 9
            const stemX = i => headX(i) + 2.7
            context.scale(rhythm.k, rhythm.k)
            context.fillStyle = theme.foreground
            context.strokeStyle = theme.foreground
            for (let i = 0; i < n; ++i) {
                // An oval head, tilted as printed.
                context.save()
                context.translate(headX(i), headY)
                context.rotate(-0.35)
                context.scale(1, 0.7)
                context.beginPath()
                context.arc(0, 0, 3.2, 0, 2 * Math.PI)
                context.fill()
                context.restore()
                context.lineWidth = 1.1
                context.beginPath()
                context.moveTo(stemX(i), headY - 0.6)
                context.lineTo(stemX(i), stemTop)
                context.stroke()
            }
            for (let b = 0; b < beams; ++b)
                context.fillRect(stemX(0) - 0.55, stemTop + b * 3.4, stemX(n - 1) - stemX(0) + 1.1, 2.2)
            if (tuplet) {
                context.font = "bold 7px sans-serif"
                context.textAlign = "center"
                context.fillText(String(tuplet), (stemX(0) + stemX(n - 1)) / 2, 6)
            }
        }
    }

    // The window

    Item {
        id: appContent
        anchors.fill: parent
        visible: !presetPopup.visible && !help.visible
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        // Any move of the mouse brings the faded parts back. Hover events also
        // come while the beats animate under a still pointer, so only a new
        // position counts.
        HoverHandler {
            property point last
            onPointChanged: {
                const position = point.scenePosition
                if (position.x !== last.x || position.y !== last.y) {
                    last = position
                    win.wake()
                }
            }
        }

        Hint {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.margins: 18
            opacity: win.chromeOpacity
            key: "P"
            label: qsTr("Presets")
            onActivated: win.togglePopup(presetPopup, help)
        }

        Hint {
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: 18
            opacity: win.chromeOpacity
            key: "H"
            label: qsTr("Help")
            onActivated: win.togglePopup(help, presetPopup)
        }

        // The scene: the beats drawn across the whole window, behind
        // everything else.
        Item {
            id: beatVisualization
            objectName: "beatView"
            anchors.fill: parent
            // Dimmed through a gap bar, when there are no clicks.
            opacity: backend.playing && backend.silentBar ? 0.35 : 1
            Behavior on opacity { NumberAnimation { duration: 120 } }

            // How long the beat that just began lasts.
            readonly property int beatMs: Math.max(1, Math.round(60000 / backend.bpm))
            // Every scene keeps to a band across the window, between the
            // tempo and the row of beats. A scene centres in the band,
            // reaches as far from its centre as the band is high, and the
            // floor, for scenes that need one, is the bottom of the band.
            readonly property real bandTop: column.y + bpmLabel.y + bpmLabel.height + 12 * win.zoom
            readonly property real bandBottom: column.y + beatRowHolder.y - 6 * win.zoom
            readonly property real focusX: width / 2
            readonly property real focusY: (bandTop + bandBottom) / 2
            readonly property real reach: Math.max(12 * win.zoom, Math.min(width / 2 - 16 * win.zoom, (bandBottom - bandTop) / 2))
            readonly property real floor: bandBottom
            // Beats since Start, so a view can tell one from the next
            // even when a bar has only one.
            property int count: 0
            signal beatStarted(int count)
            Connections {
                target: backend
                function onPlayingChanged() { beatVisualization.count = 0 }
                function onPulseChanged() { beatVisualization.beatStarted(++beatVisualization.count) }
            }

            // Faded well back, so the tempo, the row of beats and the
            // controls stand clearly in front of it.
            Loader {
                anchors.fill: parent
                opacity: 0.32
                sourceComponent: [tunnelView, dropsView, traceView, polygonView, jellyView, fractalView][backend.visualization]
            }
        }

        Label {
            id: toast
            objectName: "toast"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 22
            color: theme.foreground
            font.pixelSize: win.textM
            opacity: toastTimer.running ? win.inkHigh : 0
        }

        Label {
            objectName: "noAudio"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 22
            visible: backend.audioFailed && !toastTimer.running
            text: qsTr("No audio output")
            color: theme.colors.red
            font.pixelSize: win.textM
        }

        ColumnLayout {
            id: column
            anchors.fill: parent
            anchors.margins: 18
            anchors.topMargin: 34
            anchors.bottomMargin: 34
            spacing: 6

            // Room above the block, as much below it, and three times as
            // much in the band between the tempo and the beats, so the band
            // is tall and the block sits in the middle of the window.
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: 0
                Layout.verticalStretchFactor: 1
            }

            // The tempo

            Label {
                id: bpmLabel
                objectName: "bpm"
                Layout.fillWidth: true
                Layout.preferredHeight: 104 * win.zoom
                text: Math.round(backend.bpm).toLocaleString(Qt.locale(), "f", 0)
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: Math.min(100 * win.zoom, (win.width - 40) / (text.length * 0.65))
                font.weight: Font.Bold
                color: theme.foreground

                // Click in time to set the tempo; scroll to change it.
                WheelArea {
                    id: bpmArea
                    anchors.centerIn: parent
                    width: Math.min(parent.width, parent.contentWidth + 40)
                    height: parent.height
                    acceptedButtons: Qt.LeftButton
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: backend.tap()
                    onStepped: (steps, big) => backend.nudgeStartBpm(steps * (big ? 5 : 1))
                }
            }

            // The beats: room for the scene to show through, and a row of
            // dots, one per beat, to click and to scroll.

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 30 * win.zoom
                Layout.preferredHeight: 0
                Layout.verticalStretchFactor: 3

                // Scroll over the middle to change how many beats a bar has.
                WheelArea {
                    anchors.fill: parent
                    onStepped: (steps, big) => backend.nudgeBeatsPerBar(steps)
                }
            }

            Item {
                id: beatRowHolder
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: beatRow.implicitWidth
                implicitHeight: beatRow.implicitHeight
                opacity: backend.playing && backend.silentBar ? 0.35 : 1
                Behavior on opacity { NumberAnimation { duration: 120 } }
                WheelArea {
                    anchors.fill: parent
                    onStepped: (steps, big) => backend.nudgeBeatsPerBar(steps)
                }
                BeatDots {
                    id: beatRow
                    objectName: "beatRow"
                    anchors.centerIn: parent
                }
            }

            // The ramp: start, where the tempo is now, and end, with how
            // long it runs and how much is left.
            ColumnLayout {
                id: rampStrip
                objectName: "rampStrip"
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: 250 * win.textZoom
                Layout.fillWidth: false
                spacing: 2
                opacity: backend.rampMode === 0 ? 0 : 1

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    SettingItem {
                        objectName: "rampStart"
                        text: backend.startBpm
                        onStepped: (steps, big) => backend.nudgeStartBpm(steps * (big ? 5 : 1))
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 12 * win.textZoom

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            height: 2
                            radius: 1
                            color: win.tint(0.2)
                        }
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: rampPosition.x + rampPosition.width / 2
                            height: 2
                            radius: 1
                            color: theme.foreground
                            opacity: win.inkMid
                        }
                        // Kept within the track, so it never meets the numbers.
                        Rectangle {
                            id: rampPosition
                            objectName: "rampPosition"
                            anchors.verticalCenter: parent.verticalCenter
                            width: 9 * win.textZoom
                            height: width
                            radius: width / 2
                            x: (parent.width - width) * win.rampTempoFraction
                            color: theme.foreground
                        }
                    }

                    SettingItem {
                        objectName: "rampEnd"
                        text: backend.endBpm
                        onStepped: (steps, big) => backend.nudgeEndBpm(steps * (big ? 5 : 1))
                    }
                }

                RowLayout {
                    Layout.fillWidth: true

                    // Scroll for the ramp's length; click to switch bars and time.
                    SettingItem {
                        objectName: "rampInterval"
                        Layout.fillWidth: true
                        text: win.rampIntervalLabel
                        elide: Text.ElideRight
                        font.pixelSize: win.textS
                        onActivated: backend.toggleRampByTime()
                        onStepped: (steps, big) => win.nudgeRampLength(steps, big)
                    }

                    Label {
                        objectName: "rampRemaining"
                        text: win.rampRemainingLabel
                        color: theme.foreground
                        opacity: win.inkMid
                        font.pixelSize: win.textS
                    }
                }
            }

            Item { Layout.preferredHeight: 4 }

            // Play, and the three ways the tempo can go

            // Play in the middle; either side of it, the settings that shape
            // the clicks, each one clickable and scrollable: clicks per beat
            // (with the gap bars under it, when on) to the left, the volume
            // to the right. Beats per bar are set on the row of beats, or
            // with ← →.
            Item {
                Layout.fillWidth: true
                implicitHeight: playButton.implicitHeight

                Item {
                    objectName: "settings"
                    anchors.fill: parent
                    opacity: win.chromeOpacity
                    readonly property real gap: playButton.width / 2 + 20 * win.textZoom

                    ColumnLayout {
                        anchors.right: parent.horizontalCenter
                        anchors.rightMargin: parent.gap
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 0

                        // Clicks per beat, written as the notes they are.
                        Item {
                            objectName: "subdivisionSetting"
                            Layout.alignment: Qt.AlignRight
                            readonly property int clicks: backend.subdivision
                            implicitWidth: rhythm.width
                            implicitHeight: rhythm.height
                            opacity: subdivisionArea.containsMouse ? win.inkHigh : win.inkMid
                            Accessible.role: Accessible.Button
                            Accessible.name: win.subdivisionNames[backend.subdivision - 1]

                            Rhythm {
                                id: rhythm
                                notes: backend.subdivision
                                size: win.textM * 2.2
                            }
                            WheelArea {
                                id: subdivisionArea
                                anchors.fill: parent
                                anchors.margins: -4
                                acceptedButtons: Qt.LeftButton
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: backend.cycleSubdivision()
                                onStepped: (steps, big) => backend.nudgeSubdivision(steps)
                            }
                        }
                        // Gap bars: click for the next pattern, scroll for the silent bars.
                        SettingItem {
                            objectName: "gapSetting"
                            Layout.alignment: Qt.AlignRight
                            visible: backend.gapMute > 0
                            text: qsTr("%1 on, %2 off").arg(backend.gapPlay).arg(backend.gapMute)
                            font.pixelSize: win.textS
                            onActivated: backend.cycleGap()
                            onStepped: (steps, big) => backend.nudgeGapMute(steps)
                        }
                    }

                    // Click to mute, scroll for the volume.
                    SettingItem {
                        objectName: "volumeSetting"
                        anchors.left: parent.horizontalCenter
                        anchors.leftMargin: parent.gap
                        anchors.verticalCenter: parent.verticalCenter
                        text: backend.muted ? qsTr("muted") : backend.volume + "%"
                        font.strikeout: backend.muted
                        onActivated: backend.toggleMute()
                        onStepped: (steps, big) => backend.nudgeVolume(steps * 5)
                    }
                }

                Button {
                    id: playButton
                    objectName: "playButton"
                    anchors.centerIn: parent
                    implicitWidth: 48 * win.textZoom
                    implicitHeight: 48 * win.textZoom
                    // Material insets a button 6px top and bottom; a circle needs none.
                    topInset: 0
                    bottomInset: 0
                    leftInset: 0
                    rightInset: 0
                    padding: 0
                    text: backend.playing ? qsTr("Stop") : qsTr("Start")
                    Accessible.name: text
                    focusPolicy: Qt.NoFocus
                    onClicked: backend.togglePlay()

                    background: Rectangle {
                        radius: width / 2
                        color: theme.accent
                    }

                    contentItem: Item {
                        Icon {
                            id: playIcon
                            anchors.centerIn: parent
                            width: 22 * win.textZoom
                            height: width
                            unit: 22
                            draw: context => {
                                context.fillStyle = theme.accentForeground
                                if (backend.playing) {
                                    context.fillRect(5, 4, 4, 14)
                                    context.fillRect(13, 4, 4, 14)
                                } else {
                                    context.beginPath()
                                    context.moveTo(6, 3)
                                    context.lineTo(19, 11)
                                    context.lineTo(6, 19)
                                    context.closePath()
                                    context.fill()
                                }
                            }
                            Connections {
                                target: backend
                                function onPlayingChanged() { playIcon.requestPaint() }
                            }
                        }
                    }

                    // Scroll over the button for the volume.
                    WheelArea {
                        anchors.fill: parent
                        onStepped: (steps, big) => backend.nudgeVolume(steps * 5)
                    }
                }
            }

            Row {
                id: modeSwitch
                objectName: "modeSwitch"
                readonly property string current: win.modeNames[backend.rampMode]
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 4
                spacing: 16 * win.textZoom
                opacity: win.chromeOpacity

                Repeater {
                    model: 3
                    delegate: Label {
                        required property int index
                        readonly property bool selected: backend.rampMode === index
                        text: win.modeNames[index]
                        color: theme.foreground
                        opacity: selected ? win.inkHigh : modeArea.containsMouse ? win.inkMid : win.inkLow
                        font.pixelSize: win.textM
                        font.weight: selected ? Font.DemiBold : Font.Normal
                        Accessible.role: Accessible.RadioButton
                        Accessible.checked: selected
                        Accessible.name: text
                        MouseArea {
                            id: modeArea
                            anchors.fill: parent
                            anchors.margins: -4
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: backend.setRampMode(index)
                        }
                    }
                }
            }

            // As much room below the block as above it, so the tempo, the
            // band, the beats and the controls sit in the middle together.
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: 0
                Layout.verticalStretchFactor: 1
            }
        }
    }

    // The ways of drawing the beats. Each is a scene filling the window,
    // behind the tempo and the controls.

    // Polygon: the bar as a closed polygon with a side per beat, in the
    // middle of the window. Each beat it springs up a little and turns a
    // side's worth on the way, landing on the next side as that beat sounds.
    // Two beats are a bar flipping end over end; one is a ball. When the
    // number of beats changes, the outline flows into the new shape and its
    // turn eases round to sit on a side again, with no jump.
    //
    // The shape is drawn once and only moved and turned (except while it
    // changes shape), and its motion follows a timeline of its own that the
    // clicks steer: a click that comes a little early or late speeds or
    // slows the next beat's turn instead of making the shape jump.
    Component {
        id: polygonView
        Item {
            id: roller
            readonly property int beats: backend.beatsPerBar
            readonly property real cx: beatVisualization.focusX
            readonly property real cy: beatVisualization.focusY
            readonly property real unit: beatVisualization.reach / 68
            readonly property color ink: theme.foreground
            // How far it springs up each beat.
            readonly property real hop: 20 * unit
            // The drawing's size, room for any of the shapes turned any way.
            readonly property real extent: 96 * unit
            onUnitChanged: shape = build(beats)

            // The shape now, and while the number of beats changes, the
            // outline it is flowing from (as radii, see radii()) and how far
            // along that is.
            property var shape: null
            property var fromRadii: null
            property real morph: 1
            // An extra turn, so the shape's turn carries on unbroken through
            // a change of shape: from spinFrom, eased to spinTo, a whole
            // number of the new shape's turns.
            property real spinFrom: 0
            property real spinTo: 0
            readonly property real spin: spinTo + (spinFrom - spinTo) * (1 - morph)

            // The timeline, in beats: where the shape is (position), the beat
            // it is turning towards, and how fast it gets there.
            property real position: 0
            property int target: 0
            property real rate: 0
            // The side down at the start of the beat now, and of the one
            // before; at rest the shape has landed on side 0 from side -1.
            property int side: -1
            property int lastSide: -1

            // Where the shape is now, worked out once a frame by refresh():
            // the side it is turning from, how far over it is (0 to 1), and
            // how high it is.
            property int fromSide: -1
            property real tip: 1
            property real lift: 0
            onPositionChanged: refresh()
            onTargetChanged: refresh()
            onSideChanged: refresh()

            function refresh() {
                const lagging = position < target - 1
                fromSide = lagging ? lastSide : side
                tip = Math.max(0, Math.min(1, position - (target - (lagging ? 2 : 1))))
                lift = 4 * tip * (1 - tip)
            }
            // The turn now, in radians.
            function angle() {
                return shape ? (fromSide + tip) * shape.turn + spin : spin
            }

            property real flash: 0
            property bool flashAccent: false
            property real flashWeight: 0

            Component.onCompleted: shape = build(beats)
            onBeatsChanged: {
                if (!shape)
                    return
                // Flow from what is on screen now, turned as it is now.
                const was = angle()
                fromRadii = radii()
                shape = build(beats)
                // A new bar length starts from beat 1 on the next click; wait there.
                side = -1
                lastSide = -1
                position = target
                refresh()
                const base = angle() - spin
                let from = was - base
                from -= 2 * Math.PI * Math.round(from / (2 * Math.PI))
                spinFrom = from
                spinTo = shape.turn > 0 ? shape.turn * Math.round(from / shape.turn) : 0
                morph = 0
                morphAnimation.restart()
            }

            function point(x, y) { return { x: x, y: y } }

            // A shape at rest with side 0 down, around its centre: its
            // outline, how far it turns in a beat, and whether it is a ball.
            function build(n) {
                const z = unit
                if (n === 1) {
                    const r = 18 * z, outline = []
                    for (let k = 0; k < 96; ++k)
                        outline.push(point(r * Math.cos(2 * Math.PI * k / 96), r * Math.sin(2 * Math.PI * k / 96)))
                    return { ball: true, outline: outline, turn: 0 }
                }
                if (n === 2) {
                    // A bar with round ends.
                    const half = 32 * z, w = 12 * z, outline = []
                    for (let k = 0; k <= 16; ++k) {
                        const a = -Math.PI / 2 + Math.PI * k / 16
                        outline.push(point(half + w / 2 * Math.cos(a), w / 2 * Math.sin(a)))
                    }
                    for (let k = 0; k <= 16; ++k) {
                        const a = Math.PI / 2 + Math.PI * k / 16
                        outline.push(point(-half + w / 2 * Math.cos(a), w / 2 * Math.sin(a)))
                    }
                    return { outline: outline, turn: Math.PI }
                }
                const big = 40 * z, step = 2 * Math.PI / n
                const corners = []
                for (let j = 0; j < n; ++j) {
                    const a = Math.PI / 2 + step / 2 - j * step
                    corners.push(point(big * Math.cos(a), big * Math.sin(a)))
                }
                return { outline: corners, turn: step }
            }

            // An outline as how far it reaches from its centre at evenly
            // spaced angles, so one can flow into another.
            readonly property int samples: 360
            function reach(outline, angle) {
                const dx = Math.cos(angle), dy = Math.sin(angle)
                let best = 0
                for (let k = 0; k < outline.length; ++k) {
                    const p = outline[k], q = outline[(k + 1) % outline.length]
                    const ex = q.x - p.x, ey = q.y - p.y
                    const det = -dx * ey + ex * dy
                    if (Math.abs(det) < 1e-9)
                        continue
                    const t = (-p.x * ey + ex * p.y) / det
                    const s = (dx * p.y - dy * p.x) / det
                    if (t > 0 && s >= -1e-6 && s <= 1 + 1e-6)
                        best = Math.max(best, t)
                }
                return best
            }
            // The shape's own radii, worked out once for each shape.
            property var toRadii: null
            function radii() {
                if (!toRadii) {
                    const radii = []
                    for (let k = 0; k < samples; ++k)
                        radii.push(reach(shape.outline, 2 * Math.PI * k / samples))
                    toRadii = radii
                }
                const to = toRadii
                if (morph >= 1 || !fromRadii)
                    return to
                return to.map((r, k) => fromRadii[k] + (r - fromRadii[k]) * morph)
            }
            // The outline to draw: the shape's own corners, or while it
            // changes, the two flowing together.
            function outlineNow() {
                if (morph >= 1 || !fromRadii)
                    return shape.outline
                return radii().map((r, k) => point(r * Math.cos(2 * Math.PI * k / samples),
                                                   r * Math.sin(2 * Math.PI * k / samples)))
            }

            Connections {
                target: beatVisualization
                function onBeatStarted(count) {
                    roller.lastSide = roller.side
                    roller.side = (backend.beat - 1) % Math.max(1, roller.beats)
                    // Turn from wherever the shape is to land on the next
                    // beat when it is due; far behind (the first beat, or
                    // after a stall), start this beat afresh.
                    if (count <= 1 || roller.target - roller.position > 0.5)
                        roller.position = roller.target
                    roller.target = roller.target + 1
                    roller.rate = (roller.target - roller.position) / beatVisualization.beatMs
                    const i = backend.beat - 1
                    roller.flashAccent = (backend.accents >> i) & 1
                    roller.flashWeight = (backend.silentBeats >> i) & 1 ? 0 : roller.flashAccent ? 1 : 0.6
                    flashAnimation.restart()
                }
            }
            Connections {
                target: backend
                function onPlayingChanged() {
                    flashAnimation.stop()
                    roller.flash = 0
                    roller.side = -1
                    roller.lastSide = -1
                    roller.position = 0
                    roller.target = 0
                    roller.rate = 0
                }
            }
            // Moves the timeline on every frame, never past the beat it is
            // turning towards.
            Clock {
                running: backend.playing
                onAdvanced: ms => roller.position = Math.min(roller.target, roller.position + roller.rate * ms)
            }
            NumberAnimation {
                id: flashAnimation
                target: roller; property: "flash"; from: 1; to: 0
                duration: Math.min(beatVisualization.beatMs, 260)
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                id: morphAnimation
                target: roller; property: "morph"; from: 0; to: 1
                duration: 450
                easing.type: Easing.InOutCubic
            }
            function repaint() {
                for (let k = 0; k < outlines.count; ++k) {
                    const outline = outlines.itemAt(k)
                    if (outline)
                        outline.requestPaint()
                }
            }
            onMorphChanged: repaint()
            onShapeChanged: {
                toRadii = null
                repaint()
            }

            // The shape, in the middle of the window: resting a little low,
            // springing up through the middle on each beat, and swelling
            // a touch as it lands.
            Item {
                id: figure
                width: roller.extent
                height: roller.extent
                x: roller.cx - width / 2
                y: roller.cy - height / 2 + roller.hop * (0.5 - roller.lift)
                rotation: roller.angle() * 180 / Math.PI
                scale: 1 + 0.04 * roller.flash * roller.flashWeight

                // Drawn at twice the size, for clean edges as it turns: the
                // outline, and over it a copy in the accent colour that an
                // accented beat lights.
                Repeater {
                    id: outlines
                    model: 2
                    delegate: Canvas {
                        required property int index
                        readonly property bool accent: index === 1
                        readonly property color ink: accent ? theme.accent : roller.ink
                        width: 2 * roller.extent
                        height: 2 * roller.extent
                        anchors.centerIn: parent
                        scale: 0.5
                        antialiasing: true
                        opacity: accent ? (roller.flashAccent ? roller.flash : 0)
                                        : 0.75 + 0.25 * roller.flash * roller.flashWeight
                        onInkChanged: requestPaint()
                        onPaint: {
                            const context = getContext("2d")
                            context.setTransform(1, 0, 0, 1, 0, 0)
                            context.clearRect(0, 0, width, height)
                            if (!roller.shape)
                                return
                            context.scale(2, 2)
                            context.translate(roller.extent / 2, roller.extent / 2)
                            context.lineJoin = "round"
                            context.beginPath()
                            for (const q of roller.outlineNow())
                                context.lineTo(q.x, q.y)
                            context.closePath()
                            if (!accent) {
                                context.globalAlpha = 0.07
                                context.fillStyle = ink
                                context.fill()
                            }
                            context.globalAlpha = 1
                            context.strokeStyle = ink
                            context.lineWidth = 1.6 * roller.unit
                            context.stroke()
                        }
                    }
                }
            }
        }
    }

    // Drops: small balls falling into still water, seen from the side. The
    // bar lies across the water, beat 1 on the left; each beat is a ball that
    // appears high up a beat ahead and falls, faster and faster, onto its
    // place as its click sounds, so the next one is always in sight. The
    // clicks between beats are smaller balls landing between them; an
    // accented beat is a bigger ball in the accent colour, a silent one a
    // hollow ball that barely stirs the water. Each ball punches the surface
    // down as it hits, throwing up a crown of spray, and a moment later a
    // column of water rises where it went in and lets go of a drop; every
    // drop falls back with a ripple of its own. The ball sinks, slowed at
    // once by the water and then steadily, the bigger the faster, fading as
    // it goes down; for a moment it drags a pocket of air behind it, which
    // pinches off into bubbles that rise back.
    //
    // The water line is one surface: a row of points, each pulled level by
    // its neighbours, so a push travels out along it as waves. Waves from
    // one landing run into the next one's and add up, in step or against
    // it, as on real water; they die away slowly, and fade out towards the
    // ends of the line instead of bouncing back.
    //
    // The drops follow the same steered timeline as the Polygon.
    Component {
        id: dropsView
        Item {
            id: drops
            readonly property int beats: backend.beatsPerBar
            readonly property int clicks: Math.max(1, backend.subdivision)
            // The balls fall from the top of the window, past the tempo,
            // into water a little below the middle of the band, and sink
            // from there to the bottom of the window, behind the controls.
            readonly property real sky: 0
            readonly property real surface: beatVisualization.bandTop + (beatVisualization.floor - beatVisualization.bandTop) * 0.58
            readonly property real depth: Math.max(8 * win.zoom, height - surface)
            // Room for each beat across the water.
            readonly property real slot: Math.min(width - 60 * win.zoom, 440 * win.zoom) / Math.max(beats, 2)

            // The timeline, in beats, as in the Polygon view.
            property real position: 0
            property int target: 0
            property real rate: 0
            // The beat the bar was on at the last click (from 0).
            property int side: -1
            // Seconds of motion, for the sinking balls and the splashes.
            property real clock: 0
            property real lastLanding: -10
            // The balls in the water, the drops of spray in the air, and
            // the bubbles rising: lists changed in place, which the items
            // showing them read again each frame.
            property var sinking: []
            property var spray: []
            property var bubbles: []
            // How strongly things fall, in pixels a second each second.
            readonly property real gravity: 2000 * win.zoom

            onBeatsChanged: side = -1   // The next landing is beat 1.

            function mod(a, b) { return ((a % b) + b) % b }
            // Where along the water a place in the bar lands (in beats from
            // the start of the bar).
            function placeX(along) {
                return width / 2 + (along + 0.5 - beats / 2) * slot
            }
            // A number from 0 to 1 that looks random, the same each time for
            // the same landing (counted in clicks since Play) and purpose, so
            // a ball keeps its quirks from the moment it shows until it sinks.
            function chance(id, purpose) {
                const v = Math.sin(id * 12.9898 + purpose * 78.233) * 43758.5453
                return v - Math.floor(v)
            }
            // The landing m clicks after the last beat began: where in the
            // bar it is, and what kind. It lands a little to one side of its
            // place, by chance, and is a little bigger or smaller; it always
            // lands on its click.
            function landing(m) {
                const along = side + Math.floor(m / clicks)
                const beat = mod(along, beats), click = mod(m, clicks)
                const onBeat = click === 0
                const id = (target - 1) * clicks + m
                return {
                    id: id, beat: beat, onBeat: onBeat,
                    x: placeX(beat + click / clicks) + (chance(id, 1) - 0.5) * slot / (3 * clicks),
                    grow: 0.88 + 0.24 * chance(id, 2),
                    accented: onBeat && ((backend.accents >> beat) & 1),
                    silent: onBeat && ((backend.silentBeats >> beat) & 1)
                }
            }
            function ballSize(l) {
                return (l.onBeat ? (l.accented ? 8 : 6.5) : 4) * l.grow * win.zoom
            }
            // How far below the surface a ball is, some seconds after it went
            // in: it goes in fast, the water slows it within a moment, and it
            // sinks on at a steady speed, the bigger ball the faster.
            function sunk(ball, age) {
                const tau = 0.12
                return ball.sink * age + (ball.entry - ball.sink) * tau * (1 - Math.exp(-age / tau))
            }
            // Where a drop of spray is, some seconds after it set off: x, and
            // how far below the surface (above it, negative).
            function sprayAt(drop, age) {
                return [drop.x + drop.vx * age, drop.y - drop.up * age + gravity * age * age / 2]
            }
            // A drop of spray setting off from x, height above the surface,
            // upwards at some speed and sideways at another; it falls back in
            // with a small ripple.
            function throwDrop(x, height, up, sideways, size) {
                const back = (up + Math.sqrt(up * up + 2 * gravity * height)) / gravity
                spray.push({ x: x, y: -height, up: up, vx: sideways, at: clock, back: back, size: size, done: false })
                while (spray.length > 64)
                    spray.shift()
            }
            function land(m) {
                const l = landing(m)
                const power = l.silent ? 0.2 : !l.onBeat ? 0.45 : l.accented ? 1.4 : 1
                const z = win.zoom
                water.push(l.x, power)
                const sink = (24 + 30 * Math.sqrt(power)) * z
                sinking.push({ x: l.x, at: clock, size: ballSize(l), accented: l.accented, silent: l.silent,
                               onBeat: l.onBeat, drift: (Math.random() - 0.5) * 10 * z,
                               sink: sink, entry: 7 * sink,
                               // The column of water thrown back up after the
                               // ball, and whether it has let go of its drop.
                               // As tall as the hit makes it, give or take a
                               // quarter; a big one now and then lets go of
                               // two drops.
                               jet: power >= 0.45 ? (8 + 14 * power) * (0.75 + 0.5 * chance(l.id, 3)) * z : 0,
                               jetTime: 0.16 + 0.1 * power, jetWidth: (1.3 + 1.2 * power) * z,
                               pinched: power < 1, twin: power >= 1 && chance(l.id, 5) < 0.3 })
                while (sinking.length > 48)
                    sinking.shift()
                // The crown: a few drops thrown up and out as the ball hits.
                const crown = power >= 1 ? 3 + Math.floor(3 * chance(l.id, 4))
                            : power > 0.3 ? 1 + Math.floor(3 * chance(l.id, 4)) : 0
                for (let k = 0; k < crown; ++k) {
                    const side = k % 2 ? 1 : -1
                    const lean = (25 + 40 * Math.random()) * Math.PI / 180
                    const speed = Math.sqrt(2 * gravity * (5 + 8 * power) * z * (0.6 + 0.4 * Math.random()))
                    throwDrop(l.x + side * 0.5 * ballSize(l), 0, speed * Math.cos(lean), side * speed * Math.sin(lean),
                              (1.4 + 0.6 * power) * z)
                }
                // Air carried down with it, rising back as bubbles.
                const count = power >= 1 ? 3 : power > 0.3 ? 1 : 0
                for (let k = 0; k < count; ++k) {
                    const after = 0.04 + 0.16 * Math.random()
                    bubbles.push({ x: l.x + (Math.random() - 0.5) * 3 * z, at: clock + after,
                                   from: Math.max(2 * z, sunk(sinking[sinking.length - 1], after)),
                                   rise: (28 + 22 * Math.random()) * z, size: (1.2 + 1.2 * Math.random()) * z,
                                   wobble: Math.random() * 6.3 })
                }
                while (bubbles.length > 64)
                    bubbles.shift()
                lastLanding = clock
            }

            Connections {
                target: beatVisualization
                function onBeatStarted(count) {
                    drops.side = (backend.beat - 1) % Math.max(1, drops.beats)
                    if (count <= 1 || drops.target - drops.position > 0.5) {
                        // Landing afresh: this beat's drop is already down.
                        drops.position = drops.target
                        drops.target = drops.target + 1
                        drops.land(0)
                    } else {
                        drops.target = drops.target + 1
                    }
                    drops.rate = (drops.target - drops.position) / beatVisualization.beatMs
                }
            }
            Connections {
                target: backend
                function onPlayingChanged() {
                    water.stir()
                    drops.side = -1
                    drops.position = 0
                    drops.target = 0
                    drops.rate = 0
                }
            }
            // Moves the timeline on, landing every drop it passes; keeps the
            // water and the sinking balls moving after Stop until they settle.
            Clock {
                running: backend.playing || water.stirring || drops.clock - drops.lastLanding < 2 + drops.depth / (30 * win.zoom)
                onAdvanced: ms => {
                    drops.clock += ms / 1000
                    if (backend.playing) {
                        const before = drops.position
                        const after = Math.min(drops.target, before + drops.rate * ms)
                        const start = drops.target - 1
                        const first = Math.floor((before - start) * drops.clicks + 1e-6) + 1
                        const last = Math.floor((after - start) * drops.clicks + 1e-6)
                        for (let m = first; m <= last; ++m)
                            drops.land(m)
                        drops.position = after
                    }
                    // The columns letting go of their drops at their height,
                    // and the spray falling back in.
                    for (const ball of drops.sinking) {
                        if (!ball.pinched && drops.clock - ball.at > 0.06 + ball.jetTime / 2) {
                            ball.pinched = true
                            const sideways = (Math.random() - 0.5) * 16 * win.zoom
                            drops.throwDrop(ball.x, ball.jet, Math.sqrt(2 * drops.gravity * 0.3 * ball.jet),
                                            sideways, ball.jetWidth * 1.1)
                            if (ball.twin)
                                drops.throwDrop(ball.x, ball.jet * 0.85, Math.sqrt(2 * drops.gravity * 0.12 * ball.jet),
                                                -sideways * 0.6, ball.jetWidth * 0.8)
                        }
                    }
                    for (const drop of drops.spray) {
                        if (!drop.done && drops.clock - drop.at >= drop.back) {
                            drop.done = true
                            water.push(drops.sprayAt(drop, drop.back)[0], 0.12)
                        }
                    }
                    water.flow(ms / 1000)
                }
            }

            // The depth: a faint wash under the surface, fading downwards.
            Rectangle {
                y: drops.surface
                width: parent.width
                height: drops.depth
                gradient: Gradient {
                    GradientStop { position: 0; color: win.tint(0.08) }
                    GradientStop { position: 1; color: win.tint(0) }
                }
            }
            // The water's surface, as it moves: simulated and drawn in C++
            // (waterline.cpp), as it changes on every frame.
            WaterLine {
                id: water
                readonly property real above: 16 * win.zoom
                y: drops.surface - above
                width: parent.width
                height: 2 * above
                zoom: win.zoom
                thickness: 1.6 * win.zoom
                color: theme.foreground
            }
            // The balls in the air: every landing due within the next beat,
            // each appearing a beat ahead and falling faster as it nears.
            Repeater {
                model: drops.clicks
                Rectangle {
                    readonly property int m: Math.floor((drops.position - (drops.target - 1)) * drops.clicks + 1e-6) + 1 + index
                    readonly property var landing: drops.landing(m)
                    // How far down (0 to 1): a beat to fall, from rest.
                    readonly property real fall: Math.max(0, Math.min(1, 1 - ((drops.target - 1) + m / drops.clicks - drops.position)))
                    readonly property real size: drops.ballSize(landing)
                    visible: backend.playing
                    width: size
                    height: size
                    radius: width / 2
                    x: landing.x - width / 2
                    y: drops.sky + (drops.surface - drops.sky) * fall * fall - height / 2
                    color: landing.silent ? "transparent" : landing.accented ? theme.accent : theme.foreground
                    border.width: landing.silent ? 1.2 * win.zoom : 0
                    border.color: theme.foreground
                    opacity: Math.min(1, fall / 0.15) * (landing.onBeat ? 0.95 : 0.6)
                }
            }

            // The columns of water thrown back up where the balls went in,
            // rising and falling back, standing on the moving surface.
            Repeater {
                model: 48
                Rectangle {
                    readonly property var ball: drops.clock >= 0 ? drops.sinking[index] || null : null
                    readonly property real u: ball && ball.jet > 0 ? (drops.clock - ball.at - 0.06) / ball.jetTime : -1
                    readonly property real rise: u > 0 && u < 1 ? ball.jet * Math.sin(Math.PI * u) : 0
                    readonly property real base: drops.surface + (ball && rise > 0 ? water.levelAt(ball.x) : 0)
                    visible: rise > 0.5
                    width: ball ? ball.jetWidth : 0
                    height: rise + width
                    radius: width / 2
                    x: (ball ? ball.x : 0) - width / 2
                    y: base - rise - width / 2
                    color: theme.foreground
                    opacity: 0.65
                }
            }
            // The spray: drops flying up and out, and falling back in.
            Repeater {
                model: 64
                Rectangle {
                    readonly property var drop: drops.clock >= 0 ? drops.spray[index] || null : null
                    readonly property real age: drop ? drops.clock - drop.at : 9
                    readonly property var at: drop ? drops.sprayAt(drop, age) : [0, 0]
                    visible: drop !== null && age < drop.back
                    width: drop ? drop.size : 0
                    height: width
                    radius: width / 2
                    x: at[0] - width / 2
                    y: drops.surface + at[1] - height / 2
                    color: theme.foreground
                    opacity: 0.75
                }
            }
            // The air each ball drags in behind it: a slim pocket from the
            // surface down to the ball, narrowing as the water closes in, and
            // gone within a moment, leaving the bubbles.
            Repeater {
                model: 48
                Rectangle {
                    readonly property var ball: drops.clock >= 0 ? drops.sinking[index] || null : null
                    readonly property real age: ball ? drops.clock - ball.at : 9
                    readonly property real life: 0.16
                    readonly property real remains: Math.max(0, 1 - age / life)
                    // The ball's top, below the surface.
                    readonly property real deep: ball ? drops.sunk(ball, age) - ball.size / 2 : 0
                    visible: ball !== null && !ball.silent && remains > 0 && deep > 1
                    width: ball ? ball.size * 0.85 * Math.sqrt(remains) : 0
                    height: deep + width / 2
                    radius: width / 2
                    x: (ball ? ball.x : 0) - width / 2
                    y: drops.surface - width / 2
                    color: theme.background
                    border.width: 0.8 * win.zoom
                    border.color: theme.foreground
                    opacity: 0.6 * remains
                }
            }
            // The balls in the water, sinking from where they landed, at a
            // steady speed once the water has slowed them, drifting a little
            // and fading into the depth.
            Repeater {
                model: 48
                Rectangle {
                    readonly property var ball: drops.clock >= 0 ? drops.sinking[index] || null : null
                    readonly property real age: ball ? drops.clock - ball.at : 0
                    // How far down, 0 to 1, from the surface to the bottom.
                    readonly property real down: ball ? Math.min(1, drops.sunk(ball, age) / Math.max(1, drops.depth - width)) : 1
                    visible: ball !== null && down < 1
                    width: ball ? ball.size : 0
                    height: width
                    radius: width / 2
                    x: (ball ? ball.x + ball.drift * down : 0) - width / 2
                    y: drops.surface + (drops.depth - width) * down - height / 2
                    color: !ball || ball.silent ? "transparent" : ball.accented ? theme.accent : theme.foreground
                    border.width: ball && ball.silent ? 1.2 * win.zoom : 0
                    border.color: theme.foreground
                    // Dimmed by the water as it goes in, and more the deeper it goes.
                    opacity: (ball && ball.onBeat ? 0.8 : 0.5) * (1 - 0.4 * Math.min(1, age / 0.15))
                             * (1 - 0.6 * down) * Math.min(1, (1 - down) / 0.15)
                }
            }
            // The bubbles: air the balls carried down, wobbling back up and
            // gone at the surface.
            Repeater {
                model: 64
                Rectangle {
                    readonly property var bubble: drops.clock >= 0 ? drops.bubbles[index] || null : null
                    readonly property real age: bubble ? drops.clock - bubble.at : -1
                    readonly property real below: bubble ? bubble.from - bubble.rise * age : 0
                    visible: bubble !== null && age >= 0 && below > 0
                    width: bubble ? bubble.size : 0
                    height: width
                    radius: width / 2
                    x: (bubble ? bubble.x + 1.2 * win.zoom * Math.sin(bubble.wobble + age * 30) : 0) - width / 2
                    y: drops.surface + below - height / 2
                    color: "transparent"
                    border.width: 0.8 * win.zoom
                    border.color: theme.foreground
                    opacity: 0.5 * Math.min(1, age / 0.1)
                }
            }
        }
    }

    // Trace: the bar as a heart monitor's sweep. A cursor crosses the screen
    // once a bar, drawing a glowing line in which every click is a beat of a
    // heart: a tall spike on a beat, taller and in the accent colour on an
    // accent, a small blip between beats, and nothing on a silent beat.
    // Behind the cursor the line fades like a screen's afterglow; ahead of
    // it is the last bar, dimmer, so the next spike is in sight before the
    // cursor reaches it. A dot rides the line and leaps on each click.
    // Stopped, it flatlines: the cursor sweeps on once more, drawing a flat
    // line over the last beats, then the screen settles, flat and dim.
    //
    // The cursor follows the same steered timeline as the Polygon and the
    // Drops.
    Component {
        id: traceView
        Item {
            id: trace
            readonly property int beats: backend.beatsPerBar
            readonly property int clicks: Math.max(1, backend.subdivision)
            readonly property real start: (width - span) / 2
            readonly property real span: width - 48 * win.zoom
            // An accented spike reaches the top of the band, the dip after
            // a spike the bottom.
            readonly property real amp: Math.max(0.2, (beatVisualization.bandBottom - beatVisualization.bandTop) / 52)
            readonly property real level: beatVisualization.bandTop + 40 * amp
            onLevelChanged: rebuild()
            onAmpChanged: rebuild()
            onSpanChanged: rebuild()
            // The sweep wraps a quarter beat before beat 1, so beat 1's
            // spike is clear of the edge.
            readonly property real lead: 0.25

            // The timeline, in beats, as in the Polygon view.
            property real position: 0
            property int target: 0
            property real rate: 0
            property int side: -1
            // The line, worked out once for the bar: points across it.
            property var line: []
            property real flash: 0
            property bool flashAccent: false
            // Flatlining after Stop: where the cursor was when it stopped
            // (a share of the way across), how much of the screen it has
            // swept flat since, and how far the screen has settled after.
            property real stopCursor: 0
            property real swept: 1
            property real settled: 1
            readonly property bool flatlining: !backend.playing && settled < 1
            // The cursor, a share of the way across.
            function cursorNow() {
                return backend.playing ? (along + lead) / beats : mod(stopCursor + swept, 1)
            }
            // Whether a share of the way across has been swept flat.
            function isFlat(at) {
                if (backend.playing)
                    return false
                if (swept >= 1)
                    return true
                return mod(at - stopCursor, 1) < swept
            }

            onBeatsChanged: {
                side = -1   // The next click is beat 1.
                rebuild()
            }
            onClicksChanged: rebuild()
            onWidthChanged: rebuild()
            Component.onCompleted: rebuild()
            Connections {
                target: win
                function onZoomChanged() { trace.rebuild() }
            }

            function mod(a, b) { return ((a % b) + b) % b }
            function gauss(t, at, width) { return Math.exp(-((t - at) / width) * ((t - at) / width)) }
            // A heartbeat, t beats from its click: a small dip, the spike, a
            // dip below the line, and a slow swell after.
            function heartbeat(t) {
                return -0.12 * gauss(t, -0.045, 0.02) + gauss(t, 0, 0.022)
                       - 0.28 * gauss(t, 0.055, 0.024) + 0.14 * gauss(t, 0.3, 0.08)
            }
            function blip(t) { return gauss(t, 0, 0.016) }
            // How high the line is at a place in the bar (in beats from the
            // start of beat 1), from every click near it, a bar either side too.
            function rise(along) {
                const z = amp
                let y = 0
                for (let j = -1; j <= beats; ++j) {
                    const beat = mod(j, beats)
                    const t = along - j
                    if (t > -0.2 && t < 0.6 && !((backend.silentBeats >> beat) & 1))
                        y += ((backend.accents >> beat) & 1 ? 40 : 30) * z * heartbeat(t)
                    for (let k = 1; k < clicks; ++k) {
                        const u = t - k / clicks
                        if (u > -0.08 && u < 0.08)
                            y += 9 * z * blip(u)
                    }
                }
                return y
            }
            function xAt(along) { return start + (along + lead) / beats * span }
            function rebuild() {
                const points = []
                const step = 1.2 * win.zoom
                for (let x = 0; x <= span; x += step) {
                    const along = x / span * beats - lead
                    points.push({ x: start + x, y: level - rise(along) })
                }
                line = points
                screen.requestPaint()
            }
            // Where the cursor is in the bar, in beats from beat 1.
            readonly property real along: mod(side + position - (target - 1) + lead, beats) - lead

            Connections {
                target: beatVisualization
                function onBeatStarted(count) {
                    trace.side = (backend.beat - 1) % Math.max(1, trace.beats)
                    if (count <= 1 || trace.target - trace.position > 0.5)
                        trace.position = trace.target
                    trace.target = trace.target + 1
                    trace.rate = (trace.target - trace.position) / beatVisualization.beatMs
                    const i = backend.beat - 1
                    if ((backend.silentBeats >> i) & 1)
                        return
                    trace.flashAccent = (backend.accents >> i) & 1
                    flashAnimation.restart()
                }
            }
            Connections {
                target: backend
                function onPlayingChanged() {
                    if (!backend.playing) {
                        // Flatline from where the cursor is now.
                        trace.stopCursor = trace.target > 0 ? trace.mod((trace.along + trace.lead) / trace.beats, 1) : 0
                        trace.swept = trace.target > 0 ? 0 : 1
                        trace.settled = 0
                    }
                    trace.side = -1
                    trace.position = 0
                    trace.target = 0
                    trace.rate = 0
                }
                function onAccentsChanged() { trace.rebuild() }
            }
            Connections {
                target: theme
                function onChanged() { screen.requestPaint() }
            }
            Clock {
                running: backend.playing || trace.flatlining
                onAdvanced: ms => {
                    if (backend.playing) {
                        trace.position = Math.min(trace.target, trace.position + trace.rate * ms)
                    } else if (trace.swept < 1) {
                        // Sweeping on at the tempo it stopped at.
                        trace.swept = Math.min(1, trace.swept + ms / (trace.beats * beatVisualization.beatMs))
                    } else {
                        trace.settled = Math.min(1, trace.settled + ms / 700)
                    }
                }
            }
            NumberAnimation {
                id: flashAnimation
                target: trace; property: "flash"; from: 1; to: 0
                duration: Math.min(450, beatVisualization.beatMs * 0.8)
                easing.type: Easing.OutCubic
            }

            // The screen: the line, drawn once for the bar, at full
            // strength, and the flat line it becomes after Stop; a shader
            // lights them by the sweep each frame, so nothing is redrawn as
            // the cursor moves.
            Item {
                id: screen
                readonly property real margin: 6 * win.zoom
                y: beatVisualization.bandTop - margin
                width: parent.width
                height: Math.max(1, beatVisualization.bandBottom - beatVisualization.bandTop + 2 * margin)
                function requestPaint() {
                    lineArt.requestPaint()
                    flatArt.requestPaint()
                }
                // A line through points: a soft wide glow, then the line itself.
                function stroke(context, points, from, to, colour) {
                    context.beginPath()
                    for (let i = from; i <= to; ++i)
                        context.lineTo(points[i].x, points[i].y - y)
                    context.lineJoin = "round"
                    context.lineCap = "round"
                    context.lineWidth = 5 * win.zoom
                    context.strokeStyle = Qt.rgba(colour.r, colour.g, colour.b, 0.16)
                    context.stroke()
                    context.lineWidth = 1.7 * win.zoom
                    context.strokeStyle = colour
                    context.stroke()
                }
                Canvas {
                    id: lineArt
                    anchors.fill: parent
                    visible: false
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onPaint: {
                        const context = getContext("2d")
                        context.clearRect(0, 0, width, height)
                        const points = trace.line
                        if (points.length < 2)
                            return
                        screen.stroke(context, points, 0, points.length - 1, theme.foreground)
                        // Accented beats' spikes again, in the accent colour.
                        const perBeat = (points.length - 1) / trace.beats
                        for (let j = 0; j < trace.beats; ++j) {
                            if (!((backend.accents >> j) & 1) || ((backend.silentBeats >> j) & 1))
                                continue
                            const centre = (j + trace.lead) * perBeat
                            screen.stroke(context, points, Math.max(0, Math.floor(centre - 0.09 * perBeat)),
                                          Math.min(points.length - 1, Math.ceil(centre + 0.11 * perBeat)), theme.accent)
                        }
                    }
                }
                Canvas {
                    id: flatArt
                    anchors.fill: parent
                    visible: false
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onPaint: {
                        const context = getContext("2d")
                        context.clearRect(0, 0, width, height)
                        const level = trace.level
                        screen.stroke(context, [{ x: trace.start, y: level }, { x: trace.start + trace.span, y: level }],
                                      0, 1, theme.foreground)
                    }
                }
                ShaderEffect {
                    anchors.fill: parent
                    property var line: ShaderEffectSource { sourceItem: lineArt; hideSource: true }
                    property var flatLine: ShaderEffectSource { sourceItem: flatArt; hideSource: true }
                    property real start: trace.start / Math.max(1, width)
                    property real span: trace.span / Math.max(1, width)
                    property real cursor: trace.cursorNow()
                    property real gap: 9 * win.zoom / Math.max(1, trace.span)
                    property real playing: backend.playing ? 1 : 0
                    property real settle: trace.swept < 1 ? 0 : trace.settled
                    property real stopCursor: trace.stopCursor
                    property real swept: trace.swept
                    fragmentShader: "qrc:/shaders/trace.frag.qsb"
                }
            }

            // The dot on the line at the cursor, with a halo that swells on a click.
            Rectangle {
                id: halo
                visible: backend.playing
                width: (8 + 18 * trace.flash) * win.zoom
                height: width
                radius: width / 2
                x: dot.x + dot.width / 2 - width / 2
                y: dot.y + dot.height / 2 - height / 2
                color: trace.flashAccent ? theme.accent : theme.foreground
                opacity: 0.35 * trace.flash
            }
            Rectangle {
                id: dot
                visible: backend.playing || trace.swept < 1
                width: 6 * win.zoom
                height: width
                radius: width / 2
                x: (backend.playing ? trace.xAt(trace.along) : trace.start + trace.mod(trace.stopCursor + trace.swept, 1) * trace.span) - width / 2
                y: (backend.playing ? trace.level - trace.rise(trace.along) : trace.level) - height / 2
                color: theme.foreground
            }
        }
    }

    // Jelly: a soft blob hopping along the bar, one place per beat, beat 1
    // on the left. On each click it springs off for the next beat's place,
    // flies in an arc and lands there as that beat's click sounds, squashing
    // and wobbling; from the last beat it leaps all the way back to beat 1.
    // An accented landing flashes it in the accent colour.
    //
    // It is a real soft body: a ring of points under gravity, on a floor at
    // the bottom of the band, that keep their spacing; the blob's area, as
    // jelly can't be squeezed, so it bulges where it is pressed; a smooth
    // skin; and, loosely, its round shape, however it has turned. It is lit
    // from above on the left, with a soft shine that squashes with it. Each hop is thrown with just the speed and
    // gravity to land on time, so at a fast tempo it hops lower.
    Component {
        id: jellyView
        Item {
            id: jelly
            readonly property int beats: backend.beatsPerBar
            readonly property real floorY: beatVisualization.floor
            // Room for each beat along the floor, and the blob's size.
            readonly property real slot: Math.min(width - 60 * win.zoom, 440 * win.zoom) / Math.max(beats, 2)
            readonly property real radius: Math.max(5 * win.zoom, Math.min(beatVisualization.reach * 0.36, slot * 0.3))
            // How high a hop rises at most: the band, less the blob.
            readonly property real rise: Math.max(4 * win.zoom, floorY - beatVisualization.bandTop - 2.2 * radius)
            readonly property int count: 32
            // The points: where each is now and was a step ago (the step's
            // motion is their difference), and where each sits round the
            // middle at rest.
            property var xs: []
            property var ys: []
            property var oldXs: []
            property var oldYs: []
            property var shape: []
            property real area: 1
            property real gravity: 1000
            // The accent flash, and whether it is still moving.
            property real flash: 0
            property bool accentFlash: false
            property bool moving: true
            readonly property real tick: 1 / 240

            function placeX(beat) {
                return width / 2 + (beat + 0.5 - beats / 2) * slot
            }
            function centre() {
                let x = 0, y = 0
                for (let i = 0; i < count; ++i) {
                    x += xs[i]
                    y += ys[i]
                }
                return { x: x / count, y: y / count }
            }
            function areaOf() {
                let sum = 0
                for (let i = 0; i < count; ++i) {
                    const j = (i + 1) % count
                    sum += xs[i] * ys[j] - xs[j] * ys[i]
                }
                return Math.abs(sum) / 2
            }
            // A new body, resting on the floor at x.
            function build(x) {
                const r = radius
                shape = []
                xs = []
                ys = []
                for (let i = 0; i < count; ++i) {
                    const a = 2 * Math.PI * i / count
                    shape.push({ x: r * Math.cos(a), y: r * Math.sin(a) })
                    xs.push(x + r * Math.cos(a))
                    ys.push(floorY - r + r * Math.sin(a))
                }
                oldXs = xs.slice()
                oldYs = ys.slice()
                area = Math.PI * r * r
                moving = true
            }
            Component.onCompleted: build(width / 2)
            // Kept in the middle as the window gets its size, until it first
            // hops; and brought back there if the window shrinks past it.
            property bool hopped: false
            onWidthChanged: {
                if (xs.length) {
                    const x = centre().x
                    if (!hopped || x < radius || x > width - radius)
                        build(width / 2)
                }
            }
            onRadiusChanged: if (xs.length) build(centre().x)
            onFloorYChanged: if (xs.length) build(centre().x)

            // Throws the blob to land at x one beat from now.
            function hop(x) {
                hopped = true
                const seconds = beatVisualization.beatMs / 1000
                const c = centre()
                const restY = floorY - radius
                // As high as a steady gravity throws it in a beat: the band
                // at a slow tempo, lower when fast. Gravity is then set to
                // bring it down on time.
                const height = Math.min(rise, 2400 * win.zoom * seconds * seconds / 8)
                gravity = 8 * height / (seconds * seconds)
                const vx = (x - c.x) / seconds
                const vy = (restY - c.y - gravity * seconds * seconds / 2) / seconds
                const was = centreOld()
                for (let i = 0; i < count; ++i) {
                    // Keep a little of each point's own wobble.
                    const wobbleX = (xs[i] - oldXs[i]) - (c.x - was.x)
                    const wobbleY = (ys[i] - oldYs[i]) - (c.y - was.y)
                    oldXs[i] = xs[i] - vx * tick - 0.78 * wobbleX
                    oldYs[i] = ys[i] - vy * tick - 0.78 * wobbleY
                }
                moving = true
            }
            function centreOld() {
                let x = 0, y = 0
                for (let i = 0; i < count; ++i) {
                    x += oldXs[i]
                    y += oldYs[i]
                }
                return { x: x / count, y: y / count }
            }

            // Moves the body on, in small even steps: gravity and the floor,
            // then pulling the points back towards their spacing, the
            // blob's area and its round shape, a little each step, so it
            // squashes and wobbles back.
            // Time not yet stepped through: the body moves in even steps.
            property real carry: 0
            function step(seconds) {
                const dt = tick
                carry = Math.min(carry + seconds, 0.1)
                if (carry < dt)
                    return
                // Held in locals, with scratch arrays made once: reading the
                // properties, or making arrays, in the loops is slow.
                const n = count, xs = jelly.xs, ys = jelly.ys, oldXs = jelly.oldXs, oldYs = jelly.oldYs
                const shape = jelly.shape, floor = floorY, fall = gravity * dt * dt, whole = area
                const rest = 2 * radius * Math.sin(Math.PI / n)
                const nx = new Float64Array(n), ny = new Float64Array(n)
                const sx = new Float64Array(n), sy = new Float64Array(n)
                for (; carry >= dt; carry -= dt) {
                    for (let i = 0; i < n; ++i) {
                        const vx = (xs[i] - oldXs[i]) * 0.998, vy = (ys[i] - oldYs[i]) * 0.998
                        oldXs[i] = xs[i]
                        oldYs[i] = ys[i]
                        xs[i] += vx
                        ys[i] += vy + fall
                    }
                    for (let pass = 0; pass < 3; ++pass) {
                        // Its round shape, loosely, however it has turned:
                        // each point is drawn towards where it sits on the
                        // round blob turned to fit the points best.
                        let cx = 0, cy = 0
                        for (let i = 0; i < n; ++i) {
                            cx += xs[i]
                            cy += ys[i]
                        }
                        cx /= n
                        cy /= n
                        let dot = 0, cross = 0
                        for (let i = 0; i < n; ++i) {
                            const px = xs[i] - cx, py = ys[i] - cy
                            dot += shape[i].x * px + shape[i].y * py
                            cross += shape[i].x * py - shape[i].y * px
                        }
                        const turn = Math.atan2(cross, dot), cos = Math.cos(turn), sin = Math.sin(turn)
                        for (let i = 0; i < n; ++i) {
                            const gx = cx + shape[i].x * cos - shape[i].y * sin
                            const gy = cy + shape[i].x * sin + shape[i].y * cos
                            xs[i] += (gx - xs[i]) * 0.006
                            ys[i] += (gy - ys[i]) * 0.006
                        }
                        // Its area: jelly can't be squeezed, so where it is
                        // pressed in, the skin is pushed out square to
                        // itself all round, and it bulges at the sides.
                        let twice = 0
                        for (let i = 0; i < n; ++i) {
                            const j = (i + 1) % n
                            twice += xs[i] * ys[j] - xs[j] * ys[i]
                        }
                        const push = 0.5 * (whole - Math.abs(twice) / 2) / (n * rest)
                        for (let i = 0; i < n; ++i) {
                            const a = (i + n - 1) % n, b = (i + 1) % n
                            const tx = xs[b] - xs[a], ty = ys[b] - ys[a]
                            const d = Math.max(1e-6, Math.hypot(tx, ty))
                            // Outward, for points going round as they do.
                            nx[i] = ty / d
                            ny[i] = -tx / d
                        }
                        for (let i = 0; i < n; ++i) {
                            xs[i] += nx[i] * push
                            ys[i] += ny[i] * push
                        }
                        // The skin's tension: each point drawn a little
                        // towards the line between its neighbours, which
                        // smooths out small kinks and leaves the big, slow
                        // wobbles of the whole blob.
                        for (let i = 0; i < n; ++i) {
                            sx[i] = xs[i]
                            sy[i] = ys[i]
                        }
                        for (let i = 0; i < n; ++i) {
                            const a = (i + n - 1) % n, b = (i + 1) % n
                            xs[i] += ((sx[a] + sx[b]) / 2 - sx[i]) * 0.12
                            ys[i] += ((sy[a] + sy[b]) / 2 - sy[i]) * 0.12
                        }
                        // The spacing of neighbours round the edge.
                        for (let i = 0; i < n; ++i) {
                            const j = (i + 1) % n
                            const dx = xs[j] - xs[i], dy = ys[j] - ys[i]
                            const d = Math.max(1e-6, Math.hypot(dx, dy))
                            const k = 0.11 * (d - rest) / d
                            xs[i] += dx * k
                            ys[i] += dy * k
                            xs[j] -= dx * k
                            ys[j] -= dy * k
                        }
                        // The floor: no bounce, and it grips.
                        for (let i = 0; i < n; ++i) {
                            if (ys[i] > floor) {
                                ys[i] = floor
                                oldYs[i] = floor
                                oldXs[i] = xs[i] - (xs[i] - oldXs[i]) * 0.4
                            }
                        }
                    }
                }
                let most = 0
                for (let i = 0; i < n; ++i)
                    most = Math.max(most, Math.abs(xs[i] - oldXs[i]), Math.abs(ys[i] - oldYs[i]))
                moving = most > 0.02
            }

            Connections {
                target: beatVisualization
                function onBeatStarted(count) {
                    const beat = (backend.beat - 1) % Math.max(1, jelly.beats)
                    // It lands on this beat now; flash if it is accented.
                    jelly.accentFlash = (backend.accents >> beat) & 1
                    if (jelly.accentFlash && count > 1)
                        flashAnimation.restart()
                    jelly.hop(jelly.placeX((beat + 1) % jelly.beats))
                }
            }
            Connections {
                target: backend
                function onPlayingChanged() { jelly.moving = true }
            }
            Clock {
                running: backend.playing || jelly.moving
                onAdvanced: ms => {
                    jelly.step(ms / 1000)
                    jelly.middleX = jelly.centre().x
                    body.requestPaint()
                }
            }
            NumberAnimation {
                id: flashAnimation
                target: jelly; property: "flash"; from: 1; to: 0
                duration: Math.min(beatVisualization.beatMs, 300)
                easing.type: Easing.OutCubic
            }

            // Where the blob's middle is across the window, to move the
            // canvas with it.
            property real middleX: width / 2

            // Only as big as the blob needs, from the top of its highest hop
            // to its shadow on the floor, and moved along with it: a canvas
            // the size of the window took most of the time to clear and send
            // to the screen each frame.
            Canvas {
                id: body
                x: Math.round(jelly.middleX - width / 2)
                y: Math.round(jelly.floorY + 6 * win.zoom - height)
                width: Math.ceil(5 * jelly.radius)
                height: Math.ceil(jelly.rise + 4 * jelly.radius + 6 * win.zoom)
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onPaint: {
                    const context = getContext("2d")
                    context.setTransform(1, 0, 0, 1, 0, 0)
                    context.globalAlpha = 1
                    context.clearRect(0, 0, width, height)
                    const n = jelly.count, xs = jelly.xs, ys = jelly.ys
                    if (xs.length !== n)
                        return
                    // Drawn in the view's coordinates.
                    context.setTransform(1, 0, 0, 1, -x, -y)
                    const z = win.zoom, fg = theme.foreground
                    const c = jelly.centre()
                    const r = jelly.radius
                    // How wide and tall it is now, for the shadow and the shine.
                    let left = xs[0], right = xs[0], top = ys[0], bottom = ys[0]
                    for (let i = 1; i < n; ++i) {
                        left = Math.min(left, xs[i])
                        right = Math.max(right, xs[i])
                        top = Math.min(top, ys[i])
                        bottom = Math.max(bottom, ys[i])
                    }
                    const wide = (right - left) / 2, tall = (bottom - top) / 2
                    // A shadow under it, smaller and fainter the higher it is,
                    // and spreading as it squashes.
                    const up = Math.max(0, Math.min(1, (jelly.floorY - r - c.y) / jelly.rise))
                    context.globalAlpha = 0.14 * (1 - 0.7 * up)
                    context.fillStyle = fg
                    context.beginPath()
                    const sw = wide * (1.1 - 0.5 * up), sh = 2.2 * z
                    context.ellipse(c.x - sw, jelly.floorY + 2 * z - sh, 2 * sw, 2 * sh)
                    context.fill()
                    // The body, smooth through the midpoints between points.
                    context.beginPath()
                    const mid = i => ({ x: (xs[i] + xs[(i + 1) % n]) / 2, y: (ys[i] + ys[(i + 1) % n]) / 2 })
                    const start = mid(n - 1)
                    context.moveTo(start.x, start.y)
                    for (let i = 0; i < n; ++i) {
                        const m = mid(i)
                        context.quadraticCurveTo(xs[i], ys[i], m.x, m.y)
                    }
                    context.closePath()
                    // Lit from above on the left: the gel glows a little
                    // where the light comes through, and darkens away from it.
                    const lightX = c.x - 0.35 * wide, lightY = c.y - 0.45 * tall
                    const glow = context.createRadialGradient(lightX, lightY, 0, lightX, lightY, 2 * Math.max(wide, tall))
                    glow.addColorStop(0, Qt.rgba(fg.r, fg.g, fg.b, 0.22))
                    glow.addColorStop(1, Qt.rgba(fg.r, fg.g, fg.b, 0.04))
                    context.globalAlpha = 1
                    context.fillStyle = glow
                    context.fill()
                    context.globalAlpha = 0.85
                    context.lineWidth = 1.4 * z
                    context.strokeStyle = fg
                    context.stroke()
                    // The shine: a soft highlight near the top, squashed and
                    // stretched with the body.
                    context.save()
                    context.translate(c.x - 0.38 * wide, c.y - 0.5 * tall)
                    context.scale(0.36 * wide, 0.22 * tall)
                    // Light in any theme: the text colour is light on a dark
                    // theme, and on a light one the background is.
                    const light = theme.light ? theme.background : fg
                    const shine = context.createRadialGradient(0, 0, 0, 0, 0, 1)
                    shine.addColorStop(0, Qt.rgba(light.r, light.g, light.b, theme.light ? 0.9 : 0.5))
                    shine.addColorStop(1, Qt.rgba(light.r, light.g, light.b, 0))
                    context.fillStyle = shine
                    context.globalAlpha = 1
                    context.beginPath()
                    context.arc(0, 0, 1, 0, 2 * Math.PI)
                    context.fill()
                    context.restore()
                    if (jelly.flash > 0.02 && jelly.accentFlash) {
                        context.globalAlpha = jelly.flash
                        context.strokeStyle = theme.accent
                        context.lineWidth = 2 * z
                        context.stroke()
                    }
                }
            }
        }
    }

    // Fractal: an endless dive into a whirl of nested polygons, a side for
    // each beat (three at least), drawn as fine outlines. Each polygon's
    // corners sit a little way along the edges of the one around it, so it
    // is a little smaller and turned: the corners trace spirals curling into
    // the middle. The whirl looks the
    // same at every depth, so the view can zoom in forever: each beat it
    // dives twice as deep, turning with the spirals, and lands on the click
    // where it started, a few rings down. Each beat owns a band of rings, so
    // the beats run outward as it dives: an accented beat's in the accent
    // colour, a silent beat's faint.
    //
    // It follows the same steered timeline as the other moving views, a
    // little faster just after each click.
    Component {
        id: fractalView
        Item {
            id: fractal
            readonly property int beats: backend.beatsPerBar
            readonly property int sides: Math.max(3, beats)
            // How far along each edge the next polygon's corners sit, so
            // that each is about 0.8 times the size of the one around it
            // whatever its sides; how much smaller and how far turned that
            // makes it; and how many rings a beat dives, about twice as deep.
            readonly property real along: {
                const c = Math.cos(2 * Math.PI / sides)
                // (1 - f + f c)^2 + (f s)^2 = 0.8^2, for f.
                const qa = 2 - 2 * c, qb = -(2 - 2 * c), qc = 1 - 0.8 * 0.8
                const disc = qb * qb - 4 * qa * qc
                // Many sides cannot shrink that much (halfway along is the
                // most): then as near as they can.
                return disc > 0 ? (-qb - Math.sqrt(disc)) / (2 * qa) : 0.35
            }
            readonly property real shrink: Math.hypot(1 - along + along * Math.cos(2 * Math.PI / sides),
                                                      along * Math.sin(2 * Math.PI / sides))
            readonly property real turn: Math.atan2(along * Math.sin(2 * Math.PI / sides),
                                                    1 - along + along * Math.cos(2 * Math.PI / sides))
            readonly property int perBeat: Math.max(1, Math.round(Math.log(0.5) / Math.log(shrink)))

            // The timeline, in beats, as in the Polygon view.
            property real position: 0
            property int target: 0
            property real rate: 0
            property int side: 0
            property real flash: 0

            function mod(a, b) { return ((a % b) + b) % b }

            Connections {
                target: beatVisualization
                function onBeatStarted(count) {
                    fractal.side = (backend.beat - 1) % Math.max(1, fractal.beats)
                    if (count <= 1 || fractal.target - fractal.position > 0.5)
                        fractal.position = fractal.target
                    fractal.target = fractal.target + 1
                    fractal.rate = (fractal.target - fractal.position) / beatVisualization.beatMs
                    if (!((backend.silentBeats >> (backend.beat - 1)) & 1))
                        flashAnimation.restart()
                }
            }
            Connections {
                target: backend
                function onPlayingChanged() {
                    fractal.side = 0
                    fractal.position = 0
                    fractal.target = 0
                    fractal.rate = 0
                    screen.requestPaint()
                }
                function onAccentsChanged() { screen.requestPaint() }
                function onBeatsPerBarChanged() { screen.requestPaint() }
            }
            Connections {
                target: theme
                function onChanged() { screen.requestPaint() }
            }
            Clock {
                running: backend.playing
                onAdvanced: ms => {
                    fractal.position = Math.min(fractal.target, fractal.position + fractal.rate * ms)
                    screen.requestPaint()
                }
            }
            NumberAnimation {
                id: flashAnimation
                target: fractal; property: "flash"; from: 1; to: 0
                duration: Math.min(beatVisualization.beatMs, 380)
                easing.type: Easing.OutCubic
            }

            // Only as big as the band, with hairlines, and in a big window
            // drawn at down to half the resolution and scaled up, so each
            // frame is quick to draw: the lines are a pixel wide in a small
            // window, and grow to two as it grows. Faded behind the tempo,
            // the softness does not show.
            Canvas {
                id: screen
                readonly property real resolution: Math.max(0.5, Math.min(1, 1 / win.zoom))
                x: 0
                y: beatVisualization.bandTop
                width: Math.max(1, Math.round(parent.width * resolution))
                height: Math.max(1, Math.round((beatVisualization.bandBottom - beatVisualization.bandTop) * resolution))
                scale: 1 / resolution
                transformOrigin: Item.TopLeft
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onPaint: {
                    const context = getContext("2d")
                    context.globalAlpha = 1
                    context.clearRect(0, 0, width, height)
                    const z = win.zoom * resolution, fg = theme.foreground, accent = theme.accent
                    const n = fractal.beats, k = fractal.sides, m = fractal.perBeat
                    const band = height
                    if (band < 4)
                        return
                    const cx = width / 2, cy = band / 2

                    // How far through the dive to the next beat's rings,
                    // eased so it moves off quickly after each click.
                    const phase = backend.playing ? Math.max(0, Math.min(1, fractal.position - (fractal.target - 1))) : 0
                    const t = (0.55 * phase + 0.45 * (1 - (1 - phase) * (1 - phase))) * m
                    // Ring r (counting inward, 0 the one at rest at the size
                    // of the band) is shrink^(r - t) as big and turned by
                    // turn (r - t).
                    const rest = band * 0.5
                    const far = Math.hypot(width, band) / 2
                    const first = Math.floor(Math.log(far / rest) / Math.log(fractal.shrink) + t) - 1
                    const corners = r => {
                        const size = rest * Math.pow(fractal.shrink, r - t)
                        const angle = fractal.turn * (r - t) - Math.PI / 2
                        const points = []
                        for (let j = 0; j < k; ++j) {
                            const a = angle + 2 * Math.PI * j / k
                            points.push([cx + size * Math.cos(a), cy + size * Math.sin(a), size])
                        }
                        return points
                    }

                    // A beat's rings drawn together, in one stroke.
                    context.lineJoin = "miter"
                    let outer = corners(first)
                    let group = null, edges = null
                    const flush = () => {
                        if (!group)
                            return
                        context.strokeStyle = group.colour
                        context.globalAlpha = group.silent ? 0.25 : 0.6 + 0.3 * group.lit
                        context.lineWidth = group.width
                        context.beginPath()
                        for (const ring of edges) {
                            context.moveTo(ring[0][0], ring[0][1])
                            for (let j = 1; j < ring.length; ++j)
                                context.lineTo(ring[j][0], ring[j][1])
                            context.closePath()
                        }
                        context.stroke()
                    }
                    for (let r = first; r < first + 200; ++r) {
                        const size = outer[0][2]
                        if (size < 3 * z)
                            break
                        const inner = corners(r + 1)
                        const g = Math.floor(r / m)
                        if (!group || group.index !== g) {
                            flush()
                            // The beat these rings belong to: the ones just
                            // inside the rest size are the beat just played's.
                            const beat = fractal.mod(fractal.side + g, n)
                            const accented = (backend.accents >> beat) & 1
                            group = {
                                index: g,
                                silent: (backend.silentBeats >> beat) & 1,
                                colour: accented ? accent : fg,
                                lit: g === 1 ? fractal.flash : 0,
                                width: 1
                            }
                            edges = []
                        }
                        edges.push(outer)
                        outer = inner
                    }
                    flush()

                    // Soft edges at the top and bottom of the band.
                    context.globalCompositeOperation = "destination-out"
                    const edge = Math.min(band * 0.22, 30 * z)
                    for (const [from, to] of [[0, edge], [band, band - edge]]) {
                        const g = context.createLinearGradient(0, from, 0, to)
                        g.addColorStop(0, "rgba(0,0,0,1)")
                        g.addColorStop(1, "rgba(0,0,0,0)")
                        context.fillStyle = g
                        context.fillRect(0, Math.min(from, to), width, edge)
                    }
                    context.globalCompositeOperation = "source-over"
                }
            }
        }
    }

    // Tunnel: flying down a tunnel where every click is a frame rushing
    // toward you. A fixed gate stands at the front; each click's frame
    // starts deep in the tunnel, speeds up as perspective brings it near,
    // and locks into the gate as it sounds, then flies past and fades. A
    // bar's worth is in sight ahead: a beat's frame carries its number,
    // an accented one is in the accent colour, a silent one faint, and the
    // clicks between beats are thin frames. Frames further off are turned a
    // little, so the tunnel spirals and each one untwists into line with
    // the gate as it lands. The gate flashes on each beat. Unlike the
    // other scenes, the tunnel fills the whole window: the gate runs just
    // inside its edges, and every frame has the window's shape.
    //
    // It follows the same steered timeline as the other moving views.
    Component {
        id: tunnelView
        Item {
            id: tunnel
            readonly property int beats: backend.beatsPerBar
            readonly property int clicks: Math.max(1, backend.subdivision)
            readonly property real cx: width / 2
            readonly property real cy: height / 2
            // Half the gate's width and height, just inside the window; the
            // smaller of the two; and the width of a beat's frame.
            readonly property real gateX: Math.max(20 * win.zoom, width / 2 - 12 * win.zoom)
            readonly property real gateY: Math.max(20 * win.zoom, height / 2 - 12 * win.zoom)
            readonly property real gate: Math.min(gateX, gateY)
            readonly property real line: Math.max(1.4 * win.zoom, gate / 70)
            readonly property real corner: gate * 0.1
            // How many beats ahead are in sight: about a bar.
            readonly property int ahead: Math.max(3, Math.min(6, beats))
            // How far off the furthest frames are, for the rails.
            readonly property real far: scaleAt(ahead + 0.5)

            // The timeline, in beats, as in the Polygon view.
            property real position: 0
            property int target: 0
            property real rate: 0
            property int side: -1

            // The frames in sight, worked out each frame by update(), the
            // furthest first, and the gate's flash.
            property var frames: []
            property real gateFlash: 0
            property bool gateAccent: false

            onBeatsChanged: {
                side = -1   // The next click is beat 1.
                update()
            }
            onClicksChanged: update()
            Component.onCompleted: update()

            function mod(a, b) { return ((a % b) + b) % b }
            // How big a frame is, some beats before (or after) it lands:
            // shrinking into the distance ahead, growing as it flies past.
            function scaleAt(before) { return before >= 0 ? 1 / (1 + 0.7 * before) : 1 - before * 1.3 }

            function update() {
                const playing = backend.playing
                const n = beats
                // Where the timeline is, from the click that began this beat.
                const now = playing ? position - (target - 1) : 0
                const first = playing ? side : 0
                const list = []
                const lastClick = Math.ceil((ahead + 0.5 + now) * clicks)
                for (let m = Math.floor((now - 0.25) * clicks); m <= lastClick; ++m) {
                    const before = m / clicks - now
                    if (before < -0.25 || before > ahead + 0.5)
                        continue
                    const onBeat = mod(m, clicks) === 0
                    const beat = mod(first + Math.floor(m / clicks), n)
                    const accented = onBeat && ((backend.accents >> beat) & 1)
                    const silent = onBeat && ((backend.silentBeats >> beat) & 1)
                    const s = scaleAt(before)
                    // Faint far off, bright near, fading as it flies past.
                    const nearness = before >= 0 ? Math.pow(s, 1.6) : Math.max(0, 1 + before / 0.25)
                    const strength = !onBeat ? 0.45 : silent ? 0.35 : 1
                    list.push({
                        before: before, scale: s, beat: beat, onBeat: onBeat, accented: accented,
                        opacity: nearness * strength * (playing ? 1 : 0.7),
                        turn: Math.max(0, before) * 20,
                        width: (onBeat ? (accented ? 1.5 : 1) : 0.45) * line * Math.max(0.5, s),
                        numbered: onBeat && before > 0.02
                    })
                }
                list.sort((a, b) => b.before - a.before)
                frames = list
                // The gate flashes as a beat lands in it.
                const landed = mod(first + Math.floor(now + 1e-6), n)
                const since = now - Math.floor(now + 1e-6)
                const silentNow = (backend.silentBeats >> landed) & 1
                gateFlash = playing && !silentNow ? Math.exp(-since * beatVisualization.beatMs / 200) : 0
                gateAccent = (backend.accents >> landed) & 1
            }

            Connections {
                target: beatVisualization
                function onBeatStarted(count) {
                    tunnel.side = (backend.beat - 1) % Math.max(1, tunnel.beats)
                    if (count <= 1 || tunnel.target - tunnel.position > 0.5)
                        tunnel.position = tunnel.target
                    tunnel.target = tunnel.target + 1
                    tunnel.rate = (tunnel.target - tunnel.position) / beatVisualization.beatMs
                }
            }
            Connections {
                target: backend
                function onPlayingChanged() {
                    tunnel.side = -1
                    tunnel.position = 0
                    tunnel.target = 0
                    tunnel.rate = 0
                    tunnel.update()
                }
                function onAccentsChanged() { tunnel.update() }
            }
            Clock {
                running: backend.playing
                onAdvanced: ms => {
                    tunnel.position = Math.min(tunnel.target, tunnel.position + tunnel.rate * ms)
                    tunnel.update()
                }
            }

            // Drawn with items rather than a canvas, so nothing is painted
            // on the processor: each frame only moves, sizes and turns them.

            // The rails: from the gate's corners into the distance.
            Repeater {
                model: 4
                Rectangle {
                    readonly property real sx: index === 0 || index === 3 ? -1 : 1
                    readonly property real sy: index < 2 ? -1 : 1
                    readonly property real fromX: tunnel.cx + sx * tunnel.gateX
                    readonly property real fromY: tunnel.cy + sy * tunnel.gateY
                    readonly property real toX: tunnel.cx + sx * tunnel.gateX * tunnel.far
                    readonly property real toY: tunnel.cy + sy * tunnel.gateY * tunnel.far
                    x: fromX
                    y: fromY - height / 2
                    width: Math.hypot(toX - fromX, toY - fromY)
                    height: 1 * win.zoom
                    transformOrigin: Item.Left
                    rotation: Math.atan2(toY - fromY, toX - fromX) * 180 / Math.PI
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: win.tint(0.14) }
                        GradientStop { position: 1; color: win.tint(0) }
                    }
                }
            }

            // The frames, enough for a bar ahead at the finest clicks.
            Repeater {
                model: 7 * 6 + 2
                Item {
                    readonly property var frame: tunnel.frames[index] || null
                    visible: frame !== null && frame.opacity > 0.01
                    x: tunnel.cx
                    y: tunnel.cy
                    rotation: frame ? frame.turn : 0
                    opacity: frame ? frame.opacity : 0
                    Rectangle {
                        readonly property real halfX: frame ? tunnel.gateX * frame.scale : 0
                        readonly property real halfY: frame ? tunnel.gateY * frame.scale : 0
                        x: -halfX
                        y: -halfY
                        width: 2 * halfX
                        height: 2 * halfY
                        radius: frame ? tunnel.corner * frame.scale : 0
                        color: "transparent"
                        border.width: frame ? frame.width : 0
                        border.color: frame && frame.accented ? theme.accent : theme.foreground
                        antialiasing: true
                        // A beat's frame carries its number, top left inside.
                        Text {
                            visible: frame !== null && frame.numbered
                            x: tunnel.gate * 0.07 * (frame ? frame.scale : 0)
                            y: tunnel.gate * 0.06 * (frame ? frame.scale : 0)
                            transformOrigin: Item.TopLeft
                            scale: frame ? frame.scale : 1
                            text: frame ? frame.beat + 1 : ""
                            color: frame && frame.accented ? theme.accent : theme.foreground
                            font.pixelSize: Math.max(1, Math.round(tunnel.gate * 0.14))
                            font.bold: true
                        }
                    }
                }
            }

            // The gate, flashing as a beat lands in it.
            Rectangle {
                readonly property real grow: 1 + 0.035 * tunnel.gateFlash
                x: tunnel.cx - tunnel.gateX * grow
                y: tunnel.cy - tunnel.gateY * grow
                width: 2 * tunnel.gateX * grow
                height: 2 * tunnel.gateY * grow
                radius: tunnel.corner * grow
                color: "transparent"
                border.width: (0.7 + 1.1 * tunnel.gateFlash) * tunnel.line
                border.color: tunnel.gateFlash > 0.05 && tunnel.gateAccent ? theme.accent : theme.foreground
                opacity: 0.22 + 0.6 * tunnel.gateFlash
                antialiasing: true
            }
        }
    }

    // Panels: Presets and Help cover the window, each a quiet title over its
    // content with one line of notes at the foot.

    component Panel: Popup {
        anchors.centerIn: Overlay.overlay
        width: win.width
        height: win.height
        modal: true
        focus: true
        padding: 24
        topPadding: 22
        // Open and close at once, without Material's fade and scale.
        enter: Transition {}
        exit: Transition {}
        // The window's own background shows through, glass or not.
        Overlay.modal: Item {}
        background: Item {}
    }

    component SectionTitle: Label {
        color: theme.foreground
        opacity: win.inkLow
        font.pixelSize: win.textS
        font.capitalization: Font.AllUppercase
        font.letterSpacing: 1.2
    }

    component Note: Label {
        Layout.fillWidth: true
        color: theme.foreground
        opacity: win.inkMid
        font.pixelSize: win.textS
        wrapMode: Text.Wrap
        lineHeight: 1.2
    }

    // A titled list of keys and what they do.
    component KeyGroup: ColumnLayout {
        id: group
        property string title
        property var keys
        // As wide as this group's widest key.
        property real keyWidth: 0
        spacing: 0
        SectionTitle {
            text: group.title
            Layout.bottomMargin: 6
        }
        Repeater {
            model: group.keys
            delegate: RowLayout {
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredHeight: 20 * win.textZoom
                spacing: 8
                Label {
                    Layout.preferredWidth: group.keyWidth
                    onImplicitWidthChanged: group.keyWidth = Math.max(group.keyWidth, implicitWidth)
                    text: modelData[0]
                    color: theme.foreground
                    opacity: win.inkHigh
                    font.family: "monospace"
                    font.pixelSize: win.textM
                    font.bold: true
                }
                Label {
                    Layout.fillWidth: true
                    text: modelData[1]
                    color: theme.foreground
                    opacity: win.inkMid
                    font.pixelSize: win.textM
                    elide: Text.ElideRight
                }
            }
        }
    }

    // A small drawn button in a preset's row; hovering it says what it does
    // in the note at the foot.
    component PresetAction: ToolButton {
        id: action
        property var draw
        property string note
        implicitWidth: 28 * win.textZoom
        implicitHeight: 28 * win.textZoom
        topInset: 0
        bottomInset: 0
        padding: 0
        focusPolicy: Qt.NoFocus
        Accessible.name: note
        background: Item {}
        contentItem: Item {
            Icon {
                anchors.centerIn: parent
                width: 16 * win.textZoom
                height: width
                unit: 18
                opacity: action.hovered ? win.inkHigh : win.inkLow
                draw: action.draw
            }
        }
        onHoveredChanged: presetPopup.hoverNote = hovered ? note : ""
    }

    Panel {
        id: presetPopup
        objectName: "presetPopup"
        // The slot whose name is being typed, or -1.
        property int editing: -1
        property string hoverNote
        // Typing a name keeps the panel open until Enter or Escape.
        closePolicy: editing >= 0 ? Popup.NoAutoClose : Popup.CloseOnEscape | Popup.CloseOnPressOutside
        onClosed: {
            editing = -1
            hoverNote = ""
        }


        ColumnLayout {
            anchors.fill: parent
            spacing: 0
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            SectionTitle {
                text: qsTr("Presets")
                Layout.bottomMargin: 10
            }

            ListView {
                id: presetList
                objectName: "presetList"
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: backend.presetSlots
                boundsBehavior: Flickable.StopAtBounds
                ScrollIndicator.vertical: ScrollIndicator {}

                delegate: Item {
                    id: slot
                    required property int index
                    readonly property bool saved: win.presetIsSaved(index)
                    readonly property string name: {
                        backend.presetRevision
                        return saved ? String(backend.preset(index).name || "") : ""
                    }
                    readonly property bool current: {
                        backend.configRevision
                        backend.presetRevision
                        return backend.presetIsCurrent(index)
                    }
                    readonly property bool editing: presetPopup.editing === index
                    onEditingChanged: {
                        // Done typing: the keys go back to the panel.
                        if (!editing) {
                            if (nameField.activeFocus)
                                presetPopup.contentItem.forceActiveFocus()
                            return
                        }
                        nameField.text = name
                        nameField.selectAll()
                        // Scrolled into view, if it is out of it.
                        if (y < presetList.contentY)
                            presetList.contentY = y
                        else if (y + height > presetList.contentY + presetList.height)
                            presetList.contentY = y + height - presetList.height
                        Qt.callLater(() => nameField.forceActiveFocus())
                    }
                    width: ListView.view.width
                    height: 42 * win.textZoom
                    Accessible.role: Accessible.Button
                    Accessible.name: saved ? qsTr("Load preset %1").arg(index + 1) : qsTr("Empty")

                    Rectangle {
                        anchors.fill: parent
                        anchors.bottomMargin: 2
                        radius: 6
                        color: slot.current ? win.tint(0.07)
                             : slotArea.containsMouse && slot.saved ? win.tint(0.04)
                             : "transparent"
                    }

                    MouseArea {
                        id: slotArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: slot.saved && !slot.editing
                        cursorShape: Qt.PointingHandCursor
                        onClicked: win.loadPresetSlot(slot.index)
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.bottomMargin: 2
                        anchors.leftMargin: 10
                        anchors.rightMargin: 2
                        spacing: 12

                        Label {
                            text: slot.index + 1
                            color: theme.foreground
                            opacity: slot.current ? win.inkHigh : slot.saved ? win.inkMid : win.inkLow
                            font.family: "monospace"
                            font.pixelSize: win.textM
                            font.bold: true
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Label {
                                Layout.fillWidth: true
                                visible: !slot.editing
                                text: slot.name || win.presetBpmLabel(slot.index)
                                color: theme.foreground
                                opacity: slot.saved ? win.inkHigh : win.inkLow
                                font.pixelSize: win.textL
                                font.weight: slot.saved ? Font.DemiBold : Font.Normal
                                elide: Text.ElideRight
                            }

                            // The name, typed in place: Enter keeps it, Escape doesn't.
                            Item {
                                Layout.fillWidth: true
                                visible: slot.editing
                                implicitHeight: nameField.implicitHeight + 2

                                TextInput {
                                    id: nameField
                                    objectName: "presetName"
                                    width: parent.width
                                    maximumLength: 40
                                    clip: true
                                    color: theme.foreground
                                    selectionColor: win.tint(0.25)
                                    selectedTextColor: theme.foreground
                                    selectByMouse: true
                                    font.pixelSize: win.textL
                                    font.weight: Font.DemiBold
                                    onAccepted: {
                                        backend.renamePreset(slot.index, text)
                                        presetPopup.editing = -1
                                    }
                                    Keys.onEscapePressed: event => {
                                        event.accepted = true
                                        presetPopup.editing = -1
                                    }
                                }
                                Label {
                                    visible: nameField.text.length === 0
                                    text: qsTr("Name this preset")
                                    color: theme.foreground
                                    opacity: win.inkLow
                                    font: nameField.font
                                }
                                Rectangle {
                                    anchors.bottom: parent.bottom
                                    width: parent.width
                                    height: 1
                                    color: win.tint(0.3)
                                }
                            }

                            Label {
                                Layout.fillWidth: true
                                visible: slot.saved
                                text: (slot.name ? win.presetBpmLabel(slot.index) + " · " : "")
                                      + win.presetDetailLabel(slot.index)
                                color: theme.foreground
                                opacity: win.inkMid
                                font.pixelSize: win.textS
                                elide: Text.ElideRight
                            }
                        }

                        PresetAction {
                            objectName: "renamePreset"
                            visible: slot.saved && !slot.editing && (slotArea.containsMouse || hovered)
                            note: qsTr("Rename preset %1").arg(slot.index + 1)
                            onClicked: presetPopup.editing = slot.index
                            // A pencil.
                            draw: context => {
                                context.strokeStyle = theme.foreground
                                context.lineWidth = 1.5
                                context.lineJoin = "round"
                                context.beginPath()
                                context.moveTo(3, 15)
                                context.lineTo(3.8, 11.6)
                                context.lineTo(12.4, 3)
                                context.lineTo(15, 5.6)
                                context.lineTo(6.4, 14.2)
                                context.closePath()
                                context.stroke()
                            }
                        }

                        PresetAction {
                            objectName: "deletePreset"
                            visible: slot.saved && !slot.editing && (slotArea.containsMouse || hovered)
                            note: qsTr("Delete preset %1").arg(slot.index + 1)
                            onClicked: backend.deletePreset(slot.index)
                            // A cross.
                            draw: context => {
                                context.strokeStyle = theme.foreground
                                context.lineWidth = 1.5
                                context.lineCap = "round"
                                context.beginPath()
                                context.moveTo(4.5, 4.5)
                                context.lineTo(13.5, 13.5)
                                context.moveTo(13.5, 4.5)
                                context.lineTo(4.5, 13.5)
                                context.stroke()
                            }
                        }

                        PresetAction {
                            note: qsTr("Save current settings to slot %1").arg(slot.index + 1)
                            onClicked: win.savePresetSlot(slot.index)
                            // A floppy disk.
                            draw: context => {
                                context.strokeStyle = theme.foreground
                                context.lineWidth = 1.5
                                context.lineJoin = "round"
                                context.beginPath()
                                context.moveTo(3, 2.5)
                                context.lineTo(12.5, 2.5)
                                context.lineTo(15.5, 5.5)
                                context.lineTo(15.5, 15.5)
                                context.lineTo(2.5, 15.5)
                                context.lineTo(2.5, 2.5)
                                context.closePath()
                                context.stroke()
                                context.beginPath()
                                context.moveTo(6, 2.5)
                                context.lineTo(6, 6.5)
                                context.lineTo(12, 6.5)
                                context.lineTo(12, 2.5)
                                context.stroke()
                                context.strokeRect(5.5, 10.5, 7, 5)
                            }
                        }
                    }
                }
            }

            Note {
                Layout.topMargin: 8
                text: presetPopup.hoverNote
                      || (presetPopup.editing >= 0 ? qsTr("Enter keeps the name, Escape leaves it")
                                                   : qsTr("1–9 loads a preset, Ctrl+1–9 saves to it"))
            }
        }
    }

    Panel {
        id: help
        objectName: "help"

        ColumnLayout {
            anchors.fill: parent
            spacing: 0
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            RowLayout {
                Layout.fillWidth: true
                spacing: 16

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    spacing: 14

                    KeyGroup {
                        Layout.fillWidth: true
                        title: qsTr("Playback")
                        keys: [
                            ["Space", qsTr("Play / stop")],
                            ["Enter", qsTr("Tap tempo")],
                            ["D", qsTr("Subdivision")],
                            ["- =", qsTr("Volume")],
                            ["M", qsTr("Mute")]
                        ]
                    }

                    KeyGroup {
                        Layout.fillWidth: true
                        title: qsTr("Window")
                        keys: [
                            ["P", qsTr("Presets")],
                            ["V", qsTr("Beat view")],
                            ["G", qsTr("Glass")],
                            ["F", qsTr("Full screen")],
                            ["Ctrl←→", qsTr("Visual sync")],
                            ["Q", qsTr("Quit")]
                        ]
                    }
                }

                KeyGroup {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    title: qsTr("Tempo")
                    keys: [
                        ["↑ ↓", qsTr("Start tempo")],
                        ["Pg↑↓", qsTr("End tempo")],
                        ["← →", qsTr("Beats per bar")],
                        ["R", qsTr("Mode")],
                        ["T", qsTr("Bars / time")],
                        [", .", qsTr("Ramp length")],
                        ["[ ]", qsTr("Step size")],
                        ["E", qsTr("Ramp end")],
                        ["⇧M", qsTr("Gap bars")]
                    ]
                }
            }

            Item { Layout.fillHeight: true }

            Note {
                text: qsTr("Shift for bigger steps. Click the tempo to tap, a beat to accent or silence it. Scroll a value to change it.")
            }
        }
    }
}
