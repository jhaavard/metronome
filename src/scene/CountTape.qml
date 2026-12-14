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
    readonly property real zoom: scene.zoom
    readonly property int beats: Math.max(1, scene.beatsPerBar)
    readonly property int clicks: Math.max(1, scene.subdivision)
    readonly property real band: Math.max(0, scene.bandBottom - scene.bandTop)
    readonly property real middleY: scene.bandTop + band / 2
    // Where the beat now is, the middle, and how big the numbers are; the tape gives
    // each beat room for its number and its clicks' dots.
    readonly property real nowX: width / 2
    readonly property real slot: Math.max(10 * zoom, Math.min(band * 0.85, 90 * zoom))
    readonly property real spacing: slot * 1.15 + (clicks - 1) * slot * 0.5

    // The timeline, in beats (BeatTimeline.qml).
    BeatTimeline {
        id: timeline
        scene: counter.scene
    }
    property alias position: timeline.position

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
    function inside(along) {
        const off = Math.abs(along - position) * spacing
        return Math.max(0, Math.min(1, (width / 2 - off) / (width * 0.2)))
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
        model: Math.ceil(counter.width / counter.spacing) + 3
        Item {
            id: place
            required property int index
            // Where it is on the tape, in beats since Start.
            readonly property int along: Math.floor(counter.position) - Math.ceil(counter.nowX / counter.spacing) - 1 + index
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
                    Rectangle {
                        width: Math.max(3 * counter.zoom, counter.slot * 0.09)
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
}
