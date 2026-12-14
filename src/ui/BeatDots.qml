import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Tempo

// A row of small dots, one per beat: where the bar is, and which beats
// are accented.
Row {
    id: dots
    spacing: 3 * Style.zoom
    Repeater {
        model: backend.beatsPerBar
        delegate: Item {
            id: dot
            required property int index
            readonly property bool accented: (backend.accents >> index) & 1
            readonly property bool silent: (backend.silentBeats >> index) & 1
            width: 12 * Style.zoom
            height: width
            Rectangle {
                anchors.centerIn: parent
                width: (dot.accented ? 9 : 6) * Style.zoom
                height: width
                radius: width / 2
                // A silent beat is an empty ring.
                color: dot.silent ? "transparent" : dot.accented ? theme.accent : theme.foreground
                border.width: dot.silent ? 1 : 0
                border.color: theme.foreground
                // The beat now is bright and a little bigger; an accented
                // beat is always bright, so a theme's subtle accent shows,
                // and grows to show the beat passing it.
                readonly property bool now: backend.playing && backend.beat === dot.index + 1
                opacity: (now || dot.accented && !dot.silent ? 0.95 : 0.3)
                         + (dotArea.containsMouse ? 0.2 : 0)
                scale: now ? 1.3 : 1
                Behavior on scale { NumberAnimation { duration: 80 } }
            }
            // Click a beat to accent it, silence it, or set it back.
            MouseArea {
                id: dotArea
                anchors.fill: parent
                anchors.margins: -2
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: backend.cycleBeat(dot.index)
            }
        }
    }
}
