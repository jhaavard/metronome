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

import QtQuick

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
