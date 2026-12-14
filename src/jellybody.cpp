#include "jellybody.h"

#include <QSGGeometryNode>
#include <QSGVertexColorMaterial>
#include <QPointF>
#include <algorithm>
#include <array>
#include <cmath>
#include <vector>

namespace {

// Triangles with a colour at each corner, built up layer by layer; drawn in
// the order they were added, so each layer lies over the ones before.
struct Mesh {
    std::vector<QSGGeometry::ColoredPoint2D> vertices;
    std::vector<quint32> indices;

    quint32 add(QPointF p, const QColor &colour, double alpha) {
        alpha = std::clamp(alpha, 0.0, 1.0);
        QSGGeometry::ColoredPoint2D v;
        // Premultiplied, as the material expects.
        v.set(float(p.x()), float(p.y()), uchar(std::lround(colour.redF() * alpha * 255)),
              uchar(std::lround(colour.greenF() * alpha * 255)), uchar(std::lround(colour.blueF() * alpha * 255)),
              uchar(std::lround(alpha * 255)));
        vertices.push_back(v);
        return quint32(vertices.size() - 1);
    }
    void triangle(quint32 a, quint32 b, quint32 c) {
        indices.insert(indices.end(), {a, b, c});
    }
    void quad(quint32 a, quint32 b, quint32 c, quint32 d) {
        triangle(a, b, c);
        triangle(a, c, d);
    }
};

double length(QPointF p) { return std::hypot(p.x(), p.y()); }

// Outward from a closed ring of points at each point, square to the ring.
std::vector<QPointF> normals(const std::vector<QPointF> &ring) {
    const size_t n = ring.size();
    double twice = 0;
    for (size_t i = 0; i < n; ++i) {
        const QPointF &a = ring[i], &b = ring[(i + 1) % n];
        twice += a.x() * b.y() - b.x() * a.y();
    }
    const double out = twice >= 0 ? 1 : -1;
    std::vector<QPointF> result(n);
    for (size_t i = 0; i < n; ++i) {
        const QPointF t = ring[(i + 1) % n] - ring[(i + n - 1) % n];
        const double d = std::max(1e-9, length(t));
        result[i] = QPointF(t.y() / d, -t.x() / d) * out;
    }
    return result;
}

// A shape filled from a point inside it, each corner with its own strength,
// and a pixel of fringe fading out beyond its edge.
void fill(Mesh &mesh, QPointF from, double fromAlpha, const std::vector<QPointF> &ring,
          const std::vector<double> &alphas, const QColor &colour) {
    const size_t n = ring.size();
    const std::vector<QPointF> out = normals(ring);
    const quint32 centre = mesh.add(from, colour, fromAlpha);
    const quint32 first = quint32(mesh.vertices.size());
    for (size_t i = 0; i < n; ++i) {
        mesh.add(ring[i], colour, alphas[i]);
        mesh.add(ring[i] + out[i], colour, 0);
    }
    for (size_t i = 0; i < n; ++i) {
        const quint32 a = first + 2 * quint32(i), b = first + 2 * quint32((i + 1) % n);
        mesh.triangle(centre, a, b);
        mesh.quad(a, b, b + 1, a + 1);
    }
}

// A closed line round a ring of points, so wide, with a pixel of soft edge
// either side; thinner than a pixel, it is a fainter pixel.
void stroke(Mesh &mesh, const std::vector<QPointF> &ring, double width, const QColor &colour, double alpha) {
    const size_t n = ring.size();
    const std::vector<QPointF> out = normals(ring);
    const double half = std::max(0.0, width / 2 - 0.5);
    const double strength = alpha * std::min(1.0, width);
    const quint32 first = quint32(mesh.vertices.size());
    const std::array<double, 4> offsets{-half - 1, -half, half, half + 1};
    for (size_t i = 0; i < n; ++i)
        for (int j = 0; j < 4; ++j)
            mesh.add(ring[i] + out[i] * offsets[j], colour, j == 0 || j == 3 ? 0 : strength);
    for (size_t i = 0; i < n; ++i) {
        const quint32 a = first + 4 * quint32(i), b = first + 4 * quint32((i + 1) % n);
        for (quint32 j = 0; j < 3; ++j)
            mesh.quad(a + j, b + j, b + j + 1, a + j + 1);
    }
}

std::vector<QPointF> ellipse(QPointF centre, double rx, double ry, int count) {
    std::vector<QPointF> ring(count);
    for (int i = 0; i < count; ++i) {
        const double a = 2 * M_PI * i / count;
        ring[i] = centre + QPointF(rx * std::cos(a), ry * std::sin(a));
    }
    return ring;
}

// The air bubbles caught in the gel: where they sit and how big they are,
// as shares of the radius, at rest.
struct Bubble {
    double x, y, r;
};
constexpr std::array<Bubble, 3> bubbles{{{0.38, 0.22, 0.13}, {-0.12, 0.5, 0.08}, {0.5, -0.12, 0.06}}};

} // namespace

JellyBody::JellyBody(QQuickItem *parent) : QQuickItem(parent) {
    setFlag(ItemHasContents);
    connect(this, &JellyBody::changed, this, &QQuickItem::update);
}

void JellyBody::setPoints(const QList<qreal> &xs, const QList<qreal> &ys) {
    m_xs = xs;
    m_ys = ys;
    update();
}

