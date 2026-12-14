// One thing on the count's tape (CountTape.qml), a number or a click's
// dot, placed by where it is on the tape: in line, or, messy, jumbled
// its own way as it comes in and floating off on a curve once played, or
// woven round the others on a strand of a braid.
// Each piece moves on its own, so a number's dots are not carried with it.

import QtQuick

Item {
    // The tape it is on, and where on it, in beats since Start (a click's
    // dot is between beats).
    required property CountTape tape
    required property real along
    // Beats from the middle, how far it has come in, and how far it has
    // floated off once played.
    readonly property real ahead: along - tape.position
    readonly property real approach: tape.messy ? tape.approach(ahead) : 1
    readonly property real gone: tape.floated(ahead)

    // Each straightens up in its own manner, kept from when it shows: as
    // in a crowd getting ready for something, most smoothly, some too
    // soon, some sleepily at the last moment, a few fussing back and
    // forth until it is just right, and now and then one shaking. All are
    // in line well before the middle, so the beat reads. The way it is going is
    // its time here, so all of it moves with the tape.
    readonly property real manner: tape.chance(along, 9)
    readonly property real phase: tape.chance(along, 10) * 2 * Math.PI
    readonly property real tidy: {
        const t = approach
        const smooth = x => x * x * (3 - 2 * x)
        if (t >= 1)
            return 1
        if (manner < 0.45)                                  // smoothly
            return smooth(t)
        if (manner < 0.65) {                                // too soon, overshooting
            const u = Math.min(1, t * 2.4), c = 2.2
            return 1 + (c + 1) * Math.pow(u - 1, 3) + c * Math.pow(u - 1, 2)
        }
        if (manner < 0.82)                                  // sleepily, at the last moment
            return smooth(Math.max(0, (t - 0.6) / 0.4))
        if (manner < 0.88)                                  // shaking all the way
            return smooth(t)
        // Fussing: nearly there, back again, nearly, and then just right.
        return Math.max(0, Math.min(1, smooth(t) + 0.45 * Math.sin(t * Math.PI * 4 + phase) * (1 - t)))
    }
    readonly property real mess: 1 - tidy
    // What its manner adds on the way in, gone once it is in line: a slow
    // sleepy sway, a tremble, or fidgeting.
    readonly property real unsettled: 1 - approach
    readonly property real swayed: manner >= 0.65 && manner < 0.82 ? Math.sin(ahead * 2.2 + phase) * 14 * mess : 0
    readonly property real trembled: manner >= 0.82 && manner < 0.88 ? Math.sin(ahead * 47 + phase) * unsettled : 0
    readonly property real fidgeted: manner >= 0.88 ? Math.sin(ahead * 13 + phase) * unsettled : 0
    // Woven: each piece on one of three strands, in turn, every strand a
    // wave across the window a third of a turn from the next, so they
    // cross over and under each other; the one going under is a little
    // smaller and dimmer. The waves are fixed across the window, and the
    // pieces run along them; they flatten into a line at the middle.
    readonly property real spread: tape.weaving(ahead)
    readonly property int strand: ((Math.round(along * tape.clicks) % 3) + 3) % 3
    // A wave nine pieces long, so each strand's curve shows through the
    // pieces on it, a piece in every three.
    readonly property real wave: 2 * Math.PI * ahead * tape.clicks / 9 + strand * 2 * Math.PI / 3
    readonly property real over: Math.cos(wave)
    // Floating off, it keeps going left, a little faster or slower, and
    // bends smoothly up or down, each its own way, turning slowly.
    readonly property real drift: gone * gone
    x: tape.nowX + ahead * tape.spacing
       + mess * (tape.chance(along, 3) - 0.5) * 0.9 * tape.spacing
       + trembled * 2.5 * tape.zoom
       - drift * (tape.chance(along, 7) - 0.3) * 0.5 * tape.spacing
    y: tape.middleY + mess * (tape.chance(along, 4) - 0.5) * 0.9 * tape.band
       + Math.abs(swayed) * 0.3 * tape.zoom
       + Math.cos(ahead * 41 + phase) * trembled * 2 * tape.zoom
       + drift * (tape.chance(along, 8) - 0.5) * 0.9 * tape.band
       + spread * Math.sin(wave) * 0.42 * tape.band
    rotation: mess * (tape.chance(along, 1) - 0.5) * 120
              + swayed + trembled * 6 + fidgeted * 14
              + gone * (tape.chance(along, 5) - 0.5) * 70
    scale: (1 + mess * (tape.chance(along, 2) - 0.45)) * (1 - 0.12 * Math.min(2, gone))
           * (1 + 0.16 * spread * over)
    // Fading away as it floats, gone two beats on.
    opacity: tape.inside(along) * Math.max(0, 1 - gone / 2) * (1 - 0.35 * spread * (1 - over) / 2)
    visible: opacity > 0
}
