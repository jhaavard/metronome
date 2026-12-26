// The design's few values, for every part of the window: how big things
// are drawn, the text sizes, and the strengths of ink. Everything grows
// with the window, so a large or full-screen window reads from across a
// room; text grows more slowly. The window keeps its size here.

pragma Singleton
import QtQuick

QtObject {
    property real windowWidth: 380
    property real windowHeight: 500

    readonly property real zoom: Math.max(1, Math.min(3, Math.min(windowWidth / 380, windowHeight / 500)))
    // How much of the room the design has between its parts there is: all of
    // it from 500 high, and none at 440, where they sit close together.
    readonly property real air: Math.max(0, Math.min(1, (windowHeight / zoom - 440) / 60))
    readonly property real textZoom: 1 + (zoom - 1) * 0.6
    readonly property real textL: 13 * textZoom
    readonly property real textM: 11 * textZoom
    readonly property real textS: 10 * textZoom
    // Each at least what the design asks (0.95, 0.65, 0.4), and more in a
    // theme that needs it to stay legible (Theme): emphasised, ordinary
    // and faint text; and the beat dots, plain and accented, when not lit.
    readonly property real inkHigh: theme.inkHigh
    readonly property real inkMid: theme.inkMid
    readonly property real inkLow: theme.inkLow
    readonly property real inkDot: theme.inkDot
    readonly property real accentDot: theme.accentDot
    // The accent colour means the beat: accented beats and Play, nothing else.

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft // qmllint disable missing-property

    // The text colour, at some strength from 0 to 1.
    function tint(alpha) {
        return Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, alpha)
    }
    // Seconds as m:ss.
    function timeLabel(totalSeconds) {
        const seconds = Math.max(0, totalSeconds)
        return Math.floor(seconds / 60) + ":" + (seconds % 60).toString().padStart(2, "0")
    }
}
