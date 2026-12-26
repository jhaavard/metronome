// One thing on the count's tape (CountTape.qml), a number or a click's
// dot, placed by where it is on the tape, and playing one of the tape's
// games: knocked by a bouncing ball, or popping like popcorn.
// Each piece moves on its own, so a number's dots are not carried with it.

import QtQuick

Item {
    // The tape it is on, and where on it, in beats since Start (a click's
    // dot is between beats).
    required property CountTape tape
    required property real along
    // What it is: a click's dot or a beat's number, and whether that beat
    // is silent or accented; how wide it is drawn, about its middle; and
    // where the ball touches it, right of its middle.
    property bool dot: false
    property bool silent: false
    property bool accented: false
    property real breadth: 0
    property real contact: 0
    // Beats from the middle.
    readonly property real ahead: along - tape.position

    // The tape's games (CountTape.act). Seconds since it passed the middle.
    readonly property string act: tape.act
    readonly property real since: ahead < 0 ? -ahead * tape.scene.beatMs / 1000 : 0
    // Bounce: knocked down as the ball lands on it, on its click, harder
    // from the higher hop onto an accented beat and softer onto a dot, it
    // springs back up a little past where it was, and settles; struck off
    // its middle, it tips that way too. Its shape and size stay as they are.
    readonly property real knock: act === "bounce" && !silent && ahead <= 0
                                  ? Math.exp(-since * 11) * Math.sin(since * 2 * Math.PI * 6)
                                    * (dot ? 0.45 : accented ? 1.35 : 1) : 0
    // Popcorn: in the pan, swelling in the heat as it comes to the
    // middle, and popping up on its click, turning, to fall
    // away behind; an accented beat pops highest, and a silent one stays
    // in the pan.
    readonly property real heat: act === "popcorn" && ahead > 0 ? Math.max(0, 1 - ahead / 1.5) : 0
    readonly property bool popped: act === "popcorn" && ahead < 0 && !silent
    readonly property real popHeight: tape.room * (accented ? 0.95 : 0.7) * (dot ? 0.5 : 1)
    readonly property real poppedY: popped ? -Math.sqrt(2 * tape.gravity * popHeight) * since + tape.gravity * since * since / 2 : 0

    x: tape.nowX + ahead * tape.spacing
       + (popped ? (tape.chance(along, 11) - 0.5) * tape.spacing * 1.5 * since : 0)
    y: tape.middleY + poppedY
       + knock * tape.slot * 0.07
    rotation: (popped ? (tape.chance(along, 12) - 0.5) * 720 * since : 0)
              + knock * Math.max(-1, Math.min(1, contact / Math.max(1, breadth / 2))) * 9
    scale: (1 + 0.12 * heat) * (popped ? 1.15 : 1)
    // Fading in and out at the window's edges, and as it falls away.
    opacity: tape.inside(along)
             * (popped && poppedY > 0 ? Math.max(0, 1 - poppedY / (tape.band * 0.6)) : 1)
    visible: opacity > 0
}
