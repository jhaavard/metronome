import QtQuick
import QtQuick.Controls
import Tempo

// A small line icon at the top of the window that opens something, with
// its key in a tooltip; clicking it does the same as the key.
Item {
    id: button
    // The drawing, on a 22 × 22 grid, in the text colour; what it opens,
    // and its key.
    property var draw
    property string label
    property string key
    signal activated
    implicitWidth: 22 * Style.textZoom
    implicitHeight: implicitWidth
    Icon {
        anchors.fill: parent
        unit: 22
        opacity: area.containsMouse ? Style.inkHigh : Style.inkMid
        draw: context => {
            context.strokeStyle = theme.foreground
            context.fillStyle = theme.foreground
            context.lineWidth = 1.1
            context.lineJoin = "round"
            context.lineCap = "round"
            button.draw(context)
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        anchors.margins: -6
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: button.activated()
    }
    ToolTip.visible: area.containsMouse
    ToolTip.delay: 500
    ToolTip.text: qsTr("%1 (%2)").arg(button.label).arg(button.key)
}
