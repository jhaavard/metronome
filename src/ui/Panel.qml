import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Tempo

// Panels: Presets and Help cover the window, each a quiet title over its
// content with one line of notes at the foot.

Popup {
    anchors.centerIn: Overlay.overlay
    width: parent ? parent.width : 0
    height: parent ? parent.height : 0
    modal: true
    focus: true
    padding: 24
    topPadding: 22
    // Open and close at once, without Material's fade and scale.
    enter: Transition {}
    exit: Transition {}
    // The window's own background shows through, glass or not.
    Overlay.modal: Item {}
    background: Item {}
}
