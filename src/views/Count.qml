// Count: the bar counted out, as a player counts it in their head. Every
// beat's number stands in a row across the band, and the one sounding now
// grows large and bright with a small pop as its click sounds, while the
// rest wait small and dim. When a beat has several clicks, a small dot
// for each click after the first sits between its number and the next,
// and lights in turn, so two clicks a beat read "1 · 2 · 3 · 4 ·". An
// accented beat's number is in the accent colour, and a silent beat's is
// only faintly there. At rest, the count waits on 1.

import QtQuick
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
    // Room across for each number, and for each click dot after it.
    readonly property real dotRoom: 0.45
    readonly property real across: beats * (1 + (clicks - 1) * dotRoom)
    readonly property real slot: Math.max(8 * zoom, Math.min(band * 0.8, 120 * zoom, (width - 60 * zoom) / across))
    // How big the number now is, and the others.
    readonly property real restScale: 0.55

    // The beat being counted, from 1, and the click in it, from 1.
    property int beat: 1
    property int click: 1

    function marked(mask, beat) { return (mask >> (beat - 1)) & 1 }
    function colourOf(beat, now) {
        if (marked(scene.silentBeats, beat))
            return scene.tint(now ? 0.3 : 0.15)
        if (now && scene.playing && marked(scene.accents, beat))
            return scene.accent
        return scene.tint(now ? 1 : 0.45)
    }

    Connections {
        target: counter.scene
        function onBeatStarted() {
            counter.beat = counter.scene.beat
            counter.click = 1
            clickTimer.restart()
        }
        function onPlayingChanged() {
            if (!counter.scene.playing) {
                counter.beat = 1
                counter.click = 1
                clickTimer.stop()
            }
        }
    }
    // The clicks within the beat, timed from its start; each beat starts
    // them again, so they keep to the beat.
    Timer {
        id: clickTimer
        interval: Math.max(1, counter.scene.beatMs / counter.clicks)
        repeat: true
        onTriggered: {
            if (counter.click >= counter.clicks)
                stop()
            else
                ++counter.click
        }
    }

    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        y: counter.scene.bandTop + (counter.band - height) / 2
        height: counter.slot
        Repeater {
            model: counter.beats
            Row {
                id: place
                required property int index
                readonly property int number: index + 1
                readonly property bool now: number === counter.beat
                height: counter.slot
                Item {
                    width: counter.slot
                    height: counter.slot
                    // The pop as its click sounds: a little past full size
                    // and back, apart from its growing and shrinking.
                    Item {
                        id: bump
                        anchors.fill: parent
                        Text {
                            anchors.centerIn: parent
                            text: place.number
                            color: counter.colourOf(place.number, place.now)
                            font.pixelSize: Math.round(counter.slot * 0.95)
                            font.weight: Font.Bold
                            scale: place.now ? 1 : counter.restScale
                            Behavior on scale {
                                NumberAnimation { duration: Math.min(counter.scene.beatMs * 0.4, 160); easing.type: Easing.OutCubic }
                            }
                            Behavior on color { ColorAnimation { duration: 80 } }
                        }
                    }
                    SequentialAnimation {
                        id: pop
                        NumberAnimation { target: bump; property: "scale"; from: 1; to: 1.15; duration: 40; easing.type: Easing.OutQuad }
                        NumberAnimation { target: bump; property: "scale"; to: 1; duration: Math.min(counter.scene.beatMs * 0.5, 220); easing.type: Easing.OutCubic }
                    }
                    Connections {
                        target: counter.scene
                        function onBeatStarted() {
                            if (place.now)
                                pop.restart()
                        }
                    }
                }
                Repeater {
                    model: counter.clicks - 1
                    Item {
                        id: tick
                        required property int index
                        // Lit while its click is the one sounding.
                        readonly property bool lit: counter.scene.playing && place.now && counter.click === index + 2
                        width: counter.slot * counter.dotRoom
                        height: counter.slot
                        Rectangle {
                            anchors.centerIn: parent
                            width: Math.max(3 * counter.zoom, counter.slot * 0.09)
                            height: width
                            radius: width / 2
                            color: counter.scene.foreground
                            opacity: tick.lit ? 1 : 0.3
                            scale: tick.lit ? 1.4 : 1
                            Behavior on scale { NumberAnimation { duration: 80 } }
                        }
                    }
                }
            }
        }
    }
}
