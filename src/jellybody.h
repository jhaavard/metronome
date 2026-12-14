#pragma once

#include <QColor>
#include <QList>
#include <QQuickItem>
#include <QtQml/qqmlregistration.h>

// The Jelly view's blob, drawn by the graphics card: the view works out how
// the body moves, and hands its points here on each frame.
//
// Drawn as the blob looks, in this order: its shadow on the floor, smaller
// and fainter the higher it is; the gel, lit from above on the left, glowing
// where the light comes through; its outline, smooth through the points;
// the air bubbles caught in it, turned and squashed with it, each with a
// fleck of light; a soft shine near its top; and, on an accented landing,
// its outline again in the accent colour. Every edge has a pixel of soft
// fringe, so it is smooth without multisampling, and it is all one draw.
class JellyBody : public QQuickItem {
    Q_OBJECT
    QML_ELEMENT
    // Its size at rest, where the floor is, and how high it hops at most.
    Q_PROPERTY(qreal radius MEMBER m_radius NOTIFY changed)
    Q_PROPERTY(qreal floorY MEMBER m_floorY NOTIFY changed)
    Q_PROPERTY(qreal rise MEMBER m_rise NOTIFY changed)
    Q_PROPERTY(qreal zoom MEMBER m_zoom NOTIFY changed)
    // The theme's text, accent and background colours, and whether it is light.
    Q_PROPERTY(QColor color MEMBER m_color NOTIFY changed)
    Q_PROPERTY(QColor accent MEMBER m_accent NOTIFY changed)
    Q_PROPERTY(QColor background MEMBER m_background NOTIFY changed)
    Q_PROPERTY(bool light MEMBER m_light NOTIFY changed)
    // The accent flash, from 1 down to 0, and whether it is lit.
    Q_PROPERTY(qreal flash MEMBER m_flash NOTIFY changed)
    Q_PROPERTY(bool accentFlash MEMBER m_accentFlash NOTIFY changed)

public:
    explicit JellyBody(QQuickItem *parent = nullptr);

    // The ring of points round the body, in the item's coordinates, going
    // round as they were placed at rest: from the right, downwards.
    Q_INVOKABLE void setPoints(const QList<qreal> &xs, const QList<qreal> &ys);

signals:
    void changed();

protected:
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;

private:
    QList<qreal> m_xs, m_ys;
    qreal m_radius = 10, m_floorY = 0, m_rise = 1, m_zoom = 1, m_flash = 0;
    QColor m_color = Qt::white, m_accent = Qt::white, m_background = Qt::black;
    bool m_light = false, m_accentFlash = false;
};
