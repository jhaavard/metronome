// Jumble: the count's tape, but messy. The numbers and dots come in from
// the right jumbled, each tilted, sized and nudged off the line its own
// way; in the last beats before the middle they straighten up and fall
// into line, pass it in order as their clicks sound, and then float off to
// the left, each on a smooth curve of its own, fading away (CountTape.qml).

import QtQuick
import Tempo

Item {
    id: jumble
    // Its name, as V shows it.
    readonly property string title: qsTr("Jumble")
    // Everything this view knows of the app (Scene.qml).
    required property Scene scene
    CountTape {
        anchors.fill: parent
        scene: jumble.scene
        messy: true
    }
}
