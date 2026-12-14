// One thing on the count's tape (CountTape.qml), a number or a click's
// dot, placed by where it is on the tape: in line, or, messy, jumbled
// its own way as it comes in, and falling off the playhead once played.
// Each piece moves on its own, so a number's dots are not carried with it.

import QtQuick

Item {
    // The tape it is on, and where on it, in beats since Start (a click's
    // dot is between beats).
    required property CountTape tape
    required property real along
    // Beats from the playhead, and how messy and how far fallen that
    // leaves it.
    readonly property real ahead: along - tape.position
    readonly property real mess: 1 - tape.tidiness(ahead)
    readonly property real drop: tape.dropped(ahead)
    x: tape.playheadX + ahead * tape.spacing
       + mess * (tape.chance(along, 3) - 0.5) * 0.9 * tape.spacing
    y: tape.middleY + mess * (tape.chance(along, 4) - 0.5) * 0.9 * tape.band + drop
    // Tumbling as it falls, one way or the other, some faster.
    rotation: mess * (tape.chance(along, 1) - 0.5) * 120
              + (tape.chance(along, 5) < 0.5 ? -1 : 1) * (200 + 300 * tape.chance(along, 6)) * tape.falling(ahead)
    scale: 1 + mess * (tape.chance(along, 2) - 0.45)
    // Fading into nothing as it falls, gone by the bottom of the window.
    opacity: tape.inside(along) * Math.max(0, 1 - drop / Math.max(1, tape.height - tape.middleY))
    visible: opacity > 0
}
