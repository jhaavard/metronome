#pragma once

#include <QFont>
#include <QHash>
#include <QObject>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// Where a ball comes to rest on a piece of text, from the text's own
// outline, so it lands on the ink rather than on the box round it: the
// Bounce view's ball on its numbers (CountTape.qml).
class Glyphs : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit Glyphs(QObject *parent = nullptr) : QObject(parent) {}

    // A ball dropped straight down onto the text, centred over it, with
    // these half-width and half-height (a ball squashed as it lands is
    // wider than it is tall), with the text centred by its outline's bounds (as a Shape
    // with a PathText draws it there). rise is how far above that centre
    // the bottom of the ball rests; offset is how far right of the centre
    // it touches the outline, so a hit off the middle can tip the text.
    Q_INVOKABLE QVariantMap ballRest(const QString &text, const QFont &font, qreal radiusX, qreal radiusY);

private:
    QHash<QString, QVariantMap> m_cache;
};
