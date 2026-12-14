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
        function onViewChanged() { win.wake() }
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
    Shortcut { sequence: "V"; onActivated: backend.cycleView() }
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
        // everything else, by the view chosen (src/views, views.h).
        Item {
            id: beatVisualization
            objectName: "beatView"
            anchors.fill: parent
            // Dimmed through a gap bar, when there are no clicks.
            opacity: backend.playing && backend.silentBar ? 0.35 : 1
            Behavior on opacity { NumberAnimation { duration: 120 } }

            // What a view is given. Every view keeps to a band across the
            // window, between the tempo and the row of beats.
            Scene {
                id: scene
                bandTop: column.y + bpmLabel.y + bpmLabel.height + 12 * win.zoom
                bandBottom: column.y + beatRowHolder.y - 6 * win.zoom
                zoom: win.zoom
            }

            // Faded well back, so the tempo, the row of beats and the
            // controls stand clearly in front of it.
            Loader {
                id: view
                objectName: "viewLoader"
                anchors.fill: parent
                readonly property real shown: 0.32
                opacity: shown
                // Says the view's name once it has loaded, when V chose it.
                property bool announce: false
                // A new view dips in: the old one fades out, the new one
                // loads unseen and fades in. Chosen again meanwhile, it goes
                // on from where it is to the last one chosen.
                SequentialAnimation {
                    id: dip
                    NumberAnimation { target: view; property: "opacity"; to: 0; duration: 150; easing.type: Easing.InQuad }
                    ScriptAction { script: view.load() }
                    NumberAnimation { target: view; property: "opacity"; to: view.shown; duration: 250; easing.type: Easing.OutQuad }
                }
                function load() {
                    setSource("qrc:/views/" + backend.view + ".qml", { scene: scene })
                }
                onLoaded: {
                    if (announce)
                        win.notify(item.title)
                    announce = false
                }
                Component.onCompleted: load()
                Connections {
                    target: backend
                    function onViewChanged() {
                        view.announce = true
                        dip.restart()
                    }
                }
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

            // A little room, so the row of beats and the ramp read apart.
            Item { Layout.preferredHeight: 4 * win.zoom }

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
                        // Stepwise, a tick where each step lands between the
                        // start and the end, brighter once passed; none when
                        // they would crowd into a blur.
                        Repeater {
                            id: rampSteps
                            objectName: "rampSteps"
                            readonly property int span: Math.abs(backend.endBpm - backend.startBpm)
                            readonly property int steps: Math.ceil(span / Math.max(1, backend.stepBpm))
                            readonly property real room: parent.width - rampPosition.width
                            model: backend.rampMode === 2 && steps > 1 && room / steps >= 6 * win.textZoom ? steps - 1 : 0
                            Rectangle {
                                required property int index
                                readonly property real fraction: (index + 1) * backend.stepBpm / rampSteps.span
                                anchors.verticalCenter: parent.verticalCenter
                                x: Math.round(rampPosition.width / 2 + rampSteps.room * fraction - width / 2)
                                width: 1
                                height: 6 * win.textZoom
                                color: fraction <= win.rampTempoFraction + 1e-6 ? win.tint(win.inkMid) : win.tint(0.3)
                            }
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
                            // Stepwise, it glides onto each step; Gradual
                            // moves it smoothly already.
                            Behavior on x {
                                enabled: backend.rampMode === 2
                                NumberAnimation { duration: 150; easing.type: Easing.OutQuad }
                            }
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

                    // Only while playing: stopped, it would repeat the length.
                    Label {
                        objectName: "rampRemaining"
                        text: win.rampRemainingLabel
                        color: theme.foreground
                        opacity: backend.playing ? win.inkMid : 0
                        Behavior on opacity { NumberAnimation { duration: 200 } }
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
        // Its widest key; the keys take keyWidth, by default that, so
        // groups shown together can share one.
        property real widestKey: 0
        property real keyWidth: widestKey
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
                spacing: 12
                Label {
                    Layout.preferredWidth: group.keyWidth
                    onImplicitWidthChanged: group.widestKey = Math.max(group.widestKey, implicitWidth)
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
        // One key column for every group, so their descriptions line up.
        readonly property real keyWidth: Math.max(playbackKeys.widestKey, windowKeys.widestKey, tempoKeys.widestKey)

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
                        id: playbackKeys
                        Layout.fillWidth: true
                        keyWidth: help.keyWidth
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
                        id: windowKeys
                        Layout.fillWidth: true
                        keyWidth: help.keyWidth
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
                    id: tempoKeys
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    keyWidth: help.keyWidth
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
