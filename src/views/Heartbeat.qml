// Heartbeat: the bar as a heart monitor's sweep. A cursor crosses the screen
// once a bar, drawing a glowing line in which every click is a beat of a
// heart: a tall spike on a beat, taller and in the accent colour on an
// accent, a small blip between beats, and nothing on a silent beat.
// Behind the cursor the line fades like a screen's afterglow; ahead of
// it is the last bar, dimmer, so the next spike is in sight before the
// cursor reaches it. A dot rides the line and leaps on each click.
// Started, the heartbeats still on the screen stay until the cursor
// sweeps over them again, and the rest of the screen is flat: the
// heartbeats are drawn there from the first click on, as the cursor first
// sweeps over it, and the dot shows from that click. Chosen while playing,
// the screen starts flat.
// Stopped, it flatlines: the cursor sweeps on once more, drawing a flat
// line over the last beats, then the screen settles, flat and dim.
//
// The cursor follows the same steered timeline as the Drops.

import QtQuick
import Tempo

Item {
    id: monitor
    // Its name, as V shows it.
    readonly property string title: qsTr("Heartbeat")
    // Everything this view knows of the app (Scene.qml).
    required property Scene scene
    readonly property int beats: scene.beatsPerBar
    readonly property int clicks: Math.max(1, scene.subdivision)
    readonly property real start: (width - span) / 2
    readonly property real span: width - 48 * scene.zoom
    // An accented spike reaches the top of the band, the dip after
    // a spike the bottom.
    readonly property real amp: Math.max(0.2, (scene.bandBottom - scene.bandTop) / 52)
    readonly property real level: scene.bandTop + 40 * amp
    onLevelChanged: rebuild()
    onAmpChanged: rebuild()
    onSpanChanged: rebuild()
    // The sweep wraps a quarter beat before beat 1, so beat 1's
    // spike is clear of the edge.
    readonly property real lead: 0.25

    // The timeline, in beats (BeatTimeline.qml).
    BeatTimeline {
        id: timeline
        scene: monitor.scene
    }
    property alias position: timeline.position
    property alias target: timeline.target
    property alias rate: timeline.rate
    property alias side: timeline.side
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
    readonly property bool flatlining: !scene.playing && settled < 1
    // How much of the screen the cursor has drawn since the first
    // click it caught, from just before that click, and where on the
    // timeline that was; the rest is still flat. Kept after Stop.
    property bool begun: false
    property real drawnFrom: 0
    property real drawnBase: 0
    property real drawn: scene.playing ? 0 : 1
    // Where the screen still showed heartbeats at Start, column by column
    // across it: kept until the cursor draws over them.
    property var kept: []
    onKeptChanged: keptArt.requestPaint()
    function isKept(at) {
        return kept.length > 0 && kept[Math.min(kept.length - 1, Math.floor(mod(at, 1) * kept.length))]
    }
    // Whether a share of the way across shows heartbeats, rather than the
    // flat line, while playing or as stopped.
    function showsBeats(at, stopped) {
        if (stopped && (swept >= 1 || mod(at - stopCursor, 1) < swept))
            return false
        return isKept(at) || drawn >= 1 || mod(at - drawnFrom, 1) < drawn
    }
    // The cursor, a share of the way across.
    function cursorNow() {
        return scene.playing ? (along + lead) / beats : mod(stopCursor + swept, 1)
    }
    // Whether a share of the way across has been swept flat.
    function isFlat(at) {
        if (scene.playing)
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
        target: scene
        function onZoomChanged() { monitor.rebuild() }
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
            if (t > -0.2 && t < 0.6 && !((scene.silentBeats >> beat) & 1))
                y += ((scene.accents >> beat) & 1 ? 40 : 30) * z * heartbeat(t)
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
        if (!scene)   // Not yet, while it is made.
            return
        const points = []
        const step = 1.2 * scene.zoom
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
        target: timeline
        function onClicked(count, afresh) {
            if (!monitor.begun) {
                // The first click caught: the drawing starts here.
                monitor.begun = true
                monitor.drawnFrom = monitor.mod((monitor.side + monitor.lead - 0.1) / monitor.beats, 1)
                monitor.drawnBase = monitor.position
            }
            const i = scene.beat - 1
            if ((scene.silentBeats >> i) & 1)
                return
            monitor.flashAccent = (scene.accents >> i) & 1
            flashAnimation.restart()
        }
    }
    Connections {
        target: scene
        function onPlayingChanged() {
            if (scene.playing) {
                // What is still on the screen stays, until drawn over.
                const columns = Math.max(64, Math.ceil(monitor.span))
                const kept = []
                for (let i = 0; i < columns; ++i)
                    kept.push(monitor.showsBeats((i + 0.5) / columns, true))
                monitor.kept = kept
                monitor.drawn = 0
                monitor.begun = false
            }
            if (!scene.playing) {
                // Flatline from where the cursor is now.
                monitor.stopCursor = monitor.target > 0 ? monitor.mod((monitor.along + monitor.lead) / monitor.beats, 1) : 0
                monitor.swept = monitor.target > 0 ? 0 : 1
                monitor.settled = 0
            }
            timeline.reset()
        }
        // A click on a beat can change its accent and its silence at once:
        // redrawn once both are in.
        function onAccentsChanged() { Qt.callLater(monitor.rebuild) }
        function onSilentBeatsChanged() { Qt.callLater(monitor.rebuild) }
    }
    Connections {
        target: scene
        function onColorsChanged() { screen.requestPaint() }
    }
    Clock {
        running: scene.playing || monitor.flatlining
        onAdvanced: ms => {
            if (scene.playing) {
                timeline.advance(ms)
                monitor.drawn = monitor.begun ? Math.min(1, (monitor.position - monitor.drawnBase + 0.1) / monitor.beats) : 0
            } else if (monitor.swept < 1) {
                // Sweeping on at the tempo it stopped at.
                monitor.swept = Math.min(1, monitor.swept + ms / (monitor.beats * scene.beatMs))
            } else {
                monitor.settled = Math.min(1, monitor.settled + ms / 700)
            }
        }
    }
    NumberAnimation {
        id: flashAnimation
        target: monitor; property: "flash"; from: 1; to: 0
        duration: Math.min(450, scene.beatMs * 0.8)
        easing.type: Easing.OutCubic
    }

    // The screen: the line, drawn once for the bar, at full
    // strength, and the flat line it becomes after Stop; a shader
    // lights them by the sweep each frame, so nothing is redrawn as
    // the cursor moves.
    Item {
        id: screen
        readonly property real margin: 6 * scene.zoom
        y: scene.bandTop - margin
        width: parent.width
        height: Math.max(1, scene.bandBottom - scene.bandTop + 2 * margin)
        function requestPaint() {
            lineArt.requestPaint()
            flatArt.requestPaint()
            keptArt.requestPaint()
        }
        // A line through points: a soft wide glow, then the line itself.
        function stroke(context, points, from, to, colour) {
            context.beginPath()
            for (let i = from; i <= to; ++i)
                context.lineTo(points[i].x, points[i].y - y)
            context.lineJoin = "round"
            context.lineCap = "round"
            context.lineWidth = 5 * scene.zoom
            context.strokeStyle = Qt.rgba(colour.r, colour.g, colour.b, 0.16)
            context.stroke()
            context.lineWidth = 1.7 * scene.zoom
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
                const points = monitor.line
                if (points.length < 2)
                    return
                screen.stroke(context, points, 0, points.length - 1, scene.foreground)
                // Accented beats' spikes again, in the accent colour.
                const perBeat = (points.length - 1) / monitor.beats
                for (let j = 0; j < monitor.beats; ++j) {
                    if (!((scene.accents >> j) & 1) || ((scene.silentBeats >> j) & 1))
                        continue
                    const centre = (j + monitor.lead) * perBeat
                    screen.stroke(context, points, Math.max(0, Math.floor(centre - 0.09 * perBeat)),
                                  Math.min(points.length - 1, Math.ceil(centre + 0.11 * perBeat)), scene.accent)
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
                const level = monitor.level
                screen.stroke(context, [{ x: monitor.start, y: level }, { x: monitor.start + monitor.span, y: level }],
                              0, 1, scene.foreground)
            }
        }
        // The kept heartbeats as a strip, a column a pixel, lit where kept.
        Canvas {
            id: keptArt
            width: Math.max(1, monitor.kept.length)
            height: 1
            visible: false
            onPaint: {
                const context = getContext("2d")
                context.clearRect(0, 0, width, height)
                context.fillStyle = "white"
                const kept = monitor.kept
                for (let i = 0; i < kept.length; ) {
                    if (!kept[i]) {
                        ++i
                        continue
                    }
                    let j = i
                    while (j < kept.length && kept[j])
                        ++j
                    context.fillRect(i, 0, j - i, 1)
                    i = j
                }
            }
        }
        ShaderEffect {
            anchors.fill: parent
            property var line: ShaderEffectSource { sourceItem: lineArt; hideSource: true }
            property var flatLine: ShaderEffectSource { sourceItem: flatArt; hideSource: true }
            property var kept: ShaderEffectSource { sourceItem: keptArt; hideSource: true; smooth: false }
            property real start: monitor.start / Math.max(1, width)
            property real span: monitor.span / Math.max(1, width)
            property real cursor: monitor.cursorNow()
            property real gap: 9 * scene.zoom / Math.max(1, monitor.span)
            property real playing: scene.playing ? 1 : 0
            property real settle: monitor.swept < 1 ? 0 : monitor.settled
            property real stopCursor: monitor.stopCursor
            property real swept: monitor.swept
            property real drawnFrom: monitor.drawnFrom
            property real drawn: monitor.drawn
            fragmentShader: "qrc:/shaders/heartbeat.frag.qsb"
        }
    }

    // The dot on the line at the cursor, with a halo that swells on a click.
    Rectangle {
        id: halo
        visible: scene.playing && monitor.begun
        width: (8 + 18 * monitor.flash) * scene.zoom
        height: width
        radius: width / 2
        x: dot.x + dot.width / 2 - width / 2
        y: dot.y + dot.height / 2 - height / 2
        color: monitor.flashAccent ? scene.accent : scene.foreground
        opacity: 0.35 * monitor.flash
    }
    Rectangle {
        id: dot
        visible: (scene.playing && monitor.begun) || monitor.swept < 1
        width: 6 * scene.zoom
        height: width
        radius: width / 2
        x: (scene.playing ? monitor.xAt(monitor.along) : monitor.start + monitor.mod(monitor.stopCursor + monitor.swept, 1) * monitor.span) - width / 2
        y: (scene.playing ? monitor.level - monitor.rise(monitor.along) : monitor.level) - height / 2
        color: scene.foreground
    }
}
