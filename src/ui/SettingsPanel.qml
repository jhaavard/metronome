// Settings: what is otherwise set only by keys. The beat view, picked from
// all of them; the visual sync for the audio output playing now, kept for
// each output; and the glass.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Tempo

Panel {
    id: settingsPanel
    objectName: "settingsPanel"

    // A word to click, bright when it is the one chosen.
    component Choice: Label {
        id: choice
        property bool chosen: false
        signal picked
        color: theme.foreground
        opacity: chosen ? Style.inkHigh : choiceArea.containsMouse ? Style.inkMid + 0.15 : Style.inkMid
        font.pixelSize: Style.textM
        font.weight: chosen ? Font.DemiBold : Font.Normal
        elide: Text.ElideRight
        MouseArea {
            id: choiceArea
            anchors.fill: parent
            anchors.margins: -3
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: choice.picked()
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        LayoutMirroring.enabled: Style.rightToLeft
        LayoutMirroring.childrenInherit: true

        SectionTitle {
            text: qsTr("Beat view")
            Layout.bottomMargin: 6
        }
        GridLayout {
            Layout.fillWidth: true
            columns: Math.max(2, Math.floor(settingsPanel.availableWidth / (110 * Style.textZoom)))
            columnSpacing: 12
            rowSpacing: 4 * Style.textZoom
            Repeater {
                model: backend.views
                Choice {
                    required property string modelData
                    objectName: "view" + modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    text: modelData
                    chosen: backend.view === modelData
                    onPicked: backend.setView(modelData)
                }
            }
        }

        SectionTitle {
            text: qsTr("Visual sync")
            Layout.topMargin: 18
            Layout.bottomMargin: 6
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Label {
                Layout.fillWidth: true
                text: backend.outputName || qsTr("No audio output")
                color: theme.foreground
                opacity: Style.inkMid
                font.pixelSize: Style.textM
                elide: Text.ElideRight
            }
            Choice {
                objectName: "syncEarlier"
                text: "−"
                font.bold: true
                onPicked: backend.nudgeVisualOffset(-5)
            }
            Label {
                Layout.minimumWidth: 52 * Style.textZoom
                horizontalAlignment: Text.AlignHCenter
                text: backend.visualOffset === 0 ? qsTr("in time")
                      : qsTr("%1 ms").arg((backend.visualOffset > 0 ? "+" : "") + backend.visualOffset)
                color: theme.foreground
                opacity: Style.inkHigh
                font.pixelSize: Style.textM
            }
            Choice {
                objectName: "syncLater"
                text: "+"
                font.bold: true
                onPicked: backend.nudgeVisualOffset(5)
            }
        }
        Note {
            Layout.topMargin: 4
            text: qsTr("Move the beats on screen until they land with the clicks. Each output keeps its own: a Bluetooth speaker lags more than a screen's.")
        }

        SectionTitle {
            text: qsTr("Glass")
            Layout.topMargin: 18
            Layout.bottomMargin: 6
        }
        RowLayout {
            spacing: 14
            Choice {
                objectName: "glassOff"
                text: qsTr("Off")
                chosen: !backend.glass
                onPicked: if (backend.glass) backend.toggleGlass()
            }
            Choice {
                objectName: "glassOn"
                text: qsTr("On")
                chosen: backend.glass
                onPicked: if (!backend.glass) backend.toggleGlass()
            }
        }

        Item { Layout.fillHeight: true }

        Note {
            text: qsTr("S opens settings, P presets and H help.")
        }
    }
}
