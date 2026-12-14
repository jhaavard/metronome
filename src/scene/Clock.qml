// Ticks once a frame with the real time since the last one, in ms, so
// motion keeps to the clock the clicks keep to, however often frames
// come.

import QtQuick

FrameAnimation {
    signal advanced(real ms)
    // Frames reach the screen at its own steady pace, however unevenly
    // they are made, so each moves by that pace (the smoothed time between
    // frames), counting whole frames when one is missed; moving by each
    // frame's own measured time, a little more and a little less than the
    // screen shows it for, makes smooth motion judder.
    onTriggered: {
        const pace = smoothFrameTime > 0 ? smoothFrameTime : frameTime
        const frames = Math.max(1, Math.round(frameTime / Math.max(0.001, pace)))
        advanced(Math.min(100, frames * pace * 1000))
    }
}
