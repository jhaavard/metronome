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
// from above on the left, with a soft shine that squashes with it, and
// holds a few small air bubbles that turn and squash with the gel, so
// its turning shows. Each hop is thrown with just the speed and gravity
// to land on time; and it all runs on a clock kept in step with the
// beat, so it looks the same at any tempo, only faster or slower.

import QtQuick
import Tempo

Item {
    id: jelly
    // Its name, as V shows it.
    readonly property string title: qsTr("Jelly")
    // Everything this view knows of the app (Scene.qml).
    required property Scene scene
    readonly property int beats: scene.beatsPerBar
    readonly property real floorY: scene.bandBottom
    // The blob's size: the same however many beats a bar has, as if
    // it had four, within the band and the window.
    readonly property real room: Math.max(12 * scene.zoom, width - 60 * scene.zoom)
    readonly property real radius: Math.max(5 * scene.zoom, Math.min((Math.max(12 * scene.zoom, Math.min(width / 2 - 16 * scene.zoom, (scene.bandBottom - scene.bandTop) / 2))) * 0.36, 0.3 * Math.min(room, 440 * scene.zoom) / 4))
    // Room for each beat along the floor: the row spreads wider for
    // more beats, as far as the window lets it, so the places stay
    // apart; past that they draw closer.
    readonly property real slot: Math.min(room, Math.max(440 * scene.zoom, beats * 2.6 * radius)) / Math.max(beats, 2)
    // How high a hop rises at most: the band, less the blob.
    readonly property real rise: Math.max(4 * scene.zoom, floorY - scene.bandTop - 2.2 * radius)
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

    // The blob moves on its own clock, kept in step with the beat: its
    // hop, squash and wobble are the same at every tempo, as at 80 BPM,
    // played faster or slower. A beat on its clock is always this long,
    // in seconds, and its clock runs at this many of its seconds to one
    // of ours: set as it springs off, for the beat it is crossing, so a
    // hop in the air lands on its click even as the tempo changes.
    readonly property real beatTime: 0.75
    property real pace: 1

    // Throws the blob to land at x by a beat from now: in seconds of
    // its own clock.
    function hop(x, seconds) {
        hopped = true
        pace = beatTime * 1000 / scene.beatMs
        const c = centre()
        const restY = floorY - radius
        // As high as a steady gravity throws it in that time, within
        // the band. Gravity is then set to bring it down on time.
        // No two hops quite alike: each a little higher or lower, and
        // given a little spin either way, up to 0.6 of a radian
        // over the hop. It still lands on time.
        // It comes down a little before the click and is on the floor,
        // squashing, as it sounds: so a click a little early, or a late
        // frame, still finds it landed rather than in the air.
        const air = 0.88 * seconds
        const height = Math.min(rise, 2400 * scene.zoom * seconds * seconds / 8) * (0.88 + 0.14 * Math.random())
        gravity = 8 * height / (air * air)
        const vx = (x - c.x) / air
        const vy = (restY - c.y - gravity * air * air / 2) / air
        const spin = (2 * Math.random() - 1) * 0.6 / air
        const was = centreOld()
        for (let i = 0; i < count; ++i) {
            // Keep a little of each point's own wobble.
            const wobbleX = (xs[i] - oldXs[i]) - (c.x - was.x)
            const wobbleY = (ys[i] - oldYs[i]) - (c.y - was.y)
            const turnX = -spin * (ys[i] - c.y), turnY = spin * (xs[i] - c.x)
            oldXs[i] = xs[i] - (vx + turnX) * tick - 0.78 * wobbleX
            oldYs[i] = ys[i] - (vy + turnY) * tick - 0.78 * wobbleY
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
        target: scene
        function onBeatStarted(count) {
            const beat = (scene.beat - 1) % Math.max(1, jelly.beats)
            // It lands on this beat now; flash if it is accented.
            jelly.accentFlash = (scene.accents >> beat) & 1
            if (jelly.accentFlash && count > 1)
                flashAnimation.restart()
            jelly.hop(jelly.placeX((beat + 1) % jelly.beats), jelly.beatTime)
        }
    }
    Connections {
        target: scene
        function onPlayingChanged() { jelly.moving = true }
    }
    Clock {
        running: scene.playing || jelly.moving
        onAdvanced: ms => {
            jelly.step(ms / 1000 * jelly.pace)
            jelly.draw()
        }
    }
    NumberAnimation {
        id: flashAnimation
        target: jelly; property: "flash"; from: 1; to: 0
        duration: Math.min(scene.beatMs, 300)
        easing.type: Easing.OutCubic
    }

    // The blob, drawn by the graphics card (jellybody.h) from the points
    // handed to it each frame.
    JellyBody {
        id: body
        anchors.fill: parent
        radius: jelly.radius
        floorY: jelly.floorY
        rise: jelly.rise
        zoom: scene.zoom
        color: scene.foreground
        accent: scene.accent
        background: scene.background
        light: scene.light
        flash: jelly.flash
        accentFlash: jelly.accentFlash
    }
    function draw() { body.setPoints(xs, ys) }
}
