// The design's few values, for every part of the window: how big things
// are drawn, the text sizes, and the strengths of ink. Everything grows
// with the window, so a large or full-screen window reads from across a
// room; text grows more slowly. The window keeps its size here.

pragma Singleton
import QtQuick

QtObject {
    property real windowWidth: 350
    property real windowHeight: 440

    readonly property real zoom: Math.max(1, Math.min(3, Math.min(windowWidth / 350, windowHeight / 440)))
    readonly property real textZoom: 1 + (zoom - 1) * 0.6
    readonly property real textL: 13 * textZoom
    readonly property real textM: 11 * textZoom
    readonly property real textS: 10 * textZoom
    readonly property real inkHigh: 0.95
    readonly property real inkMid: 0.65
    readonly property real inkLow: 0.4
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
