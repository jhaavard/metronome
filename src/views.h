#pragma once

#include <QString>
#include <QStringList>

// The ways of drawing the beats. Each is one QML file in src/views, found
// when the app starts, and named by its file: views/Drops.qml is "Drops".
// Adding a view is adding a file; nothing else lists them.
//
// A view is an Item that fills the window, with a `required property Scene
// scene` that the app sets: everything it needs about the beat, where to
// draw and the theme's colours. It imports Tempo for Scene and the helpers
// its kind of view may want: BeatTimeline, Clock and WaterLine.
namespace Views {

// The views, by name, in the order V goes through them: alphabetical.
QStringList names();
// The view to show when none is chosen, or the chosen one has gone.
QString fallback();
// Makes the types a view uses known to QML, as the Tempo module.
void registerTypes();

} // namespace Views
