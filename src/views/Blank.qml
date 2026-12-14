// Blank: no scene at all, for when the tempo, the beat dots and the
// controls are all you want to see. It comes first, after the Tunnel.

import QtQuick
import Tempo

Item {
    // Its name, as V shows it.
    readonly property string title: qsTr("Blank")
    // Given like every view's, and not needed.
    required property Scene scene
}
