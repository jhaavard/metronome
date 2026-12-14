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

import QtQuick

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
