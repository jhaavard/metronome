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
// The water line is the slice through a patch of surface, simulated in
// C++ (waterline.cpp): each landing sends out rings of ripples that
// weaken as they spread and run through each other's, as on real water.
//
// The drops follow the same steered timeline as the Polygon.

import QtQuick
import Tempo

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
