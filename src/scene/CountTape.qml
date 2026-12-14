// The count's tape, for the Count and Jumble views: the bar's numbers on
// a tape that runs from right to left through the middle of the band. Each
// beat's number reaches the middle just as its click sounds, growing a
// little and brighter as it comes up to it, so the next few beats are
// always in sight on the right. When a beat has several clicks, a small
// dot for each click after the first follows its number on the tape,
// lighting as it passes the middle in turn. However many beats and clicks,
// they keep their spacing and the tape simply runs faster. An accented
// beat's number is filled in the accent colour, another beat's in the
// text colour, and a silent beat's is only an outline; each that sounds
// flashes white as it passes. At rest, the tape waits with 1 in the middle.
//
// Messy, the numbers and dots come in jumbled, each tilted, sized and
// nudged off the line its own way; they straighten up in the last beats
// before the middle, each in its own manner (some smoothly, some too soon,
// some shaking, some sleepily at the last moment, some fussing back and
// forth), pass it in order, and once played float off to the left, each
// on a smooth curve of its own, fading away.
//
// Woven, the numbers and dots ride three wavy strands that cross over and
// under each other like a braid, each piece on the strand after the one
// before it. The strands close in as the pieces come to the middle, meet
// in a line there, and weave apart again in the same way after it.
//
// The tape follows the same steered timeline as the Polygon, so each
// number reaches the middle on its click however the tempo changes.

import QtQuick
import QtQuick.Shapes

