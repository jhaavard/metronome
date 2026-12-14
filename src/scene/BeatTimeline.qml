// The timeline the moving views follow, in beats, steered onto the clicks
// rather than run on a timer. On each click it sets off for the next beat,
// at the pace that arrives when that beat is due; so the views land on
// their clicks however the tempo changes or a frame is late. Far behind
// (the first click, or after a stall) it starts the beat afresh from
// where it is.
//
// A view keeps one, moves it on each frame with advance(), and does its
// own part of a click in onClicked; it calls reset() when it stops, once
// it has read where it was.

import QtQuick

Item {
    id: timeline
    visible: false

    // The view's scene, for the beat.
    property var scene
    property int beats: scene.beatsPerBar
    // Where it is, the beat it is heading for, and how fast it gets there,
    // in beats a millisecond.
    property real position: 0
    property int target: 0
    property real rate: 0
    // How far, in beats, it may run on past the beat it is heading for
    // while that beat's click is late: none stops it there, as views
    // that land on the beat want; a tape that only rolls keeps rolling,
    // and the next beat takes up the difference.
    property real overshoot: 0
    // The beat the bar was on at the last click (from 0), and at the one
    // before; and where it rests.
    property int restSide: -1
    property int side: restSide
    property int lastSide: restSide

    // A click has been taken, and the timeline set off for the next beat;
    // afresh when it started this beat from where it is.
    signal clicked(int count, bool afresh)

    function advance(ms) {
        position = Math.min(target + overshoot, position + rate * ms)
    }
    function reset() {
        side = restSide
        lastSide = restSide
        position = 0
        target = 0
        rate = 0
    }

    Connections {
        target: timeline.scene
        function onBeatStarted(count) {
            timeline.lastSide = timeline.side
            timeline.side = (timeline.scene.beat - 1) % Math.max(1, timeline.beats)
            const afresh = count <= 1 || timeline.target - timeline.position > 0.5
            if (afresh)
                timeline.position = timeline.target
            timeline.target = timeline.target + 1
            timeline.rate = (timeline.target - timeline.position) / timeline.scene.beatMs
            timeline.clicked(count, afresh)
        }
    }
}
