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
    // Or a game the pieces play, each its own view: "bounce" (a ball
    // bouncing from piece to piece, landing on each as its click sounds)
    // or "popcorn" (each popping up out of a pan on its click).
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
        steady: true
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
    // Once played, how far a piece has floated off, in beats since it
    // passed the middle.
    function floated(d) { return messy && d < 0 ? -d : 0 }
    // How strongly things fall, for the popcorn, in pixels a second each
    // second.
    readonly property real gravity: 2000 * zoom
    // How big a click's dot is.
    readonly property real dotSize: Math.max(3 * zoom, slot * 0.09)

    // The bouncing ball: in the Bounce, the pieces keep their size, so
    // the ball lands on them as they are drawn.
    readonly property bool bouncing: act === "bounce"
    readonly property real ballSize: Math.max(7 * zoom, slot * 0.26)
    // How much wider and how much flatter the ball is, squashed as it lands.
    readonly property real squashWide: 1.25
    readonly property real squashFlat: 0.7
    // Where the ball rests on each beat's number, from the number's own
    // outline (Glyphs): how far above its middle, and how far right of
    // it the ball touches, for beats 1 to 12. The ball lands squashed
    // (as the ball below draws it), so it is its squashed shape that rests.
    readonly property var rests: {
        const found = []
        for (let beat = 1; bouncing && beat <= beats; ++beat)
            found[beat] = Glyphs.ballRest(String(beat), digits.font, ballSize / 2 * squashWide, ballSize / 2 * squashFlat)
        return found
    }
    function restOn(beat) { return rests[beat] || { rise: slot * 0.32, offset: 0 } }

    // The pieces counted along the tape, a number every so many: whether
    // the ball lands on piece k (every piece but a silent beat's number,
    // which it bounces over), and where the ball's bottom is when it does.
    function isNumber(k) { return mod(k, clicks) === 0 }
    function landsOn(k) {
        return !isNumber(k) || !marked(scene.silentBeats, beatAt(Math.round(k / clicks)))
    }
    function topOf(k) {
        return isNumber(k) ? middleY - restOn(beatAt(Math.round(k / clicks))).rise : middleY - dotSize / 2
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
                tape: counter
                along: place.along
                silent: place.silent
                accented: place.accented
                contact: counter.bouncing ? counter.restOn(place.beat).offset : 0
                breadth: counter.slot * 0.6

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
                    scale: counter.bouncing ? 1 : 0.87 + 0.13 * place.near
                    // Both the outline and the fill are drawn from the glyphs'
                    // own outline, so they line up; centred by its bounds.
                    Shape {
                        id: glyphs
                        x: -boundingRect.x - boundingRect.width / 2
                        y: -boundingRect.y - boundingRect.height / 2
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            // A font may draw a glyph from overlapping
                            // strokes: filled even-odd, the overlaps would
                            // show as holes.
                            fillRule: ShapePath.WindingFill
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
                    breadth: counter.dotSize
                    Rectangle {
                        width: counter.dotSize
                        height: width
                        x: -width / 2
                        y: -height / 2
                        radius: width / 2
                        color: counter.scene.foreground
                        opacity: 0.3 + 0.7 * tick.near
                        scale: counter.bouncing ? 1 : 1 + 0.5 * tick.near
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
        width: counter.ballSize
        height: width
        radius: width / 2
        x: counter.nowX - width / 2
        y: at.y - height
        color: counter.scene.foreground
        transform: Scale {
            origin.x: ball.width / 2
            origin.y: ball.height
            xScale: 1 + (counter.squashWide - 1) * ball.squash
            yScale: 1 - (1 - counter.squashFlat) * ball.squash
        }
    }
}