Item {
    id: counter
    // The view's scene; and whether the numbers come in jumbled, line up
    // for the bar ahead, and fall away into the distance once played.
    required property Scene scene
    property bool messy: false
    // Or whether the numbers and dots come in on three strands woven
    // round each other, meeting in a line at the middle and weaving
    // apart again after it.
    property bool woven: false
    // Or a game the pieces play, each its own view: "bounce" (a ball
    // bouncing from piece to piece, landing on each as its click sounds),
    // "dominoes" (each tipping over on its click), "wave" (each jumping up
    // as it reaches the middle, like a stadium wave), "popcorn" (each
    // popping up out of a pan on its click) or "train" (the numbers on
    // carriages, accented beats on locomotives puffing smoke).
    property string act: ""
    readonly property real zoom: scene.zoom
    readonly property int beats: Math.max(1, scene.beatsPerBar)
    readonly property int clicks: Math.max(1, scene.subdivision)
    readonly property real band: Math.max(0, scene.bandBottom - scene.bandTop)
    readonly property real middleY: scene.bandTop + band / 2
    // Where the beat now is, the middle, and how big the numbers are; the tape gives
    // each beat room for its number and its clicks' dots.
    // The games need room above the tape to jump into, which the tempo
    // takes in the middle: there the beat is off to the left, clear of
    // it, with the open window above to play in, up to the corner buttons.
    readonly property bool playful: act !== ""
    readonly property real nowX: playful ? Math.max(width * 0.25, width / 2 - 200 * zoom) : width / 2
    readonly property real room: Math.max(slot, middleY - slot * 0.45 - scene.clearTop - 10 * zoom)
    // In a big window, full screen above all, the numbers grow less than
    // everything else (two thirds as much at the largest), so a longer
    // stretch of the tape fits across.
    readonly property real shrink: 1 / (1 + 0.25 * (zoom - 1))
    readonly property real slot: Math.max(10 * zoom, Math.min(band * 0.85, 90 * zoom) * shrink)
    readonly property real spacing: slot * 1.15 + (clicks - 1) * slot * 0.5

    // The timeline, in beats (BeatTimeline.qml).
    BeatTimeline {
        id: timeline
        scene: counter.scene
        overshoot: 0.25
    }
    property alias position: timeline.position
    // How many beats the tape holds: enough to cross the window.
    readonly property int places: Math.ceil(width / spacing) + 3

    function mod(a, b) { return ((a % b) + b) % b }
    function marked(mask, beat) { return (mask >> (beat - 1)) & 1 }
    // The beat at a place on the tape (in beats since Start), from 1: the
    // last click was on the timeline's side, at the beat before its target.
    function beatAt(k) {
        return mod(timeline.side + k - (timeline.target - 1), beats) + 1
    }
    // How near something on the tape is to the middle, from 1 at the
    // middle to 0 a little way off; and how far in from the window's edges,
    // where the tape fades out.
    function nearness(along) {
        return Math.max(0, 1 - Math.abs(along - position) * spacing / (slot * 0.6))
    }
    // A number from 0 to 1 that looks random, the same each time for the
    // same beat on the tape (counted since Start) and purpose, so a number
    // keeps its quirks from when it shows until it has gone.
    function chance(id, purpose) {
        const v = Math.sin(id * 12.9898 + purpose * 78.233) * 43758.5453
        return v - Math.floor(v)
    }
    // How far a piece has come in, d beats ahead of the middle: from 0
    // jumbled, out beyond, to 1 straight and ready for the last four or
    // five pieces (numbers and dots alike) before the middle. Each
    // straightens up over the two beats before that in its own way
    // (TapePiece.qml).
    readonly property real ready: 4.5 / clicks
    function approach(d) {
        return Math.max(0, Math.min(1, (ready + 2 - d) / 2))
    }
    // How far apart the strands are, d beats from the middle, from 0 at
    // the middle, where they meet in a line, to 1 three beats off and
    // beyond, either side.
    function weaving(d) {
        if (!woven)
            return 0
        const t = Math.min(1, Math.abs(d) / 3)
        return t * t * (3 - 2 * t)
    }
    // Once played, how far a piece has floated off, in beats since it
    // passed the middle.
    function floated(d) { return messy && d < 0 ? -d : 0 }
    // How strongly things fall, for the popcorn, in pixels a second each
    // second, and how long a domino takes to fall, done before the next
    // piece's click.
    readonly property real gravity: 2000 * zoom
    readonly property real toppleTime: Math.min(0.3, 0.6 * scene.beatMs / 1000 / clicks)
    // How big a click's dot is.
    readonly property real dotSize: Math.max(3 * zoom, slot * 0.09)

    // The pieces counted along the tape, a number every so many: whether
    // the ball lands on piece k (every piece but a silent beat's number,
    // which it bounces over), and how high the top of piece k is.
    function isNumber(k) { return mod(k, clicks) === 0 }
    function landsOn(k) {
        return !isNumber(k) || !marked(scene.silentBeats, beatAt(Math.round(k / clicks)))
    }
    function topOf(k) {
        return isNumber(k) ? middleY - slot * 0.42 : middleY - dotSize / 2
    }
    // Where the ball is: between the piece it last landed on and the next
    // it lands on, as far through the hop as the tape is between them,
    // over an arc as high as the gap is long (higher onto an accented
    // beat, lower onto a dot). It stays in the middle; the tape runs
    // under it.
    function ballAt() {
        const p = position * clicks
        let from = Math.floor(p), to = from + 1
        for (let i = 0; i < 2 * clicks && !landsOn(from); ++i)
            --from
        for (let i = 0; i < 2 * clicks && !landsOn(to); ++i)
            ++to
        const f = Math.max(0, Math.min(1, (p - from) / (to - from)))
        let high = room * 0.6 * Math.pow((to - from) / clicks * Math.max(1, clicks / 2), 0.7)
        if (!isNumber(to))
            high *= 0.45
        else if (marked(scene.accents, beatAt(Math.round(to / clicks))))
            high *= 1.45
        high = Math.min(high, room * 0.95)
        return {
            y: topOf(from) + (topOf(to) - topOf(from)) * f - high * 4 * f * (1 - f),
            landing: Math.min(f, 1 - f)
        }
    }

    function inside(along) {
        const x = nowX + (along - position) * spacing
        return Math.max(0, Math.min(1, Math.min(x, width - x) / (width * 0.15)))
    }

    Connections {
        target: counter.scene
        function onPlayingChanged() { timeline.reset() }
    }
    Clock {
        running: counter.scene.playing
        onAdvanced: ms => timeline.advance(ms)
    }

    // The numbers' font: the app's, bold, as big as the slot allows.
    Text {
        id: digits
        visible: false
        font.pixelSize: Math.round(counter.slot * 0.9)
        font.weight: Font.Bold
    }

    // The train's track, under the wheels.
    Rectangle {
        visible: counter.act === "train"
        x: 0
        width: counter.width
        y: Math.round(counter.middleY + counter.slot * 0.62)
        height: Math.max(1, Math.round(1.5 * counter.zoom))
        color: counter.scene.tint(0.5)
    }

    // The tape: enough beats to cross the window, each placed by where it
    // is on the timeline.
    Repeater {
        model: counter.places
        Item {
            id: place
            required property int index
            // Where it is on the tape, in beats since Start. Each place
            // keeps its beat until it leaves on the left and comes round
            // to the right as a new one, so a beat moves on only that one
            // place, not every number on the tape at once.
            readonly property int first: Math.floor(counter.position) - Math.ceil(counter.nowX / counter.spacing) - 1
            readonly property int along: first + counter.mod(index - first, counter.places)
            readonly property int beat: counter.beatAt(along)
            readonly property bool silent: counter.marked(counter.scene.silentBeats, beat)
            readonly property bool accented: counter.marked(counter.scene.accents, beat)
            readonly property real near: counter.nearness(along)
            // The number and its clicks' dots, each moving on its own.
            TapePiece {
                // An accented beat stands out of the faded scene, so a
                // theme's subtle accent still shows.
                parent: place.accented && !place.silent && counter.scene.overlay ? counter.scene.overlay : place
                id: piece
                tape: counter
                along: place.along
                silent: place.silent
                accented: place.accented
                reach: counter.slot * 0.45
                halfWidth: counter.slot * 0.27

                // The train: the number rides in a carriage on two wheels,
                // turning as it rolls; an accented beat's is a locomotive,
                // with a chimney that puffs smoke as its click sounds.
                Item {
                    visible: counter.act === "train"
                    readonly property color ink: counter.scene.tint(0.8)
                    readonly property real line: Math.max(1, 1.5 * counter.zoom)
                    Rectangle {
                        x: -width / 2
                        y: -counter.slot * 0.46
                        width: counter.slot * 0.82
                        height: counter.slot * 0.9
                        radius: Math.min(4 * counter.zoom, counter.slot * 0.08)
                        color: "transparent"
                        border.width: parent.line
                        border.color: parent.ink
                    }
                    Rectangle {
                        visible: place.accented && !place.silent
                        x: counter.slot * 0.16
                        y: -counter.slot * 0.46 - height + parent.line
                        width: counter.slot * 0.16
                        height: counter.slot * 0.24
                        color: "transparent"
                        border.width: parent.line
                        border.color: parent.ink
                    }
                    Repeater {
                        model: 2
                        Rectangle {
                            required property int index
                            readonly property real size: counter.slot * 0.2
                            x: (index === 0 ? -0.22 : 0.22) * counter.slot - size / 2
                            y: counter.slot * 0.62 - size
                            width: size
                            height: size
                            radius: size / 2
                            color: counter.scene.background
                            border.width: Math.max(1, 1.5 * counter.zoom)
                            border.color: counter.scene.tint(0.8)
                            // A spoke, turning as the wheel rolls along.
                            Rectangle {
                                anchors.centerIn: parent
                                width: 1.2 * counter.zoom
                                height: parent.size * 0.8
                                color: counter.scene.tint(0.8)
                                rotation: piece.ahead * counter.spacing / (parent.size / 2) * 180 / Math.PI
                            }
                        }
                    }
                    // Smoke: a few puffs from the chimney once its click has
                    // sounded, rising, growing and thinning out, left behind
                    // the moving train.
                    Repeater {
                        model: place.accented && !place.silent ? 4 : 0
                        Rectangle {
                            required property int index
                            readonly property real age: piece.since - index * 0.12
                            visible: age > 0 && age < 1.2
                            readonly property real size: counter.slot * 0.14 * (1 + 3 * Math.max(0, age))
                            x: counter.slot * 0.24 + Math.max(0, age) * counter.spacing * 0.5 - size / 2
                            y: -counter.slot * 0.7 - Math.max(0, age) * counter.room * 0.8 - size / 2
                            width: size
                            height: size
                            radius: size / 2
                            color: counter.scene.tint(1)
                            opacity: 0.5 * Math.max(0, 1 - age / 1.2)
                        }
                    }
                }

                // The number, growing a little and brighter in the middle.
                Item {
                    id: numeral
                    // Accented in the accent colour, and the others in the text
                    // colour; filled, but for a silent beat, which is only an
                    // outline.
                    readonly property color ink: place.accented && !place.silent ? counter.scene.accent : counter.scene.foreground
                    // As its click sounds it flashes white, and the flash fades
                    // as it moves on. On a light theme, white is lost, so the
                    // flash is left to its growing brighter.
                    readonly property real flash: !counter.scene.playing || place.silent || counter.scene.light || counter.position < place.along ? 0
                                                  : Math.pow(Math.max(0, 1 - (counter.position - place.along) / 0.7), 2)
                    opacity: place.silent ? 0.35 : place.accented ? 1 : 0.6 + 0.4 * place.near
                    scale: 0.87 + 0.13 * place.near
                    // Both the outline and the fill are drawn from the glyphs'
                    // own outline, so they line up; centred by its bounds.
                    Shape {
                        id: glyphs
                        x: -boundingRect.x - boundingRect.width / 2
                        y: -boundingRect.y - boundingRect.height / 2
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeColor: place.silent ? numeral.ink : "transparent"
                            strokeWidth: Math.max(1.5, 2 * counter.zoom)
                            fillColor: place.silent ? "transparent" : Qt.tint(numeral.ink, Qt.rgba(1, 1, 1, numeral.flash))
                            PathText { text: place.beat; font: digits.font }
                        }
                    }
                }
            }
            // The clicks after the beat's first, along the tape behind it.
            Repeater {
                model: counter.clicks - 1
                TapePiece {
                    id: tick
                    required property int index
                    readonly property real near: counter.nearness(along)
                    tape: counter
                    along: place.along + (index + 1) / counter.clicks
                    dot: true
                    reach: counter.dotSize / 2
                    halfWidth: counter.dotSize / 2
                    Rectangle {
                        width: counter.dotSize
                        height: width
                        x: -width / 2
                        y: -height / 2
                        radius: width / 2
                        color: counter.scene.foreground
                        opacity: 0.3 + 0.7 * tick.near
                        scale: 1 + 0.5 * tick.near
                    }
                }
            }
        }
    }

    // The ball, bouncing in the middle as the tape runs under it, over
    // the faded scene so it is always clear; squashed a little as it lands.
    Rectangle {
        id: ball
        parent: counter.scene.overlay ? counter.scene.overlay : counter
        visible: counter.act === "bounce"
        readonly property var at: visible ? counter.ballAt() : ({ y: 0, landing: 1 })
        readonly property real squash: Math.max(0, 1 - at.landing / 0.08)
        width: Math.max(7 * counter.zoom, counter.slot * 0.26)
        height: width
        radius: width / 2
        x: counter.nowX - width / 2
        y: at.y - height
        color: counter.scene.foreground
        transform: Scale {
            origin.x: ball.width / 2
            origin.y: ball.height
            xScale: 1 + 0.25 * ball.squash
            yScale: 1 - 0.3 * ball.squash
        }
    }
}
