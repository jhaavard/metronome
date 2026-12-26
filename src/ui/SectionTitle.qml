import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Tempo

// A heading, in the theme's second colour, apart from the values under it
// and from the accent, which marks what is live or chosen.
Label {
    color: theme.heading
    font.pixelSize: Style.textS
    font.capitalization: Font.AllUppercase
    font.letterSpacing: 1.2
}
