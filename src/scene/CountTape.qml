// The count's tape, for the Count and Jumble views: the bar's numbers on
// a tape that runs from right to left past a playhead, a thin line down
// the middle of the band. Each beat's number crosses the line just as its
// click sounds, growing a little and brighter as it comes up to it, so the
// next few beats are always in sight on the right. When a beat has several
// clicks, a small dot for each click after the first follows its number
// on the tape, lighting as it crosses the line in turn. However many beats
// and clicks, they keep their spacing and the tape simply runs faster. An
// accented beat's number is filled in the accent colour, another beat's in
// the text colour, and a silent beat's is only an outline; each that
// sounds flashes white as it crosses the line. At rest, the tape waits
// with 1 on the line.
//
// Messy, the numbers come in jumbled, each tilted, sized and nudged off
// the line its own way; they straighten up in the last beats before the
// line, cross it in order, and once played go over the playhead as over
// the edge of a cliff, falling and tumbling away into nothing.
//
// The tape follows the same steered timeline as the Polygon, so each
// number meets the line on its click however the tempo changes.

import QtQuick
import QtQuick.Shapes

Item {
    id: counter
    // The view's scene; and whether the numbers come in jumbled, line up
    // for the bar ahead, and fall away into the distance once played.
    required property Scene scene
    property bool messy: false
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
    // A number from 0 to 1 that looks random, the same each time for the
    // same beat on the tape (counted since Start) and purpose, so a number
    // keeps its quirks from when it shows until it has gone.
    function chance(id, purpose) {
        const v = Math.sin(id * 12.9898 + purpose * 78.233) * 43758.5453
        return v - Math.floor(v)
    }
    // How tidy a number is, d beats ahead of the playhead: jumbled three
    // beats ahead and beyond, and straightening up as it comes in, to be
    // in line a beat before it crosses.
    function tidiness(d) {
        if (!messy)
            return 1
        const t = Math.max(0, Math.min(1, (3 - d) / 2))
        return t * t * (3 - 2 * t)
    }
    // The playhead is the edge of a cliff: a played number goes over it,
    // keeping its pace across, and falls, faster and faster, tumbling,
    // fading into nothing on the way down. How long it has been falling,
    // in seconds, and how far it has dropped.
    readonly property real gravity: 2000 * zoom
    function falling(d) { return messy && d < 0 ? -d * scene.beatMs / 1000 : 0 }
    function dropped(d) { const t = falling(d); return gravity * t * t / 2 }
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
            // Beats from the playhead, and how tidy and how far away that
            // leaves it.
            readonly property real ahead: along - counter.position
            readonly property real tidy: counter.tidiness(ahead)
            readonly property real mess: 1 - tidy
            readonly property real drop: counter.dropped(ahead)
            x: counter.playheadX + ahead * counter.spacing
               + mess * (counter.chance(along, 3) - 0.5) * 0.9 * counter.spacing
            y: counter.middleY + mess * (counter.chance(along, 4) - 0.5) * 0.9 * counter.band + drop
            // Tumbling as it falls, one way or the other, some faster.
            rotation: mess * (counter.chance(along, 1) - 0.5) * 120
                      + (counter.chance(along, 5) < 0.5 ? -1 : 1) * (200 + 300 * counter.chance(along, 6)) * counter.falling(ahead)
            scale: 1 + mess * (counter.chance(along, 2) - 0.45)
            // Fading into nothing as it falls, gone by the bottom of the
            // window.
            opacity: counter.inside(along) * Math.max(0, 1 - drop / Math.max(1, counter.height - counter.middleY))
            visible: opacity > 0

            // The number, outlined only; as its click sounds it fills,
            // white, and the fill fades as it moves on. A silent beat
            // makes no sound, and does not fill.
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
                        strokeColor: place.silent ? numeral.ink : "transparent"
                        strokeWidth: Math.max(1.5, 2 * counter.zoom)
                        fillColor: place.silent ? "transparent" : Qt.tint(numeral.ink, Qt.rgba(1, 1, 1, numeral.flash))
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
