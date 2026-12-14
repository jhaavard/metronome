// Jumble: the count's tape, but messy. The numbers come in from the right
// jumbled, each tilted, sized and nudged off the line its own way; through
// the bar before the one ahead they straighten up and fall into line,
// cross the playhead in order as their clicks sound, and then shrink and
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
