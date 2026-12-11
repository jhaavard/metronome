import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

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
        function onSoundChanged() { win.wake() }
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
        if (backend.countingIn)
            return qsTr("Count-in")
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
    readonly property var subdivisionNames: backend.noteValue === 8
        ? [qsTr("Eighth notes"), qsTr("Sixteenth notes"), qsTr("Sixteenth-note triplets"),
           qsTr("Thirty-second notes"), qsTr("Thirty-second-note quintuplets"), qsTr("Thirty-second-note sextuplets")]
        : [qsTr("Quarter notes"), qsTr("Eighth notes"), qsTr("Eighth-note triplets"),
           qsTr("Sixteenth notes"), qsTr("Sixteenth-note quintuplets"), qsTr("Sixteenth-note sextuplets")]
    // A bar of eighths that can be grouped more than one way.
    readonly property bool grouped: backend.groupings.length > 1
    function groupStart(index) { return index > 0 && ((backend.groupStarts >> index) & 1) }
    readonly property string soundName: [qsTr("Beep"), qsTr("Wood")][backend.sound]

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
            win.notify([qsTr("Balls"), qsTr("Pendulum"), qsTr("Ring"), qsTr("Pulse")][backend.visualization])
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
        function onCountInChanged() { win.notify(backend.countIn ? qsTr("Count-in on") : qsTr("Count-in off")) }
        function onVisualOffsetChanged() {
            const ms = backend.visualOffset
            win.notify(ms === 0 ? qsTr("Beats in time with the clicks")
                       : ms > 0 ? qsTr("Beats %1 ms later").arg(ms) : qsTr("Beats %1 ms earlier").arg(-ms))
        }
        function onTapped(count) { win.notify(qsTr("Tap %1").arg(count)) }
        function onPracticeGoalChanged() {
            win.notify(backend.practiceGoal > 0 ? qsTr("Goal: %1 minutes").arg(backend.practiceGoal) : qsTr("No goal"))
        }
        function onPracticeGoalReached() { win.notify(qsTr("Practice goal reached")) }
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
    Shortcut { sequence: "C"; onActivated: backend.toggleCountIn() }
    Shortcut { sequence: "M"; onActivated: backend.toggleMute() }
    Shortcut { sequence: "N"; onActivated: backend.toggleNoteValue() }
    Shortcut { sequence: "B"; onActivated: backend.cycleGrouping() }
    Shortcut { sequence: "Shift+M"; onActivated: backend.cycleGap() }
    Shortcut { sequence: "G"; onActivated: backend.toggleGlass() }
    Shortcut { sequence: "S"; onActivated: backend.cycleSound() }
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
                readonly property real lead: win.groupStart(index) ? 6 * win.zoom : 0
                width: 12 * win.zoom + lead
                height: 12 * win.zoom
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    x: dot.lead + (12 * win.zoom - width) / 2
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
    // In a bar of eighths, every note is one value shorter, and a lone note
    // has a flag.
    component Rhythm: Icon {
        id: rhythm
        property int notes: 1
        property int value: 4
        property real size: 20
        // Drawn on a grid 24 units tall, a note every 9 units.
        readonly property real k: size / 24
        width: (7.6 + (notes - 1) * 9 + (notes === 1 && value === 8 ? 4.5 : 0)) * k
        height: size
        onNotesChanged: requestPaint()
        onValueChanged: requestPaint()
        draw: context => {
            const n = rhythm.notes
            const beams = (n === 1 ? 0 : n === 2 || n === 3 ? 1 : 2) + (rhythm.value === 8 ? 1 : 0)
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
            for (let b = 0; b < beams; ++b) {
                if (n > 1) {
                    context.fillRect(stemX(0) - 0.55, stemTop + b * 3.4, stemX(n - 1) - stemX(0) + 1.1, 2.2)
                    continue
                }
                const y = stemTop + b * 3.4
                context.lineWidth = 1.5
                context.beginPath()
                context.moveTo(stemX(0), y)
                context.bezierCurveTo(stemX(0) + 0.6, y + 3, stemX(0) + 5, y + 4, stemX(0) + 3.6, y + 9)
                context.stroke()
            }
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

        // Time practised and bars played: click to start again from zero,
        // scroll to set a goal.
        Label {
            id: practiceTimer
            objectName: "practiceTimer"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 23
            visible: !toastTimer.running && !backend.audioFailed
                     && (backend.practiceSeconds > 0 || backend.practiceGoal > 0)
            text: win.timeLabel(backend.practiceSeconds)
                  + (backend.practiceGoal > 0 ? " / " + win.timeLabel(backend.practiceGoal * 60) : "")
                  + (backend.practiceBars > 0 ? " · " + qsTr("%Ln bars", "", backend.practiceBars) : "")
            color: theme.foreground
            opacity: practiceArea.containsMouse ? win.inkHigh : win.inkLow
            font.pixelSize: win.textS
            font.features: { "tnum": 1 }
            WheelArea {
                id: practiceArea
                anchors.fill: parent
                anchors.margins: -4
                acceptedButtons: Qt.LeftButton
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    backend.resetPractice()
                    win.notify(qsTr("Practice time reset"))
                }
                onStepped: (steps, big) => backend.nudgePracticeGoal(steps * 5)
            }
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
            anchors.fill: parent
            anchors.margins: 18
            anchors.topMargin: 34
            spacing: 6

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

                // After a moment's hover, a quiet line under the number says
                // what it does.
                Timer {
                    id: bpmHintDelay
                    interval: 700
                    running: bpmArea.containsMouse
                }
                Label {
                    objectName: "bpmHint"
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    visible: bpmArea.containsMouse && !bpmHintDelay.running
                    text: qsTr("Click to tap · scroll to change")
                    color: theme.foreground
                    opacity: win.inkLow
                    font.pixelSize: win.textS
                }
            }

            // The settings that shape the clicks, each one clickable and
            // scrollable: beats per bar, clicks per beat, sound, volume.
            RowLayout {
                objectName: "settings"
                Layout.alignment: Qt.AlignHCenter
                Layout.fillWidth: false
                spacing: 0
                opacity: win.chromeOpacity

                // Click for quarters or eighths, scroll for the beats.
                SettingItem {
                    objectName: "beatsPerBar"
                    text: backend.beatsPerBar + "/" + backend.noteValue
                    onActivated: backend.toggleNoteValue()
                    onStepped: (steps, big) => backend.nudgeBeatsPerBar(steps)
                }
                Separator {}
                // Clicks per beat, written as the notes they are.
                Item {
                    objectName: "subdivisionSetting"
                    readonly property int clicks: backend.subdivision
                    implicitWidth: rhythm.width
                    implicitHeight: rhythm.height
                    opacity: subdivisionArea.containsMouse ? win.inkHigh : win.inkMid
                    Accessible.role: Accessible.Button
                    Accessible.name: win.subdivisionNames[backend.subdivision - 1]

                    Rhythm {
                        id: rhythm
                        notes: backend.subdivision
                        value: backend.noteValue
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
                Separator {}
                SettingItem {
                    text: win.soundName
                    onActivated: backend.cycleSound()
                    onStepped: (steps, big) => backend.nudgeSound(steps)
                }
                Separator {}
                // Click to mute, scroll for the volume.
                SettingItem {
                    objectName: "volumeSetting"
                    text: backend.muted ? qsTr("muted") : backend.volume + "%"
                    font.strikeout: backend.muted
                    onActivated: backend.toggleMute()
                    onStepped: (steps, big) => backend.nudgeVolume(steps * 5)
                }
            }

            // The practice options, when any is on.
            RowLayout {
                objectName: "practiceSettings"
                Layout.alignment: Qt.AlignHCenter
                Layout.fillWidth: false
                Layout.topMargin: -4
                visible: win.grouped || backend.countIn || backend.gapMute > 0
                spacing: 0
                opacity: win.chromeOpacity

                // How the eighths group: click for the next way.
                SettingItem {
                    objectName: "groupingSetting"
                    visible: win.grouped
                    text: backend.grouping
                    onActivated: backend.cycleGrouping()
                    onStepped: (steps, big) => backend.cycleGrouping()
                }
                Separator { visible: win.grouped && (backend.countIn || backend.gapMute > 0) }
                SettingItem {
                    visible: backend.countIn
                    text: qsTr("count-in")
                    onActivated: backend.toggleCountIn()
                }
                Separator { visible: backend.countIn && backend.gapMute > 0 }
                // Gap bars: click for the next pattern, scroll for the silent bars.
                SettingItem {
                    objectName: "gapSetting"
                    visible: backend.gapMute > 0
                    text: qsTr("%1 on, %2 off").arg(backend.gapPlay).arg(backend.gapMute)
                    onActivated: backend.cycleGap()
                    onStepped: (steps, big) => backend.nudgeGapMute(steps)
                }
            }

            // The beats

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 104 * win.zoom

                Item {
                    id: beatVisualization
                    objectName: "beatView"
                    anchors.centerIn: parent
                    width: 270 * win.zoom
                    height: 104 * win.zoom
                    // Dimmed through a gap bar, when there are no clicks.
                    opacity: backend.playing && backend.silentBar ? 0.35 : 1
                    Behavior on opacity { NumberAnimation { duration: 120 } }

                    // How long the beat that just began lasts.
                    readonly property int beatMs: Math.max(1, Math.round(60000 / backend.bpm))
                    // Beats since Start, so a view can tell one from the next
                    // even when a bar has only one.
                    property int count: 0
                    signal beatStarted(int count)
                    Connections {
                        target: backend
                        function onPlayingChanged() { beatVisualization.count = 0 }
                        function onPulseChanged() { beatVisualization.beatStarted(++beatVisualization.count) }
                    }

                    Loader {
                        anchors.fill: parent
                        sourceComponent: [ballsView, pendulumView, ringView, pulseView][backend.visualization]
                    }

                    // Scroll over the beats to change how many a bar has.
                    WheelArea {
                        anchors.fill: parent
                        onStepped: (steps, big) => backend.nudgeBeatsPerBar(steps)
                    }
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

            Button {
                id: playButton
                objectName: "playButton"
                Layout.alignment: Qt.AlignHCenter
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
        }
    }

    // The four ways of drawing the beats

    // Balls: one per beat, each bouncing as its beat sounds.
    Component {
        id: ballsView
        Item {
            Row {
                id: ballRow
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                height: 88 * win.zoom
                spacing: 6 * win.zoom

                Repeater {
                    model: backend.beatsPerBar
                    delegate: Item {
                        id: bounceBall
                        required property int index
                        readonly property bool accented: (backend.accents >> index) & 1
                        readonly property bool silent: (backend.silentBeats >> index) & 1
                        property real arcHeight: 0
                        readonly property int riseMs: Math.round(beatVisualization.beatMs * 0.32)
                        // More room before each group of eighths.
                        readonly property real lead: win.groupStart(index) ? 8 * win.zoom : 0
                        readonly property real slot: (backend.beatsPerBar > 8 ? 17 : 24) * win.zoom
                        width: slot + lead
                        height: ballRow.height

                        Rectangle {
                            width: 1
                            y: ball.y + ball.height
                            height: Math.max(0, bounceBall.height - y)
                            x: bounceBall.lead + (bounceBall.slot - width) / 2
                            color: bounceBall.accented ? theme.accent : theme.foreground
                            opacity: bounceBall.arcHeight * 0.42
                        }

                        Rectangle {
                            id: ball
                            width: Math.min(bounceBall.slot, (bounceBall.accented ? 18 : 14) * win.zoom)
                            height: width
                            x: bounceBall.lead + (bounceBall.slot - width) / 2
                            y: bounceBall.height - height - bounceBall.arcHeight * (bounceBall.accented ? 80 : 34) * win.zoom
                            radius: width / 2
                            color: bounceBall.silent ? "transparent" : bounceBall.accented ? theme.accent : theme.foreground
                            border.width: bounceBall.silent ? Math.max(1, 1.5 * win.zoom) : 0
                            border.color: theme.foreground
                            opacity: 0.35 + bounceBall.arcHeight * 0.6 + (accentArea.containsMouse ? 0.2 : 0)
                        }

                        // Click a beat to accent it, silence it, or set it back.
                        MouseArea {
                            id: accentArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: backend.cycleBeat(bounceBall.index)
                        }

                        Connections {
                            target: backend
                            function onPulseChanged() {
                                if (backend.beat === bounceBall.index + 1)
                                    ballArc.restart()
                            }
                        }
                        SequentialAnimation {
                            id: ballArc
                            NumberAnimation { target: bounceBall; property: "arcHeight"; to: 1; duration: bounceBall.riseMs; easing.type: Easing.OutCubic }
                            NumberAnimation { target: bounceBall; property: "arcHeight"; to: 0; duration: beatVisualization.beatMs - bounceBall.riseMs; easing.type: Easing.InCubic }
                        }
                    }
                }
            }
        }
    }

    // Pendulum: a weight hanging from a pivot, reaching the end of its swing
    // on each click, so the next beat can be seen coming.
    Component {
        id: pendulumView
        Item {
            id: pendulum
            readonly property real pivotY: 4 * win.zoom
            readonly property real length: 68 * win.zoom
            readonly property real maxAngle: 28
            readonly property bool accented: (backend.accents >> (backend.beat - 1)) & 1
            readonly property bool silent: (backend.silentBeats >> (backend.beat - 1)) & 1
            property real swing: -1
            property real flash: 0

            Connections {
                target: beatVisualization
                function onBeatStarted(count) {
                    const from = count % 2 === 1 ? -1 : 1
                    swingAnimation.stop()
                    pendulum.swing = from
                    swingAnimation.to = -from
                    swingAnimation.duration = beatVisualization.beatMs
                    swingAnimation.start()
                    flashAnimation.restart()
                }
            }
            Connections {
                target: backend
                function onPlayingChanged() {
                    if (backend.playing)
                        return
                    swingAnimation.stop()
                    flashAnimation.stop()
                    pendulum.swing = -1
                    pendulum.flash = 0
                }
            }
            NumberAnimation { id: swingAnimation; target: pendulum; property: "swing"; easing.type: Easing.InOutSine }
            NumberAnimation {
                id: flashAnimation
                target: pendulum; property: "flash"; from: 1; to: 0
                duration: Math.min(400, beatVisualization.beatMs * 0.8)
                easing.type: Easing.OutCubic
            }

            // The arc the weight travels, faintly.
            Icon {
                width: parent.width
                height: pendulum.pivotY + pendulum.length + 8 * win.zoom
                draw: context => {
                    const a = pendulum.maxAngle * Math.PI / 180
                    context.strokeStyle = theme.foreground
                    context.globalAlpha = 0.15
                    context.lineWidth = 1
                    context.beginPath()
                    context.arc(width / 2, pendulum.pivotY, pendulum.length, Math.PI / 2 - a, Math.PI / 2 + a)
                    context.stroke()
                }
            }

            Rectangle {
                x: (parent.width - width) / 2
                y: pendulum.pivotY
                width: Math.max(2, 2.5 * win.zoom)
                height: pendulum.length
                radius: width / 2
                // Hanging from the top; negative so it starts on the left.
                transformOrigin: Item.Top
                rotation: -pendulum.swing * pendulum.maxAngle
                color: theme.foreground
                opacity: 0.7

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: parent.height - width / 2
                    width: 14 * win.zoom
                    height: width
                    radius: width / 2
                    scale: 1 + 0.4 * pendulum.flash * (pendulum.silent ? 0 : pendulum.accented ? 1 : 0.5)
                    color: pendulum.accented ? theme.accent : theme.foreground
                }
            }

            Rectangle {
                x: (parent.width - width) / 2
                y: pendulum.pivotY - height / 2
                width: 8 * win.zoom
                height: width
                radius: width / 2
                color: theme.foreground
                opacity: 0.5
            }

            BeatDots {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
            }
        }
    }

    // Ring: the bar as a circle, a segment per beat, lit as it sounds, with a
    // dot travelling round so a loop is a bar.
    Component {
        id: ringView
        Item {
            id: ring
            readonly property real radius: 43 * win.zoom
            readonly property real centreY: 50 * win.zoom
            property real progress: 0
            property real flash: 0
            onFlashChanged: ringCanvas.requestPaint()

            function angle(beats) {
                return beats / backend.beatsPerBar * 2 * Math.PI - Math.PI / 2
            }

            Connections {
                target: beatVisualization
                function onBeatStarted(count) {
                    const start = backend.beat - 1
                    progressAnimation.stop()
                    progressAnimation.from = start
                    progressAnimation.to = start + 1
                    progressAnimation.duration = beatVisualization.beatMs
                    progressAnimation.start()
                    flashAnimation.restart()
                }
            }
            Connections {
                target: backend
                function onPlayingChanged() {
                    ringCanvas.requestPaint()
                    if (backend.playing)
                        return
                    progressAnimation.stop()
                    flashAnimation.stop()
                    ring.progress = 0
                    ring.flash = 0
                }
                function onBeatChanged() { ringCanvas.requestPaint() }
                function onBeatsPerBarChanged() { ringCanvas.requestPaint() }
                function onAccentsChanged() { ringCanvas.requestPaint() }
                function onSubdivisionChanged() { ringCanvas.requestPaint() }
            }
            NumberAnimation { id: progressAnimation; target: ring; property: "progress" }
            NumberAnimation {
                id: flashAnimation
                target: ring; property: "flash"; from: 1; to: 0
                duration: beatVisualization.beatMs
                easing.type: Easing.OutCubic
            }

            Icon {
                id: ringCanvas
                width: parent.width
                height: parent.height
                draw: context => {
                    const beats = backend.beatsPerBar
                    const cx = width / 2
                    // A gap between segments, none when the bar is one beat.
                    const gap = beats > 1 ? Math.min(0.14, Math.PI / beats * 0.3) : 0
                    context.lineCap = "round"
                    for (let i = 0; i < beats; ++i) {
                        const accented = (backend.accents >> i) & 1
                        const silent = (backend.silentBeats >> i) & 1
                        const current = backend.playing && backend.beat === i + 1
                        context.strokeStyle = accented ? theme.accent : theme.foreground
                        // A silent beat is a faint segment.
                        context.globalAlpha = (silent ? 0.3 : 1) * (current ? 0.45 + 0.55 * ring.flash : 0.3)
                        context.lineWidth = (accented ? 5 : 3) * win.zoom
                        context.beginPath()
                        context.arc(cx, ring.centreY, ring.radius, ring.angle(i) + gap, ring.angle(i + 1) - gap)
                        context.stroke()
                        // The clicks between beats, as small marks.
                        context.globalAlpha = 0.5
                        context.fillStyle = theme.foreground
                        for (let k = 1; k < backend.subdivision; ++k) {
                            const a = ring.angle(i + k / backend.subdivision)
                            context.beginPath()
                            context.arc(cx + Math.cos(a) * ring.radius, ring.centreY + Math.sin(a) * ring.radius,
                                        2 * win.zoom, 0, 2 * Math.PI)
                            context.fill()
                        }
                    }
                }
            }

            Rectangle {
                readonly property real a: ring.angle(ring.progress)
                visible: backend.playing
                width: 10 * win.zoom
                height: width
                radius: width / 2
                x: parent.width / 2 + Math.cos(a) * ring.radius - width / 2
                y: ring.centreY + Math.sin(a) * ring.radius - height / 2
                color: theme.foreground
            }

            // Click a segment to accent its beat.
            MouseArea {
                anchors.horizontalCenter: parent.horizontalCenter
                y: ring.centreY - height / 2
                width: ring.radius * 2 + 16 * win.zoom
                height: width
                cursorShape: Qt.PointingHandCursor
                onClicked: mouse => {
                    const a = Math.atan2(mouse.y - height / 2, mouse.x - width / 2) + Math.PI / 2
                    const turn = (a + 2 * Math.PI) % (2 * Math.PI) / (2 * Math.PI)
                    backend.cycleBeat(Math.floor(turn * backend.beatsPerBar))
                }
            }
        }
    }

    // Pulse: one soft circle that swells on each click, bigger and in the
    // accent colour on an accent.
    Component {
        id: pulseView
        Item {
            id: pulse
            readonly property bool accented: (backend.accents >> (backend.beat - 1)) & 1
            readonly property bool silent: (backend.silentBeats >> (backend.beat - 1)) & 1
            property real level: 0

            Connections {
                target: beatVisualization
                function onBeatStarted(count) { levelAnimation.restart() }
            }
            Connections {
                target: backend
                function onPlayingChanged() {
                    levelAnimation.stop()
                    pulse.level = 0
                }
            }
            NumberAnimation {
                id: levelAnimation
                target: pulse; property: "level"; from: 1; to: 0
                duration: beatVisualization.beatMs * 0.9
                easing.type: Easing.OutCubic
            }

            Rectangle {
                id: pulseOutline
                anchors.horizontalCenter: parent.horizontalCenter
                y: 6 * win.zoom
                width: 70 * win.zoom
                height: width
                radius: width / 2
                color: "transparent"
                border.color: win.tint(0.15)
            }

            Rectangle {
                anchors.centerIn: pulseOutline
                width: pulseOutline.width
                height: width
                radius: width / 2
                scale: 0.7 + 0.3 * pulse.level * (pulse.silent ? 0 : pulse.accented ? 1 : 0.75)
                color: pulse.accented ? theme.accent : theme.foreground
                opacity: 0.15 + (pulse.silent ? 0.15 : 0.7) * pulse.level
            }

            BeatDots {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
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
                            ["S", qsTr("Sound")],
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

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    spacing: 14

                    KeyGroup {
                        Layout.fillWidth: true
                        title: qsTr("Tempo")
                        keys: [
                            ["↑ ↓", qsTr("Start tempo")],
                            ["Pg↑↓", qsTr("End tempo")],
                            ["R", qsTr("Mode")],
                            ["T", qsTr("Bars / time")],
                            [", .", qsTr("Ramp length")],
                            ["[ ]", qsTr("Step size")],
                            ["E", qsTr("Ramp end")]
                        ]
                    }

                    KeyGroup {
                        Layout.fillWidth: true
                        title: qsTr("Bar")
                        keys: [
                            ["← →", qsTr("Beats per bar")],
                            ["N", qsTr("Meter")],
                            ["B", qsTr("Grouping")],
                            ["C", qsTr("Count-in")],
                            ["⇧M", qsTr("Gap bars")]
                        ]
                    }
                }
            }

            Item { Layout.fillHeight: true }

            Note {
                text: qsTr("Shift for bigger steps. Click the tempo to tap, a beat to accent or silence it. Scroll a value to change it. Click the practice time at the top to reset it, scroll it for a goal.")
            }
        }
    }
}
