// Train: the count's tape as a little train rolling along a track. Each
// number rides in a carriage on turning wheels, with the dots as the
// couplings between; an accented beat's carriage is a locomotive, whose
// chimney puffs smoke as its click sounds (CountTape.qml).

import QtQuick
import Tempo

Item {
    id: train
    // Its name, as V shows it.
    readonly property string title: qsTr("Train")
    // The tape wants room to run: the window widens while it is shown.
    readonly property bool wide: true
    // Everything this view knows of the app (Scene.qml).
    required property Scene scene
    CountTape {
        anchors.fill: parent
        scene: train.scene
        act: "train"
    }
}
