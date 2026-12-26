import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Tempo

// Scrolling over a value changes it: a notch (or a touchpad's worth of
// small moves) is one step, with Shift a bigger one. The pointer, which
// would cover a small value, hides from the first step until the mouse
// is moved.
MouseArea {
    signal stepped(int steps, bool big)
    property real pending: 0
    // The pointer to show when it is not scrolling; and whether it is, with
    // where the pointer was then, in the window, as the area itself may move
    // or grow with its value.
    property int pointer: Qt.ArrowCursor
    property bool scrolling: false
    property point scrolledAt
    cursorShape: scrolling ? Qt.BlankCursor : pointer
    onPositionChanged: {
        // A finger on the wheel nudges the mouse a little.
        const at = mapToItem(null, mouseX, mouseY)
        if (scrolling && Math.hypot(at.x - scrolledAt.x, at.y - scrolledAt.y) > 4)
            scrolling = false
    }
    onExited: scrolling = false
    acceptedButtons: Qt.NoButton
    onWheel: wheel => {
        // Some desktops turn Shift+scroll sideways.
        pending += wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x
        const steps = pending > 0 ? Math.floor(pending / 120) : Math.ceil(pending / 120)
        if (steps !== 0) {
            pending -= steps * 120
            // Only where moving the mouse is noticed, to bring it back.
            if (hoverEnabled && !scrolling) {
                scrolledAt = mapToItem(null, wheel.x, wheel.y)
                scrolling = true
            }
            stepped(steps, (wheel.modifiers & Qt.ShiftModifier) !== 0)
        }
    }
}
