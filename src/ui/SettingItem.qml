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
    // Whether a click does something too, or only scrolling, which the
    // pointer shows.
    property bool clickable: true
    color: theme.foreground
    opacity: settingArea.containsMouse ? Style.inkHigh : quiet ? Style.inkLow : Style.inkMid
    font.pixelSize: Style.textM
    WheelArea {
        id: settingArea
        anchors.fill: parent
        anchors.margins: -4
        acceptedButtons: Qt.LeftButton
        hoverEnabled: true
        pointer: setting.clickable ? Qt.PointingHandCursor : Qt.SizeVerCursor
        onClicked: setting.activated()
        onStepped: (steps, big) => setting.stepped(steps, big)
    }
}
