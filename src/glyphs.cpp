#include "glyphs.h"

#include <QPainterPath>
#include <algorithm>
#include <cmath>
#include <limits>

QVariantMap Glyphs::ballRest(const QString &text, const QFont &font, qreal radiusX, qreal radiusY) {
    radiusX = std::max<qreal>(0.5, radiusX);
    radiusY = std::max<qreal>(0.5, radiusY);
    const QString key = text + QLatin1Char('\n') + font.key() + QLatin1Char('\n') + QString::number(radiusX)
                        + QLatin1Char(' ') + QString::number(radiusY);
    if (auto it = m_cache.constFind(key); it != m_cache.constEnd())
        return *it;

    QPainterPath path;
    path.addText(0, 0, font, text);
    const QRectF bounds = path.boundingRect();
    path.translate(-bounds.center());
    const qreal half = bounds.height() / 2;

    // Across the ball's width, the top of the ink in a thin column; the
    // ball rests as low as it can while above the ink in every column.
    // With y down, its centre is at most top - ry·sqrt(1 - dx²/rx²) in each.
    constexpr int columns = 48;
    qreal centre = std::numeric_limits<qreal>::max();
    qreal offset = 0;
    for (int i = 0; i <= columns; ++i) {
        const qreal dx = radiusX * (2.0 * i / columns - 1);
        QPainterPath column;
        column.addRect(QRectF(dx - 0.15, -half - 1, 0.3, bounds.height() + 2));
        const QPainterPath ink = path.intersected(column);
        if (ink.isEmpty())
            continue;
        const qreal top = ink.boundingRect().top();
        const qreal y = top - radiusY * std::sqrt(std::max<qreal>(0, 1 - dx * dx / (radiusX * radiusX)));
        // Level contacts (a flat top) touch all along: take the middle one.
        if (y < centre - 0.01) {
            centre = y;
            offset = dx;
        } else if (std::abs(y - centre) <= 0.01 && std::abs(dx) < std::abs(offset)) {
            offset = dx;
        }
    }
    // No ink under the ball at all: it rests on the bounds.
    const qreal rise = centre == std::numeric_limits<qreal>::max() ? half : -(centre + radiusY);
    const QVariantMap rest{{QStringLiteral("rise"), rise}, {QStringLiteral("offset"), offset}};
    if (m_cache.size() > 256)
        m_cache.clear();
    m_cache.insert(key, rest);
    return rest;
}
