import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Tempo

// A drawing that follows the theme. With a unit, draw() works on a
// unit × unit grid, scaled to the icon's size.
Canvas {
    id: icon
    property var draw
    property real unit: 0
    width: 22
    height: 22
    onPaint: {
        const context = getContext("2d")
        context.setTransform(1, 0, 0, 1, 0, 0)
        context.clearRect(0, 0, width, height)
        if (unit > 0)
            context.scale(width / unit, height / unit)
        draw(context)
    }
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    Component.onCompleted: requestPaint()
    Connections {
        target: theme
        function onChanged() { icon.requestPaint() }
    }
}
