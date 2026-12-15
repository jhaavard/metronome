// Bounce: the count's tape with a ball bouncing on it, as in a sing-along.
// The ball stays in the middle and the tape runs under it; it lands on
// the ink of each number and dot just as its click sounds, knocking it
// down to spring back (tipping it, struck off its middle), bounces
// higher onto an accented beat and lower onto a dot, and sails over a
// silent beat without landing (CountTape.qml).

import QtQuick
import Tempo

Item {
    id: bounce
    // Its name, as V shows it.
    readonly property string title: qsTr("Bounce")
    // The tape wants room to run: the window widens while it is shown.
    readonly property bool wide: true
    // Everything this view knows of the app (Scene.qml).
    required property Scene scene
    CountTape {
        anchors.fill: parent
        scene: bounce.scene
        act: "bounce"
    }
}
