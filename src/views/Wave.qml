// Wave: the count's tape as a stadium crowd. Each number jumps up and
// stretches as it reaches the middle on its click, its neighbours a little
// before and after it, so a wave rolls through the bar; accented beats jump
// highest, silent ones hardly at all (CountTape.qml).

import QtQuick
import Tempo

Item {
    id: wave
    // Its name, as V shows it.
    readonly property string title: qsTr("Wave")
    // The tape wants room to run: the window widens while it is shown.
    readonly property bool wide: true
    // Everything this view knows of the app (Scene.qml).
    required property Scene scene
    CountTape {
        anchors.fill: parent
        scene: wave.scene
        act: "wave"
    }
}
