#include "waterline.h"

#include <QSGGeometryNode>
#include <QSGVertexColorMaterial>
#include <QtQml>

#include <algorithm>
#include <cmath>

WaterLine::WaterLine(QQuickItem *parent) : QQuickItem(parent) {
    setFlag(ItemHasContents, true);
}

void WaterLine::registerType() {
    qmlRegisterType<WaterLine>("Tempo", 1, 0, "WaterLine");
}

void WaterLine::setColor(const QColor &color) {
    if (color == m_color)
        return;
    m_color = color;
    emit colorChanged();
    update();
}

void WaterLine::setZoom(qreal zoom) {
    if (qFuzzyCompare(zoom, m_zoom))
        return;
    m_zoom = zoom;
    emit zoomChanged();
    reset();
}

void WaterLine::setThickness(qreal thickness) {
    if (qFuzzyCompare(thickness, m_thickness))
        return;
    m_thickness = thickness;
    emit thicknessChanged();
    update();
}

void WaterLine::setStirring(bool stirring) {
    if (stirring == m_stirring)
        return;
    m_stirring = stirring;
    emit stirringChanged();
}

void WaterLine::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) {
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    if (newGeometry.width() != oldGeometry.width())
        reset();
    update();
}

// Rows of the grid away from the line, and how many of the furthest fade
// the waves out.
static constexpr int kRows = 40;
static constexpr int kSponge = 14;

void WaterLine::reset() {
    m_across = std::max(2, int(std::lround(width() / cell())) + 1);
    m_rows = kRows;
    m_stride = m_across + 4;
    const int size = m_stride * (m_rows + 4);
    m_level.fill(0, size);
    m_speed.fill(0, size);
    m_bend.fill(0, size);
    m_bend2.fill(0, size);
    m_damping.fill(0, size);
    // Slowed a little everywhere, and more towards the ends of the line and
    // the far side of the patch, where the waves fade out.
    for (int j = 0; j < m_rows; ++j) {
        const double far = double(j - (m_rows - kSponge)) / kSponge;
        for (int i = 0; i < m_across; ++i) {
            const double edge = std::min(i, m_across - 1 - i) / (m_across * 0.12);
            double damp = 0.8 + (edge < 1 ? 14 * (1 - edge) * (1 - edge) : 0);
            if (far > 0)
                damp += 30 * far * far;
            m_damping[at(i, j)] = damp;
        }
    }
    update();
}

void WaterLine::fillBorder(double *field) const {
    const int n = m_across, rows = m_rows;
    for (int j = 0; j < rows; ++j) {
        double *row = field + at(0, j);
        row[-1] = row[-2] = row[0];
        row[n] = row[n + 1] = row[n - 1];
    }
    // Mirrored across the line, copied out past the far side.
    for (int k = 1; k <= 2; ++k) {
        std::copy_n(field + at(-2, k), m_stride, field + at(-2, -k));
        std::copy_n(field + at(-2, rows - 1), m_stride, field + at(-2, rows - 1 + k));
    }
}

void WaterLine::push(qreal x, qreal size) {
    if (m_across < 2)
        return;
    const double wide = (2 + 1.2 * size) * m_zoom;
    const double step = width() / (m_across - 1);
    const double strength = size * 320 * m_zoom;
    const int reach = int(std::ceil(3 * wide / step));
    const int centre = int(std::lround(x / step));
    for (int j = 0; j < std::min(reach + 1, m_rows); ++j) {
        for (int i = std::max(0, centre - reach); i <= std::min(m_across - 1, centre + reach); ++i) {
            const double dx = i * step - x, dy = j * step;
            m_speed[at(i, j)] += strength * std::exp(-(dx * dx + dy * dy) / (2 * wide * wide));
        }
    }
    setStirring(true);
}

qreal WaterLine::levelAt(qreal x) const {
    if (m_across < 2 || width() <= 0)
        return 0;
    const double t = std::clamp(x / (width() / (m_across - 1)), 0.0, double(m_across - 1));
    const int i = std::min(m_across - 2, int(t));
    const double a = m_level[at(i, 0)], b = m_level[at(i + 1, 0)];
    return a + (b - a) * (t - i);
}

void WaterLine::stir() {
    setStirring(true);
}

