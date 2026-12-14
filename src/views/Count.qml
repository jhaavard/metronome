// Count: the bar counted out on a tape that runs from right to left past
// a playhead, a thin line down the middle of the band. Each beat's number
// crosses the line just as its click sounds, growing large and bright as
// it comes up to it and fading back as it moves on, so the next few beats
// are always in sight on the right. When a beat has several clicks, a
// small dot for each click after the first follows its number on the
// tape, lighting as it crosses the line in turn. The numbers are drawn
// in outline, and each fills with white as its click sounds, the fill
// fading as it moves on. However many beats and
// clicks, they keep their spacing and the tape simply runs faster. An
// accented beat's number is in the accent colour, and a silent beat's is
// only faintly there. At rest, the tape waits with 1 on the line.
//
// The tape follows the same steered timeline as the Polygon, so each
// number meets the line on its click however the tempo changes.

import QtQuick
import QtQuick.Shapes
import Tempo

Item {
    id: counter
    // Its name, as V shows it.
    readonly property string title: qsTr("Count")
    // Everything this view knows of the app (Scene.qml).
    required property Scene scene
    readonly property real zoom: scene.zoom
    readonly property int beats: Math.max(1, scene.beatsPerBar)
    readonly property int clicks: Math.max(1, scene.subdivision)
    readonly property real band: Math.max(0, scene.bandBottom - scene.bandTop)
    readonly property real middleY: scene.bandTop + band / 2
    // Where the playhead is, and how big the numbers are; the tape gives
    // each beat room for its number and its clicks' dots.
    readonly property real playheadX: width / 2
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
    // How near something on the tape is to the playhead, from 1 on the
    // line to 0 a little way off; and how far in from the window's edges,
    // where the tape fades out.
    function nearness(along) {
        return Math.max(0, 1 - Math.abs(along - position) * spacing / (slot * 0.6))
    }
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

    // The playhead.
    Rectangle {
        x: Math.round(counter.playheadX - width / 2)
        y: counter.scene.bandTop
        width: Math.max(1, Math.round(1.5 * counter.zoom))
        height: counter.band
        color: counter.scene.tint(0.35)
    }

    // The tape: enough beats to cross the window, each placed by where it
    // is on the timeline.
    Repeater {
        model: Math.ceil(counter.width / counter.spacing) + 3
        Item {
            id: place
            required property int index
            // Where it is on the tape, in beats since Start.
            readonly property int along: Math.floor(counter.position) - Math.ceil(counter.playheadX / counter.spacing) - 1 + index
            readonly property int beat: counter.beatAt(along)
            readonly property bool silent: counter.marked(counter.scene.silentBeats, beat)
            readonly property bool accented: counter.marked(counter.scene.accents, beat)
            readonly property real near: counter.nearness(along)
            x: counter.playheadX + (along - counter.position) * counter.spacing
            y: counter.middleY
            opacity: counter.inside(along)
            visible: opacity > 0

            // The number, outlined only; as its click sounds it fills,
            // white, and the fill fades as it moves on. A silent beat
            // makes no sound, and does not fill.
            Item {
                id: numeral
                readonly property color ink: place.accented && !place.silent && counter.scene.playing ? counter.scene.accent : counter.scene.foreground
                readonly property real fill: !counter.scene.playing || place.silent || counter.position < place.along ? 0
                                             : Math.pow(Math.max(0, 1 - (counter.position - place.along) / 0.7), 2)
                // White, which is lost on a light theme's background; there
                // the text colour fills it.
                readonly property color fillColour: counter.scene.light ? counter.scene.foreground : "white"
                opacity: place.silent ? 0.35 : 0.6 + 0.4 * place.near
                scale: 0.87 + 0.13 * place.near
                // Both the outline and the fill are drawn from the glyphs'
                // own outline, so they line up; centred by its bounds.
                Shape {
                    id: glyphs
                    x: -boundingRect.x - boundingRect.width / 2
                    y: -boundingRect.y - boundingRect.height / 2
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: "transparent"
                        fillColor: Qt.rgba(numeral.fillColour.r, numeral.fillColour.g, numeral.fillColour.b, numeral.fill)
                        PathText { text: place.beat; font: digits.font }
                    }
                    ShapePath {
                        strokeColor: numeral.ink
                        strokeWidth: Math.max(1.5, 2 * counter.zoom)
                        fillColor: "transparent"
                        PathText { text: place.beat; font: digits.font }
                    }
                }
            }
            // The clicks after the beat's first, along the tape behind it.
            Repeater {
                model: counter.clicks - 1
                Rectangle {
                    required property int index
                    readonly property real at: (index + 1) / counter.clicks
                    readonly property real near: counter.nearness(place.along + at)
                    x: at * counter.spacing - width / 2
                    y: -height / 2
                    width: Math.max(3 * counter.zoom, counter.slot * 0.09)
                    height: width
                    radius: width / 2
                    color: counter.scene.foreground
                    opacity: 0.3 + 0.7 * near
                    scale: 1 + 0.5 * near
                }
            }
        }
    }
}
