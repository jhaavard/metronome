import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Tempo

// A key and what it opens, at the top; clicking it does the same.
Item {
    id: hint
    property string key
    property string label
    signal activated
    implicitWidth: hintRow.implicitWidth
    implicitHeight: hintRow.implicitHeight
    RowLayout {
        id: hintRow
        spacing: 5
        Keycap { text: hint.key }
        Label {
            text: hint.label
            color: theme.foreground
            opacity: hintArea.containsMouse ? Style.inkHigh : Style.inkMid
            font.pixelSize: Style.textM
        }
    }
    MouseArea {
        id: hintArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: hint.activated()
    }
}
