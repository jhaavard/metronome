// Ticks once a frame with the real time since the last one, in ms, so
// motion keeps to the clock the clicks keep to, however often frames
// come.

import QtQuick

FrameAnimation {
    property real last: 0
    signal advanced(real ms)
    onRunningChanged: last = 0
    onTriggered: {
        const now = Date.now()
        const ms = last > 0 ? Math.min(100, now - last) : 16
        last = now
        advanced(ms)
    }
}
