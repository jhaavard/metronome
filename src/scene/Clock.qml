// Ticks once a frame with the real time since the last one, in ms, so
// motion keeps to the clock the clicks keep to, however often frames
// come.

import QtQuick

FrameAnimation {
    signal advanced(real ms)
    // The render loop's own time between frames, steadier than reading the
    // wall clock from script, which lands a few ms either way.
    onTriggered: advanced(Math.min(100, frameTime * 1000))
}
