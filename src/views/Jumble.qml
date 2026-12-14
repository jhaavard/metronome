// Jumble: the count's tape, but messy. The numbers come in from the right
// jumbled, each tilted, sized and nudged off the line its own way; in the
// last beats before the playhead they straighten up and fall into line,
// cross it in order as their clicks sound, and then quickly shrink and
// fade as if falling away into the distance (CountTape.qml).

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
