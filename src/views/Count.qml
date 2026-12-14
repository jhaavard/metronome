// Count: the bar counted out on a tape running through the middle, each
// number reaching it as its click sounds (CountTape.qml).

import QtQuick
import Tempo

Item {
    id: count
    // Its name, as V shows it.
    readonly property string title: qsTr("Count")
    // The tape wants room to run: the window widens while it is shown.
    readonly property bool wide: true
    // Everything this view knows of the app (Scene.qml).
    required property Scene scene
    CountTape {
        anchors.fill: parent
        scene: count.scene
    }
}
