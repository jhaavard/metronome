import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Tempo

// Scrolling over a value changes it: a notch (or a touchpad's worth of
// small moves) is one step, with Shift a bigger one.
MouseArea {
    signal stepped(int steps, bool big)
    property real pending: 0
    acceptedButtons: Qt.NoButton
    onWheel: wheel => {
        // Some desktops turn Shift+scroll sideways.
        pending += wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x
        const steps = pending > 0 ? Math.floor(pending / 120) : Math.ceil(pending / 120)
        if (steps !== 0) {
            pending -= steps * 120
            stepped(steps, (wheel.modifiers & Qt.ShiftModifier) !== 0)
        }
    }
}
