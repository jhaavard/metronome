#pragma once

#include <QColor>
#include <QFileSystemWatcher>
#include <QHash>
#include <QLocalSocket>
#include <QObject>
#include <QProcess>
#include <QTimer>
#include <QVariantMap>

// Follows the Omarchy theme live: its whole palette, whether it is light or
// dark, and Hyprland's window rounding as radius.
//
// It also keeps the app legible in every theme. Themes differ widely in how
// far their text stands from their background, so the strengths the window
// draws its text and dots at are floors, raised as far as each theme needs
// to reach a contrast (WCAG's): 7:1 for emphasised text, 5.5:1 for the
// rest and 4.5:1 for the faintest, and 3:1 for the beat dots and the
// accent. A colour that falls short is blended towards the text colour
// until it reaches it. Glass lets the desktop show through, so then each
// is measured against the worst there could be behind: white behind a
// dark theme, black behind a light one; and the glass is only as clear as
// the theme can afford.
class Theme : public QObject {
    Q_OBJECT
    Q_PROPERTY(QColor accent READ accent NOTIFY changed)
    Q_PROPERTY(QColor accentForeground READ accentForeground NOTIFY changed)
    Q_PROPERTY(QColor background READ background NOTIFY changed)
    Q_PROPERTY(QColor foreground READ foreground NOTIFY changed)
    Q_PROPERTY(QVariantMap colors READ colors NOTIFY changed)
    Q_PROPERTY(bool light READ light NOTIFY changed)
    Q_PROPERTY(int radius READ radius NOTIFY changed)
    // Whether the window is glass: the window says, and the strengths and
    // colours below follow it.
    Q_PROPERTY(bool glass READ glass WRITE setGlass NOTIFY changed)
    // How opaque the window's background is as glass.
    Q_PROPERTY(qreal glassOpacity READ glassOpacity NOTIFY changed)
    // The strengths text is drawn at: emphasised, ordinary and faint; and
    // the beat dots, plain and accented, when not lit.
    Q_PROPERTY(qreal inkHigh READ inkHigh NOTIFY changed)
    Q_PROPERTY(qreal inkMid READ inkMid NOTIFY changed)
    Q_PROPERTY(qreal inkLow READ inkLow NOTIFY changed)
    Q_PROPERTY(qreal inkDot READ inkDot NOTIFY changed)
    Q_PROPERTY(qreal accentDot READ accentDot NOTIFY changed)
    // The accent for words, which need more contrast than a dot does; and a
    // second colour of the theme's, apart from the accent and the text, for
    // headings.
    Q_PROPERTY(QColor accentText READ accentText NOTIFY changed)
    Q_PROPERTY(QColor heading READ heading NOTIFY changed)
    // The theme's red, for a warning in words.
    Q_PROPERTY(QColor warning READ warning NOTIFY changed)

public:
    // Tests pass a temp directory, a fake hyprctl, and their own event socket.
    explicit Theme(const QString &currentDirectory = {}, QObject *parent = nullptr, const QString &hyprctl = {},
                   const QString &hyprlandEvents = {});
    ~Theme() override;

    // Legible on the background, as an accent must be (see above).
    QColor accent() const { return m_legible.accent; }
    QColor accentForeground() const;
    QColor background() const { return color("background"); }
    QColor foreground() const { return color("foreground"); }
    QVariantMap colors() const;
    bool light() const { return m_light; }
    int radius() const { return m_radius; }
    bool glass() const { return m_glass; }
    void setGlass(bool glass);
    qreal glassOpacity() const { return m_legible.glassOpacity; }
    qreal inkHigh() const { return m_legible.inkHigh; }
    qreal inkMid() const { return m_legible.inkMid; }
    qreal inkLow() const { return m_legible.inkLow; }
    qreal inkDot() const { return m_legible.inkDot; }
    qreal accentDot() const { return m_legible.accentDot; }
    QColor warning() const { return m_legible.warning; }
    QColor accentText() const { return m_accentText; }
    QColor heading() const { return m_heading; }

    struct Palette {
        QHash<QString, QColor> colors;
        bool light = false;
    };
    static Palette readThemeColors(const QString &path);

    // What it takes for these colours to read, plain or as glass.
    struct Legibility {
        qreal glassOpacity = 1;
        qreal inkHigh = 0.95, inkMid = 0.65, inkLow = 0.4, inkDot = 0.3, accentDot = 0.3;
        QColor accent, warning;
        // What it was all measured against: the background, or as glass
        // the background over the worst behind it.
        QColor behind;
    };
    static Legibility legibility(const QColor &background, const QColor &foreground, const QColor &accent,
                                 const QColor &red, bool glass);
    // The colour for headings among these, in order of preference: the
    // first that, made to read on what is behind it, stands clearly apart
    // from the accent and the text; or the one that comes nearest to it.
    static QColor headingColor(const QList<QColor> &choices, const QColor &accent, const QColor &foreground,
                               const QColor &behind);
    // The WCAG contrast between two colours, from 1 to 21.
    static qreal contrast(const QColor &a, const QColor &b);

signals:
    void changed();

private:
    QColor color(const QString &key) const;
    void reload();
    void refreshRounding();
    void updateLegibility();

    QString m_directory;
    QHash<QString, QColor> m_colors;
    bool m_light = false;
    bool m_glass = false;
    Legibility m_legible;
    QColor m_accentText, m_heading;
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;
    QString m_hyprctl;
    int m_radius = 0;
    bool m_roundingAgain = false;
    QProcess m_roundingProcess;
    QTimer m_roundingTimeout;
    QLocalSocket m_events;
    QTimer m_reconnect;
};
