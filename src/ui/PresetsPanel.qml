// Presets: nine slots, each shown by what it holds; click one to load it,
// and save the settings now to any with its button.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Tempo

Panel {
    id: presetPopup
    // Asks the window to load or save a slot, as 1–9 and Ctrl+1–9 do.
    signal loadSlot(int slot)
    signal saveSlot(int slot)

    function presetIsSaved(slot) {
        backend.presetRevision // qmllint disable confusing-expression-statement
        return backend.preset(slot).saved === true
    }
    function presetBpmLabel(slot) {
        backend.presetRevision // qmllint disable confusing-expression-statement
        const saved = backend.preset(slot)
        if (!saved.saved)
            return qsTr("Empty")
        if (Number(saved.rampMode) === 0)
            return qsTr("%1 BPM").arg(saved.startBpm)
        return qsTr("%1 → %2 BPM").arg(saved.startBpm).arg(saved.endBpm)
    }
    function presetDetailLabel(slot) {
        backend.presetRevision // qmllint disable confusing-expression-statement
        const saved = backend.preset(slot)
        if (!saved.saved)
            return ""
        // Stored values come back as text.
        const mode = Number(saved.rampMode)
        const byTime = String(saved.rampByTime) === "true"
        if (mode === 1)
            return qsTr("Gradual") + " · " + (byTime ? qsTr("over %1").arg(Style.timeLabel(Number(saved.rampSeconds)))
                                                     : qsTr("over %Ln bars", "", Number(saved.rampBars)))
        if (mode === 2) {
            // As the ramp says it: how far each step goes, and how often.
            const step = (Number(saved.endBpm) >= Number(saved.startBpm) ? "+" : "−") + Number(saved.stepBpm)
            return qsTr("Stepwise") + " · " + (byTime ? qsTr("%1 BPM every %2").arg(step).arg(Style.timeLabel(Number(saved.stepSeconds)))
                                                      : qsTr("%1 BPM every %Ln bars", "", Number(saved.barsPerStep)).arg(step))
        }
        return qsTr("Constant")
    }

    // A small drawn button in a preset's row; hovering it says what it does
    // in the note at the foot.
    component PresetAction: ToolButton {
        id: action
        property var draw
        property string note
        implicitWidth: 28 * Style.textZoom
        implicitHeight: 28 * Style.textZoom
        topInset: 0
        bottomInset: 0
        padding: 0
        focusPolicy: Qt.NoFocus
        Accessible.name: note
        background: Item {}
        contentItem: Item {
            Icon {
                anchors.centerIn: parent
                width: 16 * Style.textZoom
                height: width
                unit: 18
                opacity: action.hovered ? Style.inkHigh : Style.inkLow
                draw: action.draw
            }
        }
        onHoveredChanged: presetPopup.hoverNote = hovered ? note : ""
    }
    objectName: "presetPopup"
    property string hoverNote
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    onClosed: hoverNote = ""


    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        LayoutMirroring.enabled: Style.rightToLeft
        LayoutMirroring.childrenInherit: true

        SectionTitle {
            text: qsTr("Presets")
            Layout.bottomMargin: 10
        }

        ListView {
            id: presetList
            objectName: "presetList"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: backend.presetSlots
            boundsBehavior: Flickable.StopAtBounds
            ScrollIndicator.vertical: ScrollIndicator {}

            delegate: Item {
                id: slot
                required property int index
                readonly property bool saved: presetPopup.presetIsSaved(index)
                readonly property bool current: {
                    backend.configRevision // qmllint disable confusing-expression-statement
                    backend.presetRevision // qmllint disable confusing-expression-statement
                    return backend.presetIsCurrent(index)
                }
                width: ListView.view.width
                height: 42 * Style.textZoom
                Accessible.role: Accessible.Button
                Accessible.name: saved ? qsTr("Load preset %1").arg(index + 1) : qsTr("Empty")

                Rectangle {
                    anchors.fill: parent
                    anchors.bottomMargin: 2
                    radius: 6
                    color: slot.current ? Style.tint(0.07)
                         : slotArea.containsMouse && slot.saved ? Style.tint(0.04)
                         : "transparent"
                }

                MouseArea {
                    id: slotArea
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: slot.saved
                    cursorShape: Qt.PointingHandCursor
                    onClicked: presetPopup.loadSlot(slot.index)
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.bottomMargin: 2
                    anchors.leftMargin: 10
                    anchors.rightMargin: 2
                    spacing: 12

                    Label {
                        text: slot.index + 1
                        color: theme.foreground
                        opacity: slot.current ? Style.inkHigh : slot.saved ? Style.inkMid : Style.inkLow
                        font.family: "monospace"
                        font.pixelSize: Style.textM
                        font.bold: true
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1

                        Label {
                            Layout.fillWidth: true
                            text: presetPopup.presetBpmLabel(slot.index)
                            color: theme.foreground
                            opacity: slot.saved ? Style.inkHigh : Style.inkLow
                            font.pixelSize: Style.textL
                            font.weight: slot.saved ? Font.DemiBold : Font.Normal
                            elide: Text.ElideRight
                        }

                        Label {
                            Layout.fillWidth: true
                            visible: slot.saved
                            text: presetPopup.presetDetailLabel(slot.index)
                            color: theme.foreground
                            opacity: Style.inkMid
                            font.pixelSize: Style.textS
                            elide: Text.ElideRight
                        }
                    }

                    PresetAction {
                        objectName: "deletePreset"
                        visible: slot.saved && (slotArea.containsMouse || hovered)
                        note: qsTr("Delete preset %1").arg(slot.index + 1)
                        onClicked: {
                            backend.deletePreset(slot.index)
                            presetPopup.hoverNote = ""
                        }
                        // A cross.
                        draw: context => {
                            context.strokeStyle = theme.foreground
                            context.lineWidth = 1.5
                            context.lineCap = "round"
                            context.beginPath()
                            context.moveTo(4.5, 4.5)
                            context.lineTo(13.5, 13.5)
                            context.moveTo(13.5, 4.5)
                            context.lineTo(4.5, 13.5)
                            context.stroke()
                        }
                    }

                    PresetAction {
                        note: qsTr("Save current settings to slot %1").arg(slot.index + 1)
                        onClicked: {
                            presetPopup.saveSlot(slot.index)
                            // For the note that it can be undone.
                            presetPopup.hoverNote = ""
                        }
                        // A floppy disk.
                        draw: context => {
                            context.strokeStyle = theme.foreground
                            context.lineWidth = 1.5
                            context.lineJoin = "round"
                            context.beginPath()
                            context.moveTo(3, 2.5)
                            context.lineTo(12.5, 2.5)
                            context.lineTo(15.5, 5.5)
                            context.lineTo(15.5, 15.5)
                            context.lineTo(2.5, 15.5)
                            context.lineTo(2.5, 2.5)
                            context.closePath()
                            context.stroke()
                            context.beginPath()
                            context.moveTo(6, 2.5)
                            context.lineTo(6, 6.5)
                            context.lineTo(12, 6.5)
                            context.lineTo(12, 2.5)
                            context.stroke()
                            context.strokeRect(5.5, 10.5, 7, 5)
                        }
                    }
                }
            }
        }

        Note {
            Layout.topMargin: 8
            objectName: "presetNote"
            readonly property bool undo: presetPopup.hoverNote === "" && backend.undoSlot >= 0
            text: presetPopup.hoverNote
                  || (!undo ? qsTr("1–9 loads a preset, Ctrl+1–9 saves to it")
                      : backend.undoIsDelete ? qsTr("Deleted preset %1. Undo: Ctrl+Z or click here").arg(backend.undoSlot + 1)
                      : qsTr("Replaced preset %1. Undo: Ctrl+Z or click here").arg(backend.undoSlot + 1))
            MouseArea {
                anchors.fill: parent
                enabled: parent.undo
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: backend.undoPreset()
            }
        }
    }
}