QSGNode *JellyBody::updatePaintNode(QSGNode *old, UpdatePaintNodeData *) {
    auto *node = static_cast<QSGGeometryNode *>(old);
    const int n = int(std::min(m_xs.size(), m_ys.size()));
    if (n < 3 || m_radius <= 0) {
        delete node;
        return nullptr;
    }
    const double z = m_zoom, r = m_radius;
    std::vector<QPointF> points(n);
    QPointF c;
    for (int i = 0; i < n; ++i) {
        points[i] = QPointF(m_xs[i], m_ys[i]);
        c += points[i];
    }
    c /= n;
    double left = points[0].x(), right = left, top = points[0].y(), bottom = top;
    for (const QPointF &p : points) {
        left = std::min(left, p.x());
        right = std::max(right, p.x());
        top = std::min(top, p.y());
        bottom = std::max(bottom, p.y());
    }
    const double wide = (right - left) / 2, tall = (bottom - top) / 2;
    // The light in any theme: the text colour on a dark one, the
    // background on a light one.
    const QColor light = m_light ? m_background : m_color;

    Mesh mesh;

    // The shadow under it, smaller and fainter the higher it is, and
    // spreading as it squashes.
    const double up = std::clamp((m_floorY - r - c.y()) / std::max(1.0, m_rise), 0.0, 1.0);
    const double shadow = 0.14 * (1 - 0.7 * up);
    const auto floor = ellipse(QPointF(c.x(), m_floorY + 2 * z), wide * (1.1 - 0.5 * up), 2.2 * z, 32);
    fill(mesh, QPointF(c.x(), m_floorY + 2 * z), shadow, floor, std::vector<double>(floor.size(), shadow), m_color);

    // The outline, smooth: curves through the midpoints between points,
    // each bent towards its point.
    std::vector<QPointF> outline;
    outline.reserve(3 * n);
    for (int i = 0; i < n; ++i) {
        const QPointF from = (points[(i + n - 1) % n] + points[i]) / 2, to = (points[i] + points[(i + 1) % n]) / 2;
        for (int k = 0; k < 3; ++k) {
            const double t = k / 3.0;
            outline.push_back(from * ((1 - t) * (1 - t)) + points[i] * (2 * (1 - t) * t) + to * (t * t));
        }
    }

    // The gel, lit from above on the left: it glows where the light comes
    // through, and darkens away from it.
    const QPointF lit(c.x() - 0.35 * wide, c.y() - 0.45 * tall);
    const double reach = 2 * std::max({wide, tall, 1.0});
    const auto glow = [&](QPointF p) { return 0.22 + (0.04 - 0.22) * std::min(1.0, length(p - lit) / reach); };
    std::vector<double> alphas(outline.size());
    for (size_t i = 0; i < outline.size(); ++i)
        alphas[i] = glow(outline[i]);
    fill(mesh, lit, glow(lit), outline, alphas, m_color);
    stroke(mesh, outline, 1.4 * z, m_color, 0.85);

    // How the body is turned and stretched from its round rest shape: the
    // linear map that best carries the ring at rest onto the points about
    // their middle. For a ring the best fit is simple.
    double a = 0, b = 0, cc = 0, d = 0;
    for (int i = 0; i < n; ++i) {
        const double angle = 2 * M_PI * i / n, sx = r * std::cos(angle), sy = r * std::sin(angle);
        const QPointF p = points[i] - c;
        a += p.x() * sx;
        b += p.y() * sx;
        cc += p.x() * sy;
        d += p.y() * sy;
    }
    const double k = 2 / (n * r * r);
    a *= k;
    b *= k;
    cc *= k;
    d *= k;
    const auto carried = [&](double x, double y) { return c + QPointF(a * x + cc * y, b * x + d * y); };
    const double size = std::sqrt(std::max(0.0, a * d - b * cc));

    // The bubbles: a fine, clear rim each, turned and squashed with the
    // gel, and a fleck of light on its upper left, where the light comes
    // from however it has turned.
    for (const Bubble &bubble : bubbles) {
        std::vector<QPointF> rim(20);
        for (int i = 0; i < 20; ++i) {
            const double angle = 2 * M_PI * i / 20;
            rim[i] = carried(r * (bubble.x + bubble.r * std::cos(angle)), r * (bubble.y + bubble.r * std::sin(angle)));
        }
        stroke(mesh, rim, 0.7 * z, m_color, 0.4);
    }
    for (const Bubble &bubble : bubbles) {
        const double br = bubble.r * r * size;
        const QPointF at = carried(r * bubble.x, r * bubble.y) - QPointF(0.4 * br, 0.4 * br);
        const double radius = std::max(0.5 * z, 0.3 * br);
        const auto fleck = ellipse(at, radius, radius, 12);
        const double alpha = m_light ? 0.95 : 0.8;
        fill(mesh, at, alpha, fleck, std::vector<double>(fleck.size(), alpha), light);
    }

    // The shine: a soft highlight near the top, squashed and stretched with
    // the body, fading out to its edge.
    const QPointF shineAt(c.x() - 0.38 * wide, c.y() - 0.5 * tall);
    const auto shine = ellipse(shineAt, 0.36 * wide, 0.22 * tall, 24);
    fill(mesh, shineAt, m_light ? 0.9 : 0.5, shine, std::vector<double>(shine.size(), 0), light);

    // An accented landing: the outline again, in the accent colour.
    if (m_accentFlash && m_flash > 0.02)
        stroke(mesh, outline, 2 * z, m_accent, m_flash);

    const int vertices = int(mesh.vertices.size()), indices = int(mesh.indices.size());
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
    std::copy(mesh.vertices.begin(), mesh.vertices.end(), geometry->vertexDataAsColoredPoint2D());
    std::copy(mesh.indices.begin(), mesh.indices.end(), geometry->indexDataAsUInt());
    node->markDirty(QSGNode::DirtyGeometry | QSGNode::DirtyMaterial);
    return node;
}
