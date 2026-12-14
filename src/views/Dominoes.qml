// Dominoes: the count's tape stood on end. Each number and dot tips over
// to the left on its click, faster and faster, and lies flat as it slides
// away; an accented one lands with a thud (CountTape.qml).

import QtQuick
import Tempo

Item {
    id: dominoes
    // Its name, as V shows it.
    readonly property string title: qsTr("Dominoes")
    // The tape wants room to run: the window widens while it is shown.
    readonly property bool wide: true
    // Everything this view knows of the app (Scene.qml).
    required property Scene scene
    CountTape {
        anchors.fill: parent
        scene: dominoes.scene
        act: "dominoes"
    }
}
