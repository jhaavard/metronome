// What a view of the beats is given (see views.h): the beat, where to draw,
// and the theme's colours. The window makes one and sets it on the view;
// a view reads everything it needs from it, and nothing else of the app's.

import QtQuick

Item {
    id: scene
    visible: false

    // The beat. Whether it is playing; the beat now, from 1; the beats in a
    // bar; the clicks in a beat; which beats are accented and which silent,
    // bit i for beat i + 1; and how long the beat that just began lasts.
    readonly property bool playing: backend.playing
    readonly property int beat: backend.beat
    readonly property int beatsPerBar: backend.beatsPerBar
    readonly property int subdivision: Math.max(1, backend.subdivision)
    readonly property int accents: backend.accents
    readonly property int silentBeats: backend.silentBeats
    readonly property int beatMs: Math.max(1, Math.round(60000 / backend.bpm))
    // A beat has begun, as its click sounds: count is the beats since
    // Start, so a view can tell one from the next even when a bar has one.
    signal beatStarted(int count)

    // Where to draw. A view fills the window, and keeps to the band across
    // it between the tempo and the row of beats, unless it is drawn to fill
    // the window; zoom is how much bigger than usual everything is drawn.
    property real bandTop: 0
    property real bandBottom: 0
    property real zoom: 1
    // A view drawn to fill the window keeps above this clear, and as much
    // at the bottom: the corner buttons are there.
    property real clearTop: 0
    // How round the window's corners are, as the desktop draws them (none
    // in full screen), for a view drawn in the window's shape.
    property real cornerRadius: 0
    // The scene is faded well back behind the controls. What must stand
    // out goes here instead, parented to this layer over it, which fills
    // the window as the view does and is not faded back.
    property Item overlay

    // The theme's colours: text, accent and background, and whether the
    // theme is light. colorsChanged() says any of them changed.
    readonly property color foreground: theme.foreground
    readonly property color accent: theme.accent
    readonly property color background: theme.background
    readonly property bool light: theme.light
    signal colorsChanged()
    // The text colour, at some strength from 0 to 1.
    function tint(alpha) {
        return Qt.rgba(foreground.r, foreground.g, foreground.b, alpha)
    }

    property int count: 0
    Connections {
        target: backend
        function onPlayingChanged() { scene.count = 0 }
        function onPulseChanged() { scene.beatStarted(++scene.count) }
    }
    Connections {
        target: theme
        function onChanged() { scene.colorsChanged() }
    }
}
