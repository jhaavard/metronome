#pragma once

#include <QColor>
#include <QQuickItem>
#include <QVector>

// The Drops view's water surface, seen from the side: one line across the
// item, simulated and drawn here rather than in QML, as it moves on every
// frame.
//
// The water is a patch of surface, a grid of points each pulled level by
// its neighbours, so a push travels out across it as rings of waves; the
// line is the slice through it where the drops land. As rings spread they
// weaken, and rings from one landing run through the next one's and add up,
// in step or against it, as on real water. Surface tension makes short
// waves outrun long ones, so a landing spreads into a train of ripples,
// finest at the front. Every drop lands on the slice, so the water is the
// same either side of it, and only one side is worked out; the waves fade
// out towards the edges of the patch instead of bouncing back.
//
// The line is drawn by the graphics card, through the vertical middle of
// the item, fading out at its ends.
class WaterLine : public QQuickItem {
    Q_OBJECT
    Q_PROPERTY(QColor color READ color WRITE setColor NOTIFY colorChanged)
    Q_PROPERTY(qreal zoom READ zoom WRITE setZoom NOTIFY zoomChanged)
    Q_PROPERTY(qreal thickness READ thickness WRITE setThickness NOTIFY thicknessChanged)
    Q_PROPERTY(bool stirring READ stirring NOTIFY stirringChanged)

public:
    explicit WaterLine(QQuickItem *parent = nullptr);

    QColor color() const { return m_color; }
    void setColor(const QColor &color);
    qreal zoom() const { return m_zoom; }
    void setZoom(qreal zoom);
    qreal thickness() const { return m_thickness; }
    void setThickness(qreal thickness);
    bool stirring() const { return m_stirring; }

    // A ball going in at x: a push down on the points under it, the bigger
    // the ball (size about 1 for a beat's) the wider and harder.
    Q_INVOKABLE void push(qreal x, qreal size);
    // Moves the surface on by some seconds, in small even steps.
    Q_INVOKABLE void flow(qreal seconds);
    // Makes the next flow() check whether the water has settled.
    Q_INVOKABLE void stir();
    // How far below level the surface is at x (above it, negative).
    Q_INVOKABLE qreal levelAt(qreal x) const;

    // Makes the type known to QML as Tempo's WaterLine.
    static void registerType();

signals:
    void colorChanged();
    void zoomChanged();
    void thicknessChanged();
    void stirringChanged();

protected:
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;

private:
    void reset();
    void setStirring(bool stirring);
    // Fills the two-cell border round a field: mirrored across the slice,
    // and copied out from the other edges.
    void fillBorder(double *field) const;
    int at(int i, int j) const { return (j + 2) * m_stride + i + 2; }
    // The width between points: a pixel at zoom 1.
    qreal cell() const { return qMax<qreal>(0.5, m_zoom); }

    QColor m_color = Qt::white;
    qreal m_zoom = 1;
    qreal m_thickness = 1.6;
    bool m_stirring = false;
    // The grid: m_across points along the line, m_rows away from it (row 0
    // the line itself), with a border two cells wide all round, m_stride
    // wide. How far each point is pushed down, how fast it is moving, how
    // much it is slowed, and a scratch field for the curvature.
    int m_across = 0, m_rows = 0, m_stride = 0;
    // Time not yet worked through: the surface moves in even steps, as
    // uneven ones would feed it energy until it blew up.
    double m_carry = 0;
    QVector<double> m_level, m_speed, m_damping, m_bend, m_bend2;
};
