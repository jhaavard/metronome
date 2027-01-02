// Presets: a list of up to nine, each shown by what it holds, and under it a
// row that adds the settings now. Click one to load it; its cross
// deletes it, and Ctrl and its number replaces it with the settings now.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Tempo

Panel {
    id: presetPopup
    // Asks the window to load a preset, as 1–9 do.
    signal loadSlot(int slot)

    // Replaces a preset with the settings now, or adds them past the last;
    // but not twice.
    function save(slot) {
        said = ""
        acted = true
        if (slot >= backend.presetCount) {
            for (let i = 0; i < backend.presetCount; ++i) {
                if (backend.presetIsCurrent(i)) {
                    said = qsTr("Already saved as preset %1").arg(i + 1)
                    return
                }
            }
            if (backend.presetCount >= backend.maxPresets) {
                said = qsTr("The list is full")
                return
            }
        }
        const adds = slot >= backend.presetCount
        backend.savePreset(slot)
        if (adds)
            presetList.positionViewAtEnd()
    }
    function remove(slot) {
        said = ""
        acted = true
        backend.deletePreset(slot)
    }

    function presetIsSaved(slot) {
        backend.presetRevision // qmllint disable confusing-expression-statement
        return backend.preset(slot).saved === true
    }
    function presetBpmLabel(slot) {
        backend.presetRevision // qmllint disable confusing-expression-statement
        const saved = backend.preset(slot)
        if (!saved.saved)
            return ""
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
    // What came of saving, when the list does not show it.
    property string said
    // Just saved or deleted: the note is about that, and not what the rows
    // have moved under the pointer, until it moves.
    property bool acted: false
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    onClosed: {
        hoverNote = ""
        said = ""
        acted = false
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        LayoutMirroring.enabled: Style.rightToLeft
        LayoutMirroring.childrenInherit: true

        HoverHandler {
            property point last
            onPointChanged: {
                const position = point.scenePosition
                if (position.x !== last.x || position.y !== last.y) {
                    last = position
                    presetPopup.acted = false
                    presetPopup.said = ""
                }
            }
        }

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
            model: backend.presetCount
            boundsBehavior: Flickable.StopAtBounds
            ScrollIndicator.vertical: ScrollIndicator {}

            // Adds the settings now; gone when the list is full.
            footer: Item {
                objectName: "addPreset"
                width: ListView.view.width
                height: visible ? 42 * Style.textZoom : 0
                visible: backend.presetCount < backend.maxPresets
                Accessible.role: Accessible.Button
                Accessible.name: addLabel.text
                Rectangle {
                    anchors.fill: parent
                    anchors.bottomMargin: 2
                    radius: 6
                    color: addArea.containsMouse ? Style.tint(0.04) : "transparent"
                }
                RowLayout {
                    anchors.fill: parent
                    anchors.bottomMargin: 2
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 12
                    opacity: addArea.containsMouse ? Style.inkHigh : Style.inkMid
                    Label {
                        text: "+"
                        color: theme.foreground
                        font.family: "monospace"
                        font.pixelSize: Style.textM
                        font.bold: true
                    }
                    Label {
                        id: addLabel
                        Layout.fillWidth: true
                        text: qsTr("Save as preset")
                        color: theme.foreground
                        font.pixelSize: Style.textM
                        elide: Text.ElideRight
                    }
                    Label {
                        text: "Ctrl+S"
                        color: theme.foreground
                        font.pixelSize: Style.textS
                    }
                }
                MouseArea {
                    id: addArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: presetPopup.save(backend.presetCount)
                }
            }

            delegate: Item {
                id: slot
                required property int index
                readonly property bool current: {
                    backend.configRevision // qmllint disable confusing-expression-statement
                    backend.presetRevision // qmllint disable confusing-expression-statement
                    return backend.presetIsCurrent(index)
                }
                width: ListView.view.width
                height: 42 * Style.textZoom
                HoverHandler { id: rowHover }
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Load preset %1").arg(index + 1)

                Rectangle {
                    anchors.fill: parent
                    anchors.bottomMargin: 2
                    radius: 6
                    color: slot.current ? Style.tint(0.07)
                         : slotArea.containsMouse ? Style.tint(0.04)
                         : "transparent"
                }

                MouseArea {
                    id: slotArea
                    anchors.fill: parent
                    hoverEnabled: true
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
                        opacity: slot.current ? Style.inkHigh : Style.inkMid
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
                            opacity: Style.inkHigh
                            font.pixelSize: Style.textL
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }

                        Label {
                            Layout.fillWidth: true
                            text: presetPopup.presetDetailLabel(slot.index)
                            color: theme.foreground
                            opacity: Style.inkMid
                            font.pixelSize: Style.textS
                            elide: Text.ElideRight
                        }
                    }

                    PresetAction {
                        objectName: "deletePreset"
                        visible: rowHover.hovered
                        note: qsTr("Delete preset %1").arg(slot.index + 1)
                        onClicked: presetPopup.remove(slot.index)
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
                }
            }
        }

        Note {
            Layout.topMargin: 8
            objectName: "presetNote"
            readonly property string hint: presetPopup.said || (presetPopup.acted ? "" : presetPopup.hoverNote)
            readonly property bool undo: hint === "" && backend.undoSlot >= 0
            text: hint
                  || (!undo ? qsTr("1–9 loads a preset, Ctrl+1–9 replaces it")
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