void WaterLine::flow(qreal seconds) {
    if (m_across < 2)
        return;
    // Each point is pulled towards its neighbours, which carries waves
    // outwards; held flat by surface tension, which pulls hardest on the
    // sharpest bends, so short waves run fastest; and pulled back to level,
    // which makes it rock up and down behind them as water does. Worked in
    // cells: the speeds are scaled from pixels at this zoom.
    const double step = width() / (m_across - 1);
    const double tick = 1.0 / 240;
    const double pull = std::pow(60 * m_zoom / step, 2);
    const double tension = 1500 * std::pow(m_zoom / step, 4);
    double *h = m_level.data(), *v = m_speed.data(), *b = m_bend.data(), *b2 = m_bend2.data();
    const double *damp = m_damping.data();
    const int n = m_across, rows = m_rows, w = m_stride;
    m_carry = std::min(m_carry + seconds, 0.1);
    for (; m_carry >= tick; m_carry -= tick) {
        const double dt = tick;
        fillBorder(h);
        for (int j = 0; j < rows; ++j) {
            const int o = at(0, j);
            for (int i = 0; i < n; ++i) {
                const int k = o + i;
                b[k] = h[k - 1] + h[k + 1] + h[k - w] + h[k + w] - 4 * h[k];
            }
        }
        fillBorder(b);
        for (int j = 0; j < rows; ++j) {
            const int o = at(0, j);
            for (int i = 0; i < n; ++i) {
                const int k = o + i;
                b2[k] = b[k - 1] + b[k + 1] + b[k - w] + b[k + w] - 4 * b[k];
            }
        }
        for (int j = 0; j < rows; ++j) {
            const int o = at(0, j);
            for (int i = 0; i < n; ++i) {
                const int k = o + i;
                v[k] += (pull * b[k] - tension * b2[k] - 500 * h[k] - damp[k] * v[k]) * dt;
                h[k] += v[k] * dt;
            }
        }
    }
    double most = 0;
    for (int j = 0; j < rows; ++j)
        for (int i = 0; i < n; ++i) {
            const int k = at(i, j);
            most = std::max({most, std::abs(h[k]), std::abs(v[k]) * 0.05});
        }
    setStirring(most > 0.05);
    update();
}

QSGNode *WaterLine::updatePaintNode(QSGNode *old, UpdatePaintNodeData *) {
    auto *node = static_cast<QSGGeometryNode *>(old);
    const int count = m_across;
    if (count < 2 || width() <= 0 || height() <= 0) {
        delete node;
        return nullptr;
    }
    // A point every three pixels or so: smooth enough.
    const double step = width() / (count - 1);
    const int every = std::max(1, int(std::lround(3 / step)));
    QVector<int> points;
    for (int i = 0; i < count - 1; i += every)
        points.append(i);
    points.append(count - 1);
    const int samples = points.size();

    // Four vertices across the line at each point: a pixel of soft edge
    // either side of its core, so it is smooth without multisampling.
    const int vertices = samples * 4, indices = (samples - 1) * 18;
    if (!node) {
        node = new QSGGeometryNode;
        auto *geometry = new QSGGeometry(QSGGeometry::defaultAttributes_ColoredPoint2D(), vertices, indices,
                                         QSGGeometry::UnsignedIntType);
        geometry->setDrawingMode(QSGGeometry::DrawTriangles);
        node->setGeometry(geometry);
        node->setFlag(QSGNode::OwnsGeometry);
        node->setMaterial(new QSGVertexColorMaterial);
        node->setFlag(QSGNode::OwnsMaterial);
    }
    QSGGeometry *geometry = node->geometry();
    if (geometry->vertexCount() != vertices || geometry->indexCount() != indices)
        geometry->allocate(vertices, indices);

    const double middle = height() / 2, room = middle - 1;
    const double half = std::max(0.0, m_thickness / 2 - 0.5), soft = 1;
    const auto yAt = [&](int i) { return middle + std::clamp(m_level[at(i, 0)], -room, room); };
    auto *v = geometry->vertexDataAsColoredPoint2D();
    for (int k = 0; k < samples; ++k) {
        const int i = points[k];
        const double x = i * step, y = yAt(i);
        // Across the line: square to its slope here.
        const int a = points[std::max(0, k - 1)], b = points[std::min(samples - 1, k + 1)];
        double dx = (b - a) * step, dy = yAt(b) - yAt(a);
        const double length = std::hypot(dx, dy);
        double nx = 0, ny = 1;
        if (length > 0) {
            nx = -dy / length;
            ny = dx / length;
        }
        // Fading in from nothing at the ends, over an eighth of the width.
        const double along = x / width();
        const double fade = std::clamp(std::min(along, 1 - along) / 0.12, 0.0, 1.0);
        const double alpha = m_color.alphaF() * 0.6 * fade;
        const auto shade = [&](double a) {
            // Premultiplied, as the material expects.
            return std::array<uchar, 4>{uchar(std::lround(m_color.redF() * a * 255)),
                                        uchar(std::lround(m_color.greenF() * a * 255)),
                                        uchar(std::lround(m_color.blueF() * a * 255)), uchar(std::lround(a * 255))};
        };
        const auto core = shade(alpha), clear = shade(0);
        const double offsets[4] = {-half - soft, -half, half, half + soft};
        for (int j = 0; j < 4; ++j) {
            const auto &c = (j == 0 || j == 3) ? clear : core;
            v[k * 4 + j].set(float(x + nx * offsets[j]), float(y + ny * offsets[j]), c[0], c[1], c[2], c[3]);
        }
    }
    quint32 *index = geometry->indexDataAsUInt();
    for (int k = 0; k < samples - 1; ++k) {
        for (int j = 0; j < 3; ++j) {
            const quint32 a = k * 4 + j, b = a + 1, c = a + 4, d = b + 4;
            *index++ = a; *index++ = c; *index++ = b;
            *index++ = b; *index++ = c; *index++ = d;
        }
    }
    node->markDirty(QSGNode::DirtyGeometry | QSGNode::DirtyMaterial);
    return node;
}
