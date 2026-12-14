import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Tempo


Rectangle {
    property alias text: keyLabel.text
    implicitWidth: Math.max(implicitHeight, keyLabel.implicitWidth + 12)
    implicitHeight: 22 * Style.textZoom
    radius: 5
    color: Style.tint(0.035)
    border.color: Style.tint(0.2)
    Label {
        id: keyLabel
        anchors.centerIn: parent
        color: theme.foreground
        opacity: Style.inkHigh
        font.family: "monospace"
        font.pixelSize: Style.textS
        font.bold: true
    }
}
