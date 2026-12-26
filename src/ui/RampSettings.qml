import QtQuick
import QtQuick.Controls
import Tempo

// How the ramp runs, in columns under its line, from one end of it to the
// other: a quiet heading over each value. Stepwise: the size of a step,
// how often one comes, what happens at the end, and how much is left;
// Gradual has its length in place of the first two. Scrolling over a value
// changes it, a number and its unit each on its own; a unit and what
// happens at the end also change at a click.
Item {
    id: ramp
    // Stepwise, rather than Gradual; and what is left, a number and unit.
    property bool stepwise: false
    property string remaining
    property string remainingUnit
    // The length was scrolled over; the window knows how far a step goes.
    signal lengthStepped(int steps, bool big)

    implicitHeight: step.height
    // As wide as a space in the values, so all read as set in one piece.
    readonly property real gap: space.advanceWidth
    TextMetrics { id: space; font.family: length.font.family; font.pixelSize: length.font.pixelSize; text: " " }

    // One value, or part of one: what scrolling and clicking it does.
    component Value: Label {
        id: value
        property bool adjustable: true
        property bool clickable: false
        signal activated
        signal stepped(int steps, bool big)
        readonly property bool pointed: area.containsMouse && area.pointed === value
        color: theme.foreground
        opacity: pointed ? 1 : adjustable ? Style.inkHigh : Style.inkMid
        font.pixelSize: Style.textM
        font.features: { "tnum": 1 }
        Rectangle {
            z: -1
            anchors.fill: parent
            anchors.margins: -2 * Style.textZoom
            anchors.leftMargin: -ramp.gap / 2
            anchors.rightMargin: -ramp.gap / 2
            radius: Math.min(4, theme.radius)
            color: Style.tint(0.14)
            visible: value.pointed
        }
    }
    // A heading over its values. Its place is a share of the way across:
    // at 0 flush with the left end, at 1 with the right, else centred.
    component Column: Item {
        id: column
        property string heading
        property real place: 0
        default property alias values: row.data
        width: Math.max(title.width, row.width)
        height: title.height + row.height + 3 * Style.textZoom
        x: place === 0 ? 0 : place === 1 ? ramp.width - width : ramp.width * place - width / 2
        function aligned(item) {
            return place === 0 ? 0 : place === 1 ? width - item.width : (width - item.width) / 2
        }
        SectionTitle {
            id: title
            x: column.aligned(title)
            // Without the letter spacing after its last letter.
            rightPadding: -font.letterSpacing
            text: column.heading
            font.pixelSize: Math.round(8.5 * Style.textZoom)
            font.letterSpacing: 1
        }
        Row {
            id: row
            x: column.aligned(row)
            anchors.bottom: parent.bottom
            spacing: ramp.gap
        }
    }

    Column {
        id: step
        visible: ramp.stepwise
        heading: qsTr("step")
        Value {
            objectName: "rampStep"
            text: qsTr("%1 BPM").arg((backend.endBpm >= backend.startBpm ? "+" : "−") + backend.stepBpm)
            onStepped: (steps, big) => backend.nudgeStepBpm(steps * (big ? 5 : 1))
        }
    }
    Column {
        place: ramp.stepwise ? 0.36 : 0
        heading: ramp.stepwise ? qsTr("every") : qsTr("over")
        Value {
            id: length
            objectName: "rampLength"
            text: ramp.stepwise ? (backend.rampByTime ? backend.stepTimeLabel : backend.barsPerStep)
                                : (backend.rampByTime ? backend.rampTimeLabel : backend.rampBars)
            onStepped: (steps, big) => ramp.lengthStepped(steps, big)
        }
        Value {
            objectName: "rampUnit"
            clickable: true
            text: backend.rampByTime ? qsTr("min") : length.text === "1" ? qsTr("bar") : qsTr("bars")
            onActivated: backend.toggleRampByTime()
            // Up for time and down for bars, so a fast scroll does not flicker.
            onStepped: steps => backend.setRampByTime(steps > 0)
        }
    }
    Column {
        place: ramp.stepwise ? 0.66 : 0.5
        heading: qsTr("then")
        Value {
            objectName: "rampEnding"
            clickable: true
            text: [qsTr("hold"), qsTr("loop"), qsTr("stop")][backend.rampEnd]
            onActivated: backend.cycleRampEnd()
            onStepped: steps => backend.nudgeRampEnd(steps)
        }
    }
    Column {
        place: 1
        heading: qsTr("left")
        Value {
            objectName: "rampRemaining"
            adjustable: false
            text: ramp.remaining + " " + ramp.remainingUnit
        }
    }

    // One area over them all, so that a value keeps the pointer until the
    // mouse moves: as a value changes the ones beside it shift, and the
    // next notch must not land on a neighbour that slid under the pointer.
    WheelArea {
        id: area
        objectName: "rampArea"
        property Item pointed: null
        // The value here, or the nearest in its column within a few pixels.
        function point() {
            const reach = 5 * Style.textZoom
            let nearest = null, closest = reach
            for (const column of ramp.children) {
                if (!column.visible || column.values === undefined)
                    continue
                const at = area.mapToItem(column, mouseX, mouseY)
                if (at.y < -reach || at.y > column.height + reach)
                    continue
                for (const value of column.values) {
                    if (value.adjustable !== true)
                        continue
                    const from = value.mapToItem(area, 0, 0).x
                    const off = Math.max(from - mouseX, mouseX - from - value.width, 0)
                    if (off < closest) {
                        nearest = value
                        closest = off
                    }
                }
            }
            pointed = nearest
        }
        anchors.fill: parent
        anchors.margins: -4
        acceptedButtons: Qt.LeftButton
        hoverEnabled: true
        pointer: !pointed ? Qt.ArrowCursor : pointed.clickable ? Qt.PointingHandCursor : Qt.SizeVerCursor // qmllint disable missing-property
        onEntered: point()
        onPositionChanged: if (!scrolling) point()
        onClicked: if (pointed) pointed.activated() // qmllint disable missing-property
        onStepped: (steps, big) => { if (pointed) pointed.stepped(steps, big) } // qmllint disable missing-property
    }
}
