// Weave: the count's tape, braided. The numbers and dots ride three wavy
// strands that cross over and under each other; as they come to the
// middle the strands close in and meet in a line, each number reaching it
// as its click sounds, and after it they weave apart again in the same
// way (CountTape.qml).

import QtQuick
import Tempo

Item {
    id: weave
    // Its name, as V shows it.
    readonly property string title: qsTr("Weave")
    // The tape wants room to run: the window widens while it is shown.
    readonly property bool wide: true
    // Everything this view knows of the app (Scene.qml).
    required property Scene scene
    CountTape {
        anchors.fill: parent
        scene: weave.scene
        woven: true
    }
}
