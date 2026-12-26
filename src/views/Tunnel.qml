// Tunnel: flying down a tunnel where every click is a frame rushing
// toward you. A fixed gate stands at the front; each click's frame
// starts deep in the tunnel, speeds up as perspective brings it near,
// and locks into the gate as it sounds, then flies past and fades. A
// bar's worth is in sight ahead: a beat's frame carries its number,
// an accented one is in the accent colour, a silent one faint, and the
// clicks between beats are thin frames. Frames further off are turned a
// little, so the tunnel spirals and each one untwists into line with
// the gate as it lands. The gate flashes on each beat. Unlike the
// other scenes, the tunnel fills the whole window: the gate is the
// window's own edge, round at the corners as the window is, and every
// frame has the window's shape, so each lands on the window's border.
//
// It follows the same steered timeline as the other moving views.

import QtQuick
import Tempo

Item {
    id: tunnel
    // Its name, as V shows it.
    readonly property string title: qsTr("Tunnel")
    // Everything this view knows of the app (Scene.qml).
    required property Scene scene
    readonly property int beats: scene.beatsPerBar
    readonly property int clicks: Math.max(1, scene.subdivision)
    readonly property real cx: width / 2
    readonly property real cy: height / 2
    // Half the gate's width and height: the window's; the smaller of the
    // two; the width of a beat's frame; and the rounding of the gate's
    // corners, the window's own.
    readonly property real gateX: Math.max(1, width / 2)
    readonly property real gateY: Math.max(1, height / 2)
    readonly property real gate: Math.min(gateX, gateY)
    readonly property real line: Math.max(1.4 * scene.zoom, gate / 70)
    readonly property real corner: Math.min(scene.cornerRadius, gate)
    // How many beats ahead are in sight: about a bar.
    readonly property int ahead: Math.max(3, Math.min(6, beats))
    // How far off the furthest frames are, for the rails.
    readonly property real far: scaleAt(ahead + 0.5)

    // The timeline, in beats (BeatTimeline.qml).
    BeatTimeline {
        id: timeline
        scene: tunnel.scene
    }
    property alias position: timeline.position
    property alias target: timeline.target
    property alias rate: timeline.rate
    property alias side: timeline.side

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
        const playing = scene.playing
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
            const accented = onBeat && ((scene.accents >> beat) & 1)
            const silent = onBeat && ((scene.silentBeats >> beat) & 1)
            const s = scaleAt(before)
            // Faint far off, bright near, fading as it flies past; and
            // fading in from nothing as it comes into sight, over its
            // first three quarters of a beat.
            const sighted = Math.min(1, (ahead + 0.5 - before) / 0.75)
            const nearness = (before >= 0 ? Math.pow(s, 1.6) : Math.max(0, 1 + before / 0.25))
                             * sighted * sighted * (3 - 2 * sighted)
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
        const silentNow = (scene.silentBeats >> landed) & 1
        gateFlash = playing && !silentNow ? Math.exp(-since * scene.beatMs / 200) : 0
        gateAccent = (scene.accents >> landed) & 1
    }

    Connections {
        target: scene
        function onPlayingChanged() {
            timeline.reset()
            tunnel.update()
        }
        // A click on a beat can change its accent and its silence at once:
        // redrawn once both are in.
        function onAccentsChanged() { Qt.callLater(tunnel.update) }
        function onSilentBeatsChanged() { Qt.callLater(tunnel.update) }
    }
    Clock {
        running: scene.playing
        onAdvanced: ms => {
            timeline.advance(ms)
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
            height: 1 * scene.zoom
            transformOrigin: Item.Left
            rotation: Math.atan2(toY - fromY, toX - fromX) * 180 / Math.PI
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: scene.tint(0.14) }
                GradientStop { position: 1; color: scene.tint(0) }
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
                border.color: frame && frame.accented ? scene.accent : scene.foreground
                antialiasing: true
                // A beat's frame carries its number, bottom left inside,
                // clear of the corner buttons at the top of the window.
                Text {
                    visible: frame !== null && frame.numbered
                    x: tunnel.gate * 0.07 * (frame ? frame.scale : 0)
                    y: parent.height - height - tunnel.gate * 0.06 * (frame ? frame.scale : 0)
                    transformOrigin: Item.BottomLeft
                    scale: frame ? frame.scale : 1
                    text: frame ? frame.beat + 1 : ""
                    color: frame && frame.accented ? scene.accent : scene.foreground
                    font.pixelSize: Math.max(1, Math.round(tunnel.gate * 0.14))
                    font.bold: true
                }
            }
        }
    }

    // The gate, the window's border, flashing as a beat lands in it: it
    // brightens and thickens inwards, as there is no room to grow out.
    Rectangle {
        x: tunnel.cx - tunnel.gateX
        y: tunnel.cy - tunnel.gateY
        width: 2 * tunnel.gateX
        height: 2 * tunnel.gateY
        radius: tunnel.corner
        color: "transparent"
        border.width: (0.7 + 1.6 * tunnel.gateFlash) * tunnel.line
        border.color: tunnel.gateFlash > 0.05 && tunnel.gateAccent ? scene.accent : scene.foreground
        opacity: 0.22 + 0.6 * tunnel.gateFlash
        antialiasing: true
    }
}
