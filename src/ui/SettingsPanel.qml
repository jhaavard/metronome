// Settings: what is otherwise set only by keys. The beat view, picked from
// all of them; the audio output; the visual sync for the audio output playing now, kept for
// each output; and the glass.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Tempo

Panel {
    id: settingsPanel
    objectName: "settingsPanel"

    // A word to click, bright when it is the one chosen. Tab reaches it,
    // ringed while it has the keyboard, and Space or Enter picks it.
    component Choice: Label {
        id: choice
        property bool chosen: false
        signal picked
        activeFocusOnTab: true
        Keys.onSpacePressed: picked()
        Keys.onReturnPressed: picked()
        Keys.onEnterPressed: picked()
        Rectangle {
            // Round the word, not the whole cell it may fill.
            x: -6
            y: -4
            width: Math.min(choice.contentWidth, choice.width) + 12
            height: choice.height + 8
            visible: choice.activeFocus
            color: "transparent"
            border.color: theme.accent
            border.width: 1
            radius: Math.min(4, theme.radius)
        }
        color: theme.foreground
        opacity: chosen ? Style.inkHigh : choiceArea.containsMouse ? Math.min(1, Style.inkMid + 0.15) : Style.inkMid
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
            text: qsTr("Audio output")
            Layout.topMargin: 18
            Layout.bottomMargin: 6
        }
        // Scrolls if there are more than fit.
        Flickable {
            id: outputList
            objectName: "outputList"
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: Math.min(contentHeight, 50 * Style.textZoom)
            Layout.preferredHeight: contentHeight
            Layout.maximumHeight: contentHeight
            contentHeight: outputColumn.implicitHeight
            // Room for the ring round a word at the edge.
            clip: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            readonly property bool scrolls: contentHeight > height + 1
            ScrollBar.vertical: ScrollBar {
                id: outputBar
                policy: outputList.scrolls ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                padding: 0
                contentItem: Rectangle {
                    implicitWidth: 3
                    radius: Math.min(1.5, theme.radius)
                    color: theme.foreground
                    opacity: outputBar.pressed || outputBar.hovered ? Style.inkMid : Style.inkLow
                }
                background: Item {}
            }
            // Brings the one Tab has reached into sight.
            function show(item: Item) {
                contentY = Math.max(0, Math.min(contentHeight - height,
                    Math.max(item.y + item.height + 6 - height, Math.min(contentY, item.y - 6))))
            }
            ColumnLayout {
                id: outputColumn
                width: outputList.width - (outputList.scrolls ? 12 : 0)
                spacing: 4 * Style.textZoom
                Choice {
                    objectName: "outputDefault"
                    Layout.fillWidth: true
                    text: qsTr("System default")
                    chosen: backend.chosenOutput === ""
                    onPicked: backend.chooseOutput("")
                    onActiveFocusChanged: if (activeFocus) outputList.show(this)
                }
                Repeater {
                    model: backend.outputs
                    Choice {
                        required property var modelData
                        objectName: "output" + modelData.id
                        Layout.fillWidth: true
                        text: modelData.connected ? modelData.name : qsTr("%1 (not connected)").arg(modelData.name)
                        chosen: backend.chosenOutput === modelData.id
                        onPicked: backend.chooseOutput(modelData.id)
                        onActiveFocusChanged: if (activeFocus) outputList.show(this)
                    }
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
            text: qsTr("The beats follow each output's own delay. If they still look off from the clicks, move them here; each output keeps its own.")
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
            Layout.topMargin: 8
            text: qsTr("Tab moves through the settings, Space or Enter picks. S opens settings, P presets and H help.")
        }
    }
}
