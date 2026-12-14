import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Tempo

// A value in the settings line: click it, or scroll over it.
Label {
    id: setting
    signal activated
    signal stepped(int steps, bool big)
    // Dimmer, for a setting that is off.
    property bool quiet: false
    color: theme.foreground
    opacity: settingArea.containsMouse ? Style.inkHigh : quiet ? Style.inkLow : Style.inkMid
    font.pixelSize: Style.textM
    WheelArea {
        id: settingArea
        anchors.fill: parent
        anchors.margins: -4
        acceptedButtons: Qt.LeftButton
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: setting.activated()
        onStepped: (steps, big) => setting.stepped(steps, big)
    }
}
