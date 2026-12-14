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
// to land on time, so at a fast tempo it hops lower.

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

    // On a beat longer than this the blob waits on the floor, settling,
    // and springs off for a hop of longestHop in time to land on the
    // click, rather than drifting through the whole beat as if on the
    // moon. The wait is at least 0.4 s, long enough to settle: a
    // shorter one would look like a hiccup.
    readonly property real longestBeat: 1.2
    readonly property real longestHop: 0.8
    // A hop waiting to spring off: where to, how long it is in the air,
    // and the time until it springs.
    property var waiting: null
    // How much firmer the gel is than at a slow tempo: from 75 BPM on,
    // more the faster the hops come, up to three times, so it has time
    // to come back between them.
    property real firm: 1

    // Throws the blob to land at x in seconds from now.
    function hop(x, seconds) {
        hopped = true
        waiting = null
        firm = Math.max(1, Math.min(3, 0.8 / scene.beatMs * 1000))
        const c = centre()
        const restY = floorY - radius
        // As high as a steady gravity throws it in that time: the band
        // at a slow tempo, lower when fast. Gravity is then set to
        // bring it down on time.
        // No two hops quite alike: each a little higher or lower, and
        // given a little spin either way, up to 0.6 of a radian
        // over the hop. It still lands on time.
        const height = Math.min(rise, 2400 * scene.zoom * seconds * seconds / 8) * (0.88 + 0.14 * Math.random())
        gravity = 8 * height / (seconds * seconds)
        const vx = (x - c.x) / seconds
        const vy = (restY - c.y - gravity * seconds * seconds / 2) / seconds
        const spin = (2 * Math.random() - 1) * 0.6 / seconds
        const was = centreOld()
        for (let i = 0; i < count; ++i) {
            // Keep a little of each point's own wobble.
            const wobbleX = (xs[i] - oldXs[i]) - (c.x - was.x)
            const wobbleY = (ys[i] - oldYs[i]) - (c.y - was.y)
            const turnX = -spin * (ys[i] - c.y), turnY = spin * (xs[i] - c.x)
            oldXs[i] = xs[i] - (vx + turnX) * tick - 0.78 / (firm * firm) * wobbleX
            oldYs[i] = ys[i] - (vy + turnY) * tick - 0.78 / (firm * firm) * wobbleY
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
        const hold = 0.006 * firm * firm, slide = 1 - 0.6 / firm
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
                    xs[i] += (gx - xs[i]) * hold
                    ys[i] += (gy - ys[i]) * hold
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
                        oldXs[i] = xs[i] - (xs[i] - oldXs[i]) * slide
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
            const to = jelly.placeX((beat + 1) % jelly.beats)
            const seconds = scene.beatMs / 1000
            if (seconds <= jelly.longestBeat)
                jelly.hop(to, seconds)
            else
                jelly.waiting = { x: to, air: jelly.longestHop, wait: seconds - jelly.longestHop }
        }
    }
    Connections {
        target: scene
        function onPlayingChanged() {
            // Stopped, a hop waiting to spring off doesn't.
            jelly.waiting = null
            jelly.moving = true
        }
    }
    Clock {
        running: scene.playing || jelly.moving
        onAdvanced: ms => {
            const w = jelly.waiting
            if (w) {
                w.wait -= ms / 1000
                // Springing off late, it is in the air the less.
                if (w.wait <= 0)
                    jelly.hop(w.x, Math.max(0.05, w.air + w.wait))
            }
            jelly.step(ms / 1000)
            jelly.middleX = jelly.centre().x
            body.requestPaint()
        }
    }
    NumberAnimation {
        id: flashAnimation
        target: jelly; property: "flash"; from: 1; to: 0
        duration: Math.min(scene.beatMs, 300)
        easing.type: Easing.OutCubic
    }

    // How the body is turned and stretched from its round rest shape,
    // as the linear map that best carries the rest shape onto the
    // points about their middle: [a, b, c, d] for x' = a x + c y,
    // y' = b x + d y. For a ring of points the best fit is simple.
    function stretch(c) {
        let a = 0, b = 0, cc = 0, d = 0
        for (let i = 0; i < count; ++i) {
            const px = xs[i] - c.x, py = ys[i] - c.y
            a += px * shape[i].x
            b += py * shape[i].x
            cc += px * shape[i].y
            d += py * shape[i].y
        }
        const k = 2 / (count * radius * radius)
        return [a * k, b * k, cc * k, d * k]
    }
    // The air bubbles caught in the gel, where they sit and how big
    // they are as shares of the radius, at rest.
    readonly property var bubbles: [{ x: 0.38, y: 0.22, r: 0.13 }, { x: -0.12, y: 0.5, r: 0.08 },
                                    { x: 0.5, y: -0.12, r: 0.06 }]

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
        y: Math.round(jelly.floorY + 6 * scene.zoom - height)
        width: Math.ceil(5 * jelly.radius)
        height: Math.ceil(jelly.rise + 4 * jelly.radius + 6 * scene.zoom)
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
            const z = scene.zoom, fg = scene.foreground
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
            // The bubbles, carried round and squashed with the body:
            // each a fine, clear rim, and a fleck of light on its upper
            // left, where the light comes from however it has turned.
            const m = jelly.stretch(c)
            context.save()
            context.setTransform(m[0], m[1], m[2], m[3], c.x - x, c.y - y)
            context.globalAlpha = 0.4
            context.lineWidth = 0.7 * z
            context.strokeStyle = fg
            for (const bubble of jelly.bubbles) {
                context.beginPath()
                context.arc(bubble.x * r, bubble.y * r, bubble.r * r, 0, 2 * Math.PI)
                context.stroke()
            }
            context.restore()
            // Light in any theme, as for the shine below.
            const fleck = scene.light ? scene.background : fg
            const size = Math.sqrt(Math.max(0, m[0] * m[3] - m[1] * m[2]))
            context.globalAlpha = scene.light ? 0.95 : 0.8
            context.fillStyle = fleck
            for (const bubble of jelly.bubbles) {
                const bx = bubble.x * r, by = bubble.y * r, br = bubble.r * r * size
                context.beginPath()
                context.arc(c.x + m[0] * bx + m[2] * by - 0.4 * br, c.y + m[1] * bx + m[3] * by - 0.4 * br,
                            Math.max(0.5 * z, 0.3 * br), 0, 2 * Math.PI)
                context.fill()
            }
            // The shine: a soft highlight near the top, squashed and
            // stretched with the body.
            context.save()
            context.translate(c.x - 0.38 * wide, c.y - 0.5 * tall)
            context.scale(0.36 * wide, 0.22 * tall)
            // Light in any theme: the text colour is light on a dark
            // theme, and on a light one the background is.
            const light = scene.light ? scene.background : fg
            const shine = context.createRadialGradient(0, 0, 0, 0, 0, 1)
            shine.addColorStop(0, Qt.rgba(light.r, light.g, light.b, scene.light ? 0.9 : 0.5))
            shine.addColorStop(1, Qt.rgba(light.r, light.g, light.b, 0))
            context.fillStyle = shine
            context.globalAlpha = 1
            context.beginPath()
            context.arc(0, 0, 1, 0, 2 * Math.PI)
            context.fill()
            context.restore()
            if (jelly.flash > 0.02 && jelly.accentFlash) {
                context.globalAlpha = jelly.flash
                context.strokeStyle = scene.accent
                context.lineWidth = 2 * z
                context.stroke()
            }
        }
    }
}
