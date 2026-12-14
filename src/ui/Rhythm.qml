import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Tempo

// A beat divided into notes, drawn as they are written: a quarter note;
// eighths on one beam; sixteenths on two; and a tuplet's number over its
// beam (an eighth-note triplet, a sixteenth-note quintuplet or sextuplet).
Icon {
    id: rhythm
    property int notes: 1
    property real size: 20
    // Drawn on a grid 24 units tall, a note every 9 units.
    readonly property real k: size / 24
    width: (7.6 + (notes - 1) * 9) * k
    height: size
    onNotesChanged: requestPaint()
    draw: context => {
        const n = rhythm.notes
        const beams = n === 1 ? 0 : n === 2 || n === 3 ? 1 : 2
        const tuplet = n === 3 || n === 5 || n === 6 ? n : 0
        const stemTop = 8
        const headY = 20.4
        const headX = i => 3.4 + i * 9
        const stemX = i => headX(i) + 2.7
        context.scale(rhythm.k, rhythm.k)
        context.fillStyle = theme.foreground
        context.strokeStyle = theme.foreground
        for (let i = 0; i < n; ++i) {
            // An oval head, tilted as printed.
            context.save()
            context.translate(headX(i), headY)
            context.rotate(-0.35)
            context.scale(1, 0.7)
            context.beginPath()
            context.arc(0, 0, 3.2, 0, 2 * Math.PI)
            context.fill()
            context.restore()
            context.lineWidth = 1.1
            context.beginPath()
            context.moveTo(stemX(i), headY - 0.6)
            context.lineTo(stemX(i), stemTop)
            context.stroke()
        }
        for (let b = 0; b < beams; ++b)
            context.fillRect(stemX(0) - 0.55, stemTop + b * 3.4, stemX(n - 1) - stemX(0) + 1.1, 2.2)
        if (tuplet) {
            context.font = "bold 7px sans-serif"
            context.textAlign = "center"
            context.fillText(String(tuplet), (stemX(0) + stemX(n - 1)) / 2, 6)
        }
    }
}
