// Popcorn: the count's tape in a hot pan. The numbers and dots slide in low,
// jiggling and swelling as they come to the middle, and each pops up on its
// click, turning, to fall away behind; accented beats pop highest, and a
// silent beat stays in the pan (CountTape.qml).

import QtQuick
import Tempo

Item {
    id: popcorn
    // Its name, as V shows it.
    readonly property string title: qsTr("Popcorn")
    // The tape wants room to run: the window widens while it is shown.
    readonly property bool wide: true
    // Everything this view knows of the app (Scene.qml).
    required property Scene scene
    CountTape {
        anchors.fill: parent
        scene: popcorn.scene
        act: "popcorn"
    }
}
