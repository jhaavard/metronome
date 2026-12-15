import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Tempo

// A row of small dots, one per beat: where the bar is, and which beats
// are accented. Every dot reads against the background in any theme; the
// beat now is drawn full and a little bigger, so it stands out even where
// a theme leaves little room between dim and full.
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
            readonly property bool lit: backend.playing && backend.beat === dot.index + 1
            Rectangle {
                anchors.centerIn: parent
                scale: dot.lit ? 1.3 : 1
                width: (dot.accented ? 9 : 6) * Style.zoom
                height: width
                radius: width / 2
                // A silent beat is an empty ring.
                color: dot.silent ? "transparent" : dot.accented ? theme.accent : theme.foreground
                border.width: dot.silent ? 1 : 0
                border.color: theme.foreground
                opacity: Math.min(1, (dot.lit ? 1 : dot.accented && !dot.silent ? Style.accentDot : Style.inkDot)
                                     + (dotArea.containsMouse ? 0.2 : 0))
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
