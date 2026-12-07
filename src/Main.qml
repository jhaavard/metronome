import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 720
    height: 640
    minimumWidth: 520
    minimumHeight: 480
    visible: true
    title: "Tempo"
    color: theme.background

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property string modeLabel: {
        switch (backend.rampMode) {
        case 1: return qsTr("Continuous")
        case 2: return qsTr("Step")
        default: return qsTr("Off")
        }
    }
    readonly property string rampDetail: {
        if (backend.rampMode === 1)
            return qsTr("%1 → %2 over %Ln bars", "", backend.rampBars)
                .arg(backend.startBpm).arg(backend.endBpm)
        if (backend.rampMode === 2)
            return qsTr("%1 → %2, %3 BPM every %Ln bars", "", backend.barsPerStep)
                .arg(backend.startBpm).arg(backend.endBpm).arg(backend.stepBpm)
        return qsTr("%1 BPM · %Ln beats per bar", "", backend.beatsPerBar)
            .arg(backend.startBpm)
    }

    Shortcut { sequence: "?"; onActivated: help.opened ? help.close() : help.open() }
    Shortcut { sequence: "Q"; onActivated: Qt.quit() }
    Shortcut { sequence: "Space"; onActivated: backend.togglePlay() }
    Shortcut { sequence: "R"; onActivated: backend.cycleRampMode() }
    Shortcut { sequence: "Up"; onActivated: backend.nudgeStartBpm(1) }
    Shortcut { sequence: "Down"; onActivated: backend.nudgeStartBpm(-1) }
    Shortcut { sequence: "Shift+Up"; onActivated: backend.nudgeStartBpm(5) }
    Shortcut { sequence: "Shift+Down"; onActivated: backend.nudgeStartBpm(-5) }
    Shortcut { sequence: "["; onActivated: backend.nudgeEndBpm(-1) }
    Shortcut { sequence: "]"; onActivated: backend.nudgeEndBpm(1) }
    Shortcut { sequence: "Shift+["; onActivated: backend.nudgeEndBpm(-5) }
    Shortcut { sequence: "Shift+]"; onActivated: backend.nudgeEndBpm(5) }
    Shortcut { sequence: "Left"; onActivated: backend.nudgeBeatsPerBar(-1) }
    Shortcut { sequence: "Right"; onActivated: backend.nudgeBeatsPerBar(1) }
    Shortcut {
        sequence: ","
        onActivated: {
            if (backend.rampMode === 2)
                backend.nudgeStepBpm(-1)
            else
                backend.nudgeRampBars(-1)
        }
    }
    Shortcut {
        sequence: "."
        onActivated: {
            if (backend.rampMode === 2)
                backend.nudgeStepBpm(1)
            else
                backend.nudgeRampBars(1)
        }
    }
    Shortcut { sequence: "Shift+,"; onActivated: backend.nudgeBarsPerStep(-1) }
    Shortcut { sequence: "Shift+."; onActivated: backend.nudgeBarsPerStep(1) }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 40
            spacing: 28

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                ColumnLayout {
                    anchors.centerIn: parent
                    width: parent.width
                    spacing: 20

                    Label {
                        objectName: "bpm"
                        Layout.alignment: Qt.AlignHCenter
                        text: Math.round(backend.bpm).toLocaleString(Qt.locale(), "f", 0)
                        font.pixelSize: 96
                        font.weight: Font.Bold
                        color: theme.foreground
                    }

                    Label {
                        Layout.alignment: Qt.AlignHCenter
                        text: qsTr("BPM")
                        font.pixelSize: 14
                        opacity: 0.55
                    }

                    Row {
                        id: beats
                        objectName: "beats"
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 14

                        Repeater {
                            model: backend.beatsPerBar
                            delegate: Rectangle {
                                required property int index
                                width: 18
                                height: 18
                                radius: Math.min(9, theme.radius > 0 ? theme.radius : 9)
                                color: index === 0 ? theme.accent : theme.foreground
                                opacity: {
                                    if (!backend.playing)
                                        return index === 0 ? 0.85 : 0.25
                                    return backend.beat === index + 1 ? 1.0 : 0.22
                                }

                                Behavior on opacity { NumberAnimation { duration: 80 } }

                                scale: backend.playing && backend.beat === index + 1
                                       ? 1.25 + (backend.pulse % 2) * 0.01
                                       : 1.0
                                Behavior on scale { NumberAnimation { duration: 70 } }
                            }
                        }
                    }

                    Label {
                        objectName: "status"
                        Layout.alignment: Qt.AlignHCenter
                        text: backend.playing
                              ? qsTr("Bar %1 · Beat %2").arg(backend.bar).arg(backend.beat)
                              : qsTr("Stopped")
                        font.pixelSize: 15
                        opacity: 0.7
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 10

                Label {
                    objectName: "mode"
                    Layout.fillWidth: true
                    text: qsTr("Ramp: %1").arg(win.modeLabel)
                    font.pixelSize: 18
                    font.weight: Font.DemiBold
                    horizontalAlignment: Text.AlignHCenter
                }

                Label {
                    objectName: "rampDetail"
                    Layout.fillWidth: true
                    text: win.rampDetail
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                    opacity: 0.65
                    font.pixelSize: 14
                }
            }

            Button {
                id: playButton
                objectName: "playButton"
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: 180
                text: backend.playing ? qsTr("Stop") : qsTr("Start")
                highlighted: true
                Material.roundedScale: theme.radius
                focusPolicy: Qt.NoFocus
                onClicked: backend.togglePlay()
                contentItem: Label {
                    text: playButton.text
                    font: playButton.font
                    color: theme.accentForeground
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }
    }

    Popup {
        id: help
        objectName: "help"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        padding: 24
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection
            radius: theme.radius
        }

        ColumnLayout {
            spacing: 8
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Repeater {
                model: [
                    { keys: "Space", action: qsTr("Start or stop") },
                    { keys: "R", action: qsTr("Cycle ramp mode") },
                    { keys: "↑ ↓", action: qsTr("Change start tempo") },
                    { keys: "[ ]", action: qsTr("Change end tempo") },
                    { keys: ", .", action: qsTr("Change ramp length or step size") },
                    { keys: "← →", action: qsTr("Change beats per bar") },
                    { keys: "?", action: qsTr("Show or hide the shortcuts") },
                    { keys: "Q", action: qsTr("Quit") }
                ]
                delegate: RowLayout {
                    required property var modelData
                    spacing: 24

                    Label {
                        Layout.preferredWidth: 72
                        text: modelData.keys
                        color: theme.accent
                        font.bold: true
                    }
                    Label { text: modelData.action }
                }
            }
        }
    }
}
