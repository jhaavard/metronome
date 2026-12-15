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
    // As glass, only as clear as the theme can afford and stay legible
    // over whatever is behind (Theme).
    color: backend.glass
           ? Qt.rgba(theme.background.r, theme.background.g, theme.background.b, theme.glassOpacity)
           : theme.background
    Binding { target: theme; property: "glass"; value: backend.glass }

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: win.color
    Material.foreground: theme.foreground

    // The design's values live in Style, for every part of the window; the
    // window keeps its size there, and reads them back under its own names.
    Binding { target: Style; property: "windowWidth"; value: win.width }
    Binding { target: Style; property: "windowHeight"; value: win.height }
    readonly property bool rightToLeft: Style.rightToLeft
    readonly property real zoom: Style.zoom
    readonly property real textZoom: Style.textZoom
    readonly property real textL: Style.textL
    readonly property real textM: Style.textM
    readonly property real textS: Style.textS
    readonly property real inkHigh: Style.inkHigh
    readonly property real inkMid: Style.inkMid
    readonly property real inkLow: Style.inkLow
    function tint(alpha) { return Style.tint(alpha) }
    function timeLabel(totalSeconds) { return Style.timeLabel(totalSeconds) }

    // Focus: while playing, everything but the tempo, the beats, the ramp
    // and Play fades away after a moment, and comes back on any move or change.
    Timer { id: wakeTimer; interval: 2500 }
    function wake() { wakeTimer.restart() }
    readonly property bool resting: backend.playing && !wakeTimer.running
                                    && !presetPopup.visible && !settingsPanel.visible && !help.visible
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

    function loadPresetSlot(slot) {
        if (!presetPopup.presetIsSaved(slot))
            return
        backend.loadPreset(slot)
        presetPopup.close()
    }
    function savePresetSlot(slot) {
        backend.savePreset(slot)
        notify(qsTr("Saved to slot %1").arg(slot + 1))
    }
    // Opens one panel, closing any other, or closes it if it is open.
    function togglePopup(popup) {
        if (popup.opened) {
            popup.close()
        } else {
            for (const other of [presetPopup, settingsPanel, help])
                if (other !== popup)
                    other.close()
            popup.open()
        }
    }

    // What the ramp strip says

    // The mode the ramp strip shows: the one chosen, or in Constant the
    // last one with a ramp, so it fades out as it was.
    property int rampShown: 1
    Component.onCompleted: if (backend.rampMode !== 0) rampShown = backend.rampMode
    Connections {
        target: backend
        function onRampModeChanged() {
            if (backend.rampMode !== 0)
                win.rampShown = backend.rampMode
        }
    }

    readonly property var modeNames: [qsTr("Constant"), qsTr("Gradual"), qsTr("Stepwise")]
    readonly property string rampIntervalLabel: {
        let interval = ""
        if (win.rampShown === 1) {
            interval = backend.rampByTime ? qsTr("over %1").arg(backend.rampTimeLabel)
                                          : qsTr("over %Ln bars", "", backend.rampBars)
        } else if (win.rampShown === 2) {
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
        if (win.rampShown === 0)
            return ""
        return qsTr("%1 left").arg(backend.rampByTime ? timeLabel(backend.rampRemaining)
                                                      : qsTr("%Ln bars", "", backend.rampRemaining))
    }
    // Where the tempo is between the start and the end, 0 to 1.
    readonly property real rampTempoFraction: {
        if (win.rampShown === 0)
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

    // A view that wants room (its wide property, as the count's tape has)
    // widens the window to about three times its width, within most of
    // the screen, keeping its middle; the next view without it gives the
    // window back the width it had. Full screen, nothing is changed.
    property int narrowWidth: 0
    function fitToView() {
        const wide = view.item && view.item.wide === true // qmllint disable missing-property
        // Hyprland's own word on whether it floats or fills the screen is
        // what counts (WindowFit); Qt calls a placed floating window
        // maximized. Full screen, the width is not the window's own.
        if (win.visibility === Window.FullScreen)
            return
        // Views picked in the settings are tried out in place: the window
        // keeps its size until the panel closes, on the view picked last.
        if (settingsPanel.visible)
            return
        if (wide && narrowWidth === 0) {
            narrowWidth = win.width
            windowFit.setWidth(Math.min(Math.round(3 * win.width), Math.round(0.75 * Screen.width)))
        } else if (!wide && narrowWidth > 0) {
            windowFit.setWidth(narrowWidth)
            narrowWidth = 0
        }
    }

    // How the beats on screen are set against the clicks.
    function syncLabel() {
        const ms = backend.visualOffset
        return ms === 0 ? qsTr("Beats in time with the clicks")
             : ms > 0 ? qsTr("Beats %1 ms later").arg(ms) : qsTr("Beats %1 ms earlier").arg(-ms)
    }

    function toggleFullScreen() {
        if (win.visibility === Window.FullScreen)
            win.showNormal()
        else
            win.showFullScreen()
    }

    // A short note at the top, for what nothing else on screen shows; it
    // stays a little longer when given how long, in milliseconds.
    function notify(text, duration) {
        toast.text = text
        toastTimer.interval = duration === undefined ? 1400 : duration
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
        function onVisualOffsetChanged() { win.notify(win.syncLabel()) }
        // Another output: its name, and the sync kept for it, which
        // Ctrl+arrows set for it alone.
        function onOutputChanged() { win.notify(qsTr("%1: %2").arg(backend.outputName).arg(win.syncLabel())) }
        function onTapped(count) { win.notify(qsTr("Tap %1").arg(count)) }
        function onRampFinished() { win.notify(qsTr("Reached %1 BPM").arg(backend.endBpm)) }
        function onPracticeMinutesChanged() {
            win.notify(backend.practiceMinutes > 0 ? qsTr("Practice for %Ln minutes", "", backend.practiceMinutes)
                                                   : qsTr("Practice timer off"))
        }
        // The clicks have stopped and the bell rings.
        function onPracticeFinished() { win.notify(qsTr("Practice time is up"), 5000) }
    }

    // Shortcuts

    Shortcut { sequence: "H"; context: Qt.ApplicationShortcut; onActivated: win.togglePopup(help) }
    Shortcut { sequence: "P"; context: Qt.ApplicationShortcut; onActivated: win.togglePopup(presetPopup) }
    Shortcut { sequence: "S"; context: Qt.ApplicationShortcut; onActivated: win.togglePopup(settingsPanel) }
    Repeater {
        model: backend.presetSlots
        Item {
            required property int index
            Shortcut {
                sequence: String(index + 1)
                context: Qt.ApplicationShortcut
                enabled: presetPopup.opened
                onActivated: win.loadPresetSlot(index)
            }
            Shortcut {
                sequence: "Ctrl+" + (index + 1)
                context: Qt.ApplicationShortcut
                enabled: presetPopup.opened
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
    Shortcut { sequence: "C"; onActivated: backend.cyclePracticeMinutes() }
    Shortcut {
        sequence: "Shift+C"
        enabled: backend.practiceMinutes > 0
        onActivated: {
            backend.restartPractice()
            win.notify(qsTr("Practice timer restarted"))
        }
    }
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

    // The window's parts are in src/ui: the pieces it is built from, and
    // the Presets and Help panels.

    // The window

    Item {
        id: appContent
        anchors.fill: parent
        visible: !presetPopup.visible && !settingsPanel.visible && !help.visible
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

        // The corners: presets on the left; settings and help on the right.
        IconButton {
            id: presetsHint
            objectName: "presetsButton"
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.margins: 18
            opacity: win.chromeOpacity
            key: "P"
            label: qsTr("Presets")
            // A bookmark.
            draw: context => {
                context.beginPath()
                context.moveTo(6, 3.5)
                context.lineTo(16, 3.5)
                context.lineTo(16, 18.5)
                context.lineTo(11, 14.5)
                context.lineTo(6, 18.5)
                context.closePath()
                context.stroke()
            }
            onActivated: win.togglePopup(presetPopup)
        }

        // The practice timer, beside the presets: click for the next
        // length, scroll to change it by a minute.
        IconButton {
            objectName: "practiceButton"
            anchors.left: presetsHint.right
            anchors.leftMargin: 14
            anchors.verticalCenter: presetsHint.verticalCenter
            opacity: win.chromeOpacity
            key: "C"
            label: qsTr("Practice timer")
            // A stopwatch.
            draw: context => {
                context.beginPath()
                context.arc(11, 12.5, 7, 0, 2 * Math.PI)
                context.stroke()
                context.beginPath()
                context.moveTo(9, 3)
                context.lineTo(13, 3)
                context.moveTo(11, 3)
                context.lineTo(11, 5.5)
                context.moveTo(11, 12.5)
                context.lineTo(11, 8.5)
                context.moveTo(16.4, 6.4)
                context.lineTo(17.6, 5.2)
                context.stroke()
            }
            onActivated: backend.cyclePracticeMinutes()
            onStepped: (steps, big) => backend.nudgePracticeMinutes(steps * (big ? 5 : 1))
        }

        Row {
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: 18
            spacing: 14
            opacity: win.chromeOpacity
            IconButton {
                objectName: "settingsButton"
                key: "S"
                label: qsTr("Settings")
                // A cog: eight teeth round a ring.
                draw: context => {
                    context.beginPath()
                    for (let i = 0; i < 16; ++i) {
                        const a = (i - 0.35) * Math.PI / 8
                        const b = (i + 0.35) * Math.PI / 8
                        const r = i % 2 === 0 ? 8.3 : 6.9
                        if (i === 0)
                            context.moveTo(11 + r * Math.cos(a), 11 + r * Math.sin(a))
                        else
                            context.lineTo(11 + r * Math.cos(a), 11 + r * Math.sin(a))
                        context.lineTo(11 + r * Math.cos(b), 11 + r * Math.sin(b))
                    }
                    context.closePath()
                    context.stroke()
                    context.beginPath()
                    context.arc(11, 11, 2.4, 0, 2 * Math.PI)
                    context.stroke()
                }
                onActivated: win.togglePopup(settingsPanel)
            }
            IconButton {
                objectName: "helpButton"
                key: "H"
                label: qsTr("Help")
                // A question mark in a ring.
                draw: context => {
                    context.beginPath()
                    context.arc(11, 11, 8.5, 0, 2 * Math.PI)
                    context.stroke()
                    context.beginPath()
                    context.arc(11, 8.8, 2.6, Math.PI * 1.1, Math.PI * 2.35)
                    context.lineTo(11, 12.6)
                    context.stroke()
                    context.beginPath()
                    context.arc(11, 15.4, 0.7, 0, 2 * Math.PI)
                    context.fill()
                }
                onActivated: win.togglePopup(help)
            }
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
                overlay: unfaded
                bandTop: column.y + bpmLabel.y + bpmLabel.height + 12 * win.zoom
                bandBottom: column.y + beatRowHolder.y - 6 * win.zoom
                clearTop: presetsHint.y + presetsHint.height + 8
                cornerRadius: win.visibility === Window.FullScreen ? 0 : theme.radius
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
                    setSource("views/" + backend.view + ".qml", { scene: scene })
                }
                onLoaded: {
                    win.fitToView()
                    if (announce)
                        win.notify(item.title) // qmllint disable missing-property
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
            // Above the scene and not faded back, for what a view wants to
            // stand out (Scene.overlay); it still dips with the view.
            Item {
                id: unfaded
                anchors.fill: parent
                opacity: view.opacity / view.shown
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

        // What is left of the practice, where the notes show; it stays,
        // quietly, while playing, and gives way to a note.
        Label {
            objectName: "practiceRemaining"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 22
            visible: backend.practiceMinutes > 0 && !toastTimer.running && !backend.audioFailed
            text: win.timeLabel(backend.practiceRemaining)
            color: theme.foreground
            opacity: win.resting ? win.inkLow : win.inkMid
            Behavior on opacity { NumberAnimation { duration: 400 } }
            font.pixelSize: win.textM
            font.features: { "tnum": 1 }
            Accessible.name: qsTr("Practice timer") + " " + text
        }

        Label {
            objectName: "noAudio"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 22
            visible: backend.audioFailed && !toastTimer.running
            text: qsTr("No audio output")
            color: theme.warning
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
                // Faded in and out as a mode with a ramp is chosen or left;
                // its room is kept either way, so nothing moves.
                opacity: backend.rampMode === 0 ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.InOutQuad } }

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
                        // The part played, brightening from the start
                        // towards the tempo now.
                        Rectangle {
                            objectName: "rampPlayed"
                            anchors.verticalCenter: parent.verticalCenter
                            width: rampPosition.x + rampPosition.width / 2
                            height: 2
                            radius: 1
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: win.tint(0.25) }
                                GradientStop { position: 1; color: win.tint(win.inkMid) }
                            }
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
                            model: win.rampShown === 2 && steps > 1 && room / steps >= 6 * win.textZoom ? steps - 1 : 0
                            Rectangle {
                                required property int index
                                readonly property real fraction: (index + 1) * backend.stepBpm / rampSteps.span
                                anchors.verticalCenter: parent.verticalCenter
                                x: Math.round(rampPosition.width / 2 + rampSteps.room * fraction - width / 2)
                                width: 1
                                height: 6 * win.textZoom
                                color: fraction <= win.rampTempoFraction + 1e-6 ? win.tint(win.inkMid) : win.tint(Style.inkDot)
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
                                enabled: win.rampShown === 2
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

            // The three ways the tempo can go, under the ramp they shape.
            Row {
                id: modeSwitch
                objectName: "modeSwitch"
                readonly property string current: win.modeNames[backend.rampMode]
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 6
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

            Item { Layout.preferredHeight: 4 }

            // Play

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
                        // Muted, it says so plainly, and quieter.
                        text: backend.muted ? qsTr("muted") : backend.volume + "%"
                        quiet: backend.muted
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

    // The panels, covering the window: P, S and H open them.
    PresetsPanel {
        id: presetPopup
        onLoadSlot: slot => win.loadPresetSlot(slot)
        onSaveSlot: slot => win.savePresetSlot(slot)
    }

    SettingsPanel {
        id: settingsPanel
        onClosed: win.fitToView()
    }

    HelpPanel {
        id: help
    }
}
