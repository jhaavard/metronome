// Count: the bar counted out on a tape running past a playhead, each
// number crossing the line as its click sounds (CountTape.qml).

import QtQuick
import Tempo

Item {
    id: count
    // Its name, as V shows it.
    readonly property string title: qsTr("Count")
    // Everything this view knows of the app (Scene.qml).
    required property Scene scene
    CountTape {
        anchors.fill: parent
        scene: count.scene
    }
}
