// One thing on the count's tape (CountTape.qml), a number or a click's
// dot, placed by where it is on the tape: in line, or, messy, jumbled
// its own way as it comes in, and floating off on a curve once played.
// Each piece moves on its own, so a number's dots are not carried with it.

import QtQuick

Item {
    // The tape it is on, and where on it, in beats since Start (a click's
    // dot is between beats).
    required property CountTape tape
    required property real along
    // Beats from the middle, how messy that leaves it, and how far it has
    // floated off once played.
    readonly property real ahead: along - tape.position
    readonly property real mess: 1 - tape.tidiness(ahead)
    readonly property real gone: tape.floated(ahead)
    // Floating off, it keeps going left, a little faster or slower, and
    // bends smoothly up or down, each its own way, turning slowly.
    readonly property real drift: gone * gone
    x: tape.nowX + ahead * tape.spacing
       + mess * (tape.chance(along, 3) - 0.5) * 0.9 * tape.spacing
       - drift * (tape.chance(along, 7) - 0.3) * 0.5 * tape.spacing
    y: tape.middleY + mess * (tape.chance(along, 4) - 0.5) * 0.9 * tape.band
       + drift * (tape.chance(along, 8) - 0.5) * 0.9 * tape.band
    rotation: mess * (tape.chance(along, 1) - 0.5) * 120
              + gone * (tape.chance(along, 5) - 0.5) * 70
    scale: (1 + mess * (tape.chance(along, 2) - 0.45)) * (1 - 0.12 * Math.min(2, gone))
    // Fading away as it floats, gone two beats on.
    opacity: tape.inside(along) * Math.max(0, 1 - gone / 2)
    visible: opacity > 0
}
