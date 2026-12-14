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
    // Laid out as in the small window, 350 × 440, in every window: in a
    // wide or full screen one the panel keeps that shape, grown only as
    // its text grows, in the middle.
    readonly property real boxWidth: Math.min(width, 350 * Style.textZoom)
    readonly property real boxHeight: Math.min(height, 440 * Style.textZoom)
    leftPadding: (width - boxWidth) / 2 + 24
    rightPadding: (width - boxWidth) / 2 + 24
    topPadding: (height - boxHeight) / 2 + 22
    bottomPadding: (height - boxHeight) / 2 + 24
    // Open and close at once, without Material's fade and scale.
    enter: Transition {}
    exit: Transition {}
    // The window's own background shows through, glass or not.
    Overlay.modal: Item {}
    background: Item {}
}
