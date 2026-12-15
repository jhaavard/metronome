// Help: every key and what it does, in groups.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Tempo

Panel {
    id: help
    objectName: "help"
    // A titled list of keys and what they do.
    component KeyGroup: ColumnLayout {
        id: group
        property string title
        property var keys
        // Its widest key; the keys take keyWidth, by default that, so
        // groups shown together can share one.
        property real widestKey: 0
        property real keyWidth: widestKey
        spacing: 0
        SectionTitle {
            text: group.title
            Layout.bottomMargin: 6
        }
        Repeater {
            model: group.keys
            delegate: RowLayout {
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredHeight: 20 * Style.textZoom
                spacing: 12
                Label {
                    Layout.preferredWidth: group.keyWidth
                    onImplicitWidthChanged: group.widestKey = Math.max(group.widestKey, implicitWidth)
                    text: modelData[0]
                    color: theme.foreground
                    opacity: Style.inkHigh
                    font.family: "monospace"
                    font.pixelSize: Style.textM
                    font.bold: true
                }
                Label {
                    Layout.fillWidth: true
                    text: modelData[1]
                    color: theme.foreground
                    opacity: Style.inkMid
                    font.pixelSize: Style.textM
                    elide: Text.ElideRight
                }
            }
        }
    }

    // One key column for every group, so their descriptions line up.
    readonly property real keyWidth: Math.max(playbackKeys.widestKey, windowKeys.widestKey, tempoKeys.widestKey)

    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        LayoutMirroring.enabled: Style.rightToLeft
        LayoutMirroring.childrenInherit: true

        RowLayout {
            Layout.fillWidth: true
            spacing: 16

            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                spacing: 14

                KeyGroup {
                    id: playbackKeys
                    Layout.fillWidth: true
                    keyWidth: help.keyWidth
                    title: qsTr("Playback")
                    keys: [
                        ["Space", qsTr("Play / stop")],
                        ["Enter", qsTr("Tap tempo")],
                        ["D", qsTr("Subdivision")],
                        ["- =", qsTr("Volume")],
                        ["M", qsTr("Mute")],
                        ["C", qsTr("Timer")]
                    ]
                }

                KeyGroup {
                    id: windowKeys
                    Layout.fillWidth: true
                    keyWidth: help.keyWidth
                    title: qsTr("Window")
                    keys: [
                        ["P", qsTr("Presets")],
                        ["S", qsTr("Settings")],
                        ["V", qsTr("Beat view")],
                        ["G", qsTr("Glass")],
                        ["F", qsTr("Full screen")],
                        ["Ctrl←→", qsTr("Visual sync")],
                        ["Q", qsTr("Quit")]
                    ]
                }
            }

            KeyGroup {
                id: tempoKeys
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                keyWidth: help.keyWidth
                title: qsTr("Tempo")
                keys: [
                    ["↑ ↓", qsTr("Start tempo")],
                    ["Pg↑↓", qsTr("End tempo")],
                    ["← →", qsTr("Beats per bar")],
                    ["R", qsTr("Mode")],
                    ["T", qsTr("Bars / time")],
                    [", .", qsTr("Ramp length")],
                    ["[ ]", qsTr("Step size")],
                    ["E", qsTr("Ramp end")],
                    ["⇧M", qsTr("Gap bars")]
                ]
            }
        }

        Item { Layout.fillHeight: true }

        Note {
            text: qsTr("Shift for bigger steps. Click the tempo to tap, a beat to accent or silence it. Scroll a value to change it.")
        }
    }
}
