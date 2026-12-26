// Theme watching follows Omacut (MIT, David Heinemeier Hansson).
#include "theme.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QStandardPaths>
#include <cmath>

namespace {

// Without Omarchy: a dark surface and Omarchy's fallback yellow.
const QHash<QString, QColor> &fallbackColors() {
    static const QHash<QString, QColor> colors{
        {"accent", QColor("#FFD60A")},  {"background", QColor("#0e0e10")}, {"foreground", QColor("#e6e6e9")},
        {"selection", QColor("#3a3a40")}, {"muted", QColor("#5c5c66")},    {"red", QColor("#f7768e")},
        {"green", QColor("#9ece6a")},   {"yellow", QColor("#e0af68")},     {"orange", QColor("#ff9e64")},
        {"blue", QColor("#7aa2f7")},    {"magenta", QColor("#bb9af7")},    {"cyan", QColor("#7dcfff")},
    };
    return colors;
}

// Older and hand-made themes name some colors differently. Each key takes the
// first of its other names the theme has, in the order omarchy-theme-color
// (Omarchy's full resolver) tries them.
const QList<QStringList> &aliases() {
    static const QList<QStringList> aliases{
        {"background", "bg", "color0"}, {"foreground", "fg", "color7"}, {"red", "color1"},
        {"green", "color2"}, {"yellow", "color3"}, {"blue", "color4"}, {"magenta", "color5", "purple"},
        {"cyan", "color6"}, {"muted", "color8", "dark_foreground"},
        {"selection", "selection_background", "color8", "background"}, {"orange", "yellow"},
    };
    return aliases;
}

double luminance(const QColor &c) {
    auto linear = [](double v) { return v <= .04045 ? v / 12.92 : std::pow((v + .055) / 1.055, 2.4); };
    return .2126 * linear(c.redF()) + .7152 * linear(c.greenF()) + .0722 * linear(c.blueF());
}

// a drawn at this strength over b, as the screen shows it.
QColor mix(const QColor &a, const QColor &b, double strength) {
    return QColor::fromRgbF(float(a.redF() * strength + b.redF() * (1 - strength)),
                            float(a.greenF() * strength + b.greenF() * (1 - strength)),
                            float(a.blueF() * strength + b.blueF() * (1 - strength)));
}

// The least strength, from the design's own up, at which colour reads
// against the background with this contrast; full strength if none does.
double strength(const QColor &colour, const QColor &background, double design, double ratio) {
    for (double s = design; s < 1; s += 0.01)
        if (Theme::contrast(mix(colour, background, s), background) >= ratio)
            return s;
    return 1;
}

// The colour as it is if it reads with this contrast; otherwise blended
// towards the text colour, and on past it towards black or white, the one
// further from the background, just as far as it takes.
QColor readable(const QColor &colour, const QColor &background, const QColor &text, double ratio) {
    if (Theme::contrast(colour, background) >= ratio)
        return colour;
    for (double t = 0.05; t <= 1.0001; t += 0.05)
        if (const QColor c = mix(text, colour, t); Theme::contrast(c, background) >= ratio)
            return c;
    const QColor extreme = luminance(background) > 0.18 ? QColor(Qt::black) : QColor(Qt::white);
    for (double t = 0.05; t <= 1.0001; t += 0.05)
        if (const QColor c = mix(extreme, text, t); Theme::contrast(c, background) >= ratio)
            return c;
    return extreme;
}

// How far apart two colours are, from 0 to about 1.7.
double apart(const QColor &a, const QColor &b) {
    return std::hypot(a.redF() - b.redF(), a.greenF() - b.greenF(), a.blueF() - b.blueF());
}

} // namespace

Theme::Theme(const QString &directory, QObject *parent, const QString &hyprctl, const QString &hyprlandEvents)
    : QObject(parent),
      m_directory(directory.isEmpty() ? QDir::homePath() + "/.local/state/omarchy/current" : directory) {
    m_debounce.setSingleShot(true);
    m_debounce.setInterval(80);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_debounce.start(); });
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] { m_debounce.start(); });
    connect(&m_debounce, &QTimer::timeout, this, &Theme::reload);

    // Corners follow Hyprland's effective rounding, which themes and personal
    // overrides can both set, so ask hyprctl rather than reading its config.
    // Without Hyprland the corners stay sharp, like Omarchy's default.
    const bool hyprland = directory.isEmpty() && !qEnvironmentVariableIsEmpty("HYPRLAND_INSTANCE_SIGNATURE");
    m_hyprctl = !hyprctl.isEmpty() ? hyprctl : hyprland ? QStandardPaths::findExecutable("hyprctl") : QString();
    m_roundingTimeout.setSingleShot(true);
    m_roundingTimeout.setInterval(500);
    connect(&m_roundingTimeout, &QTimer::timeout, &m_roundingProcess, &QProcess::kill);
    connect(&m_roundingProcess, &QProcess::errorOccurred, this, [this] { m_roundingTimeout.stop(); });
    connect(&m_roundingProcess, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        m_roundingTimeout.stop();
        const auto value = QJsonDocument::fromJson(m_roundingProcess.readAllStandardOutput()).object().value("int");
        if (code == 0 && status == QProcess::NormalExit && value.isDouble() && value.toInt(-1) >= 0
            && value.toInt() != m_radius) {
            m_radius = value.toInt();
            emit changed();
        }
        if (m_roundingAgain) {
            m_roundingAgain = false;
            refreshRounding();
        }
    });

    // Hyprland announces a reload on its event socket once the new values are
    // in effect (a theme switch, the user's own config), so ask again then
    // rather than polling.
    const QString events = !hyprlandEvents.isEmpty() ? hyprlandEvents
                         : hyprland ? qEnvironmentVariable("XDG_RUNTIME_DIR") + "/hypr/"
                                          + qEnvironmentVariable("HYPRLAND_INSTANCE_SIGNATURE") + "/.socket2.sock"
                                    : QString();
    connect(&m_events, &QLocalSocket::readyRead, this, [this] {
        while (m_events.canReadLine())
            if (m_events.readLine().startsWith("configreloaded>>"))
                refreshRounding();
    });
    // Asked again on every connection, since a reload may have come between.
    connect(&m_events, &QLocalSocket::connected, this, [this] {
        m_reconnect.setInterval(1000);
        refreshRounding();
    });
    // A socket that can't be reached or drops is tried again, less often each time.
    m_reconnect.setSingleShot(true);
    m_reconnect.setInterval(1000);
    connect(&m_events, &QLocalSocket::disconnected, &m_reconnect, qOverload<>(&QTimer::start));
    connect(&m_events, &QLocalSocket::errorOccurred, &m_reconnect, qOverload<>(&QTimer::start));
    connect(&m_reconnect, &QTimer::timeout, this, [this, events] {
        m_reconnect.setInterval(std::min(m_reconnect.interval() * 2, 60000));
        m_events.abort();
        m_events.connectToServer(events, QIODevice::ReadOnly);
    });
    if (!events.isEmpty())
        m_events.connectToServer(events, QIODevice::ReadOnly);
    refreshRounding();
    updateLegibility();
    reload();
}

Theme::~Theme() {
    // Nothing reconnects or asks again while the members go.
    m_events.disconnect();
    m_roundingProcess.disconnect();
    if (m_roundingProcess.state() != QProcess::NotRunning) {
        m_roundingProcess.kill();
        m_roundingProcess.waitForFinished(1000);
    }
}

void Theme::refreshRounding() {
    if (m_hyprctl.isEmpty())
        return;
    // A query still running may have read the value from before the reload.
    if (m_roundingProcess.state() != QProcess::NotRunning) {
        m_roundingAgain = true;
        return;
    }
    m_roundingProcess.start(m_hyprctl, {"-j", "getoption", "decoration:rounding"});
    m_roundingTimeout.start();
}

// Every `key = "#rrggbb"` in a colors.toml, quoted or bare, with or without a
// trailing comment, and whether the theme is light: its `mode`, a light.mode
// file beside it, or failing both a light background, as Omarchy decides it.
Theme::Palette Theme::readThemeColors(const QString &path) {
    Palette palette;
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return palette;
    static const QRegularExpression entry(R"re(^\s*([a-z0-9_]+)\s*=\s*(["']?)(#[0-9a-fA-F]{6}|light|dark)\2\s*(#.*)?$)re");
    QHash<QString, QString> modes;
    while (!file.atEnd()) {
        const auto match = entry.match(QString::fromUtf8(file.readLine()).trimmed());
        if (!match.hasMatch())
            continue;
        const QString key = match.captured(1), value = match.captured(3);
        if (value.startsWith('#'))
            palette.colors.insert(key, QColor(value));
        else
            modes.insert(key, value);
    }
    for (const QStringList &names : aliases())
        for (const QString &name : names.mid(1))
            if (!palette.colors.contains(names.first()) && palette.colors.contains(name))
                palette.colors.insert(names.first(), palette.colors.value(name));

    QString mode = modes.value("mode", modes.value("theme_type"));
    if (mode.isEmpty() && QFileInfo::exists(QFileInfo(path).absolutePath() + "/light.mode"))
        mode = "light";
    if (mode.isEmpty() && palette.colors.contains("background")) {
        const QColor background = palette.colors.value("background");
        mode = background.red() + background.green() + background.blue() > 382 ? "light" : "dark";
    }
    palette.light = mode == "light";
    return palette;
}

QColor Theme::color(const QString &key) const {
    if (const auto it = m_colors.constFind(key); it != m_colors.constEnd())
        return *it;
    return fallbackColors().value(key, fallbackColors().value("foreground"));
}

QVariantMap Theme::colors() const {
    QVariantMap colors;
    for (auto it = fallbackColors().begin(); it != fallbackColors().end(); ++it)
        colors.insert(it.key(), it.value());
    for (auto it = m_colors.begin(); it != m_colors.end(); ++it)
        colors.insert(it.key(), it.value());
    return colors;
}

qreal Theme::contrast(const QColor &a, const QColor &b) {
    const double la = luminance(a), lb = luminance(b);
    return (std::max(la, lb) + .05) / (std::min(la, lb) + .05);
}

Theme::Legibility Theme::legibility(const QColor &background, const QColor &foreground, const QColor &accent,
                                    const QColor &red, bool glass) {
    Legibility l;
    // As glass, the background is only as opaque as it must be for the
    // text to keep nearly all its contrast, and at least as it was
    // designed (72%), over the worst that could be behind it.
    QColor behind = background;
    if (glass) {
        const QColor worst = luminance(background) > 0.18 ? QColor(Qt::black) : QColor(Qt::white);
        const double wanted = std::min(7.0, 0.9 * contrast(foreground, background));
        l.glassOpacity = 1;
        for (double g = 0.72; g < 1; g += 0.01) {
            if (contrast(foreground, mix(background, worst, g)) >= wanted) {
                l.glassOpacity = g;
                break;
            }
        }
        behind = mix(background, worst, l.glassOpacity);
    }
    l.behind = behind;
    l.inkHigh = strength(foreground, behind, 0.95, 7);
    l.inkMid = strength(foreground, behind, 0.65, 5.5);
    l.inkLow = strength(foreground, behind, 0.4, 4.5);
    l.inkDot = strength(foreground, behind, 0.3, 3);
    l.accent = readable(accent, behind, foreground, 3);
    l.accentDot = strength(l.accent, behind, 0.3, 3);
    l.warning = readable(red, behind, foreground, 4.5);
    return l;
}

void Theme::setGlass(bool glass) {
    if (m_glass == glass)
        return;
    m_glass = glass;
    updateLegibility();
    emit changed();
}

void Theme::updateLegibility() {
    m_legible = legibility(background(), foreground(), color("accent"), color("red"), m_glass);
    m_accentText = readable(color("accent"), m_legible.behind, foreground(), 4.5);
    // Not red, which warns, whatever name a theme has it under.
    const auto warns = [red = color("red")](const QColor &c) {
        const int hue = c.hsvHue();
        return apart(c, red) < 0.2 || (c.hsvSaturationF() > 0.5 && hue >= 0 && (hue < 15 || hue > 345));
    };
    QList<QColor> choices;
    for (const char *name : {"cyan", "blue", "magenta", "green", "yellow"})
        if (const QColor c = m_colors.value(QLatin1String(name)); c.isValid() && !warns(c))
            choices << c;
    m_heading = headingColor(choices, m_accentText, foreground(), m_legible.behind);
}

QColor Theme::headingColor(const QList<QColor> &choices, const QColor &accent, const QColor &foreground,
                           const QColor &behind) {
    QColor best = accent;
    double most = 0;
    for (const QColor &choice : choices) {
        const QColor c = readable(choice, behind, foreground, 4.5);
        const double d = std::min(apart(c, accent), apart(c, foreground));
        if (d >= 0.3)
            return c;
        if (d > most) {
            most = d;
            best = c;
        }
    }
    return best;
}

// Black or white, whichever reads on the accent (WCAG relative luminance).
QColor Theme::accentForeground() const {
    return luminance(accent()) > .179 ? QColor("black") : QColor("white");
}

void Theme::reload() {
    const auto paths = m_watcher.files() + m_watcher.directories();
    if (!paths.isEmpty())
        m_watcher.removePaths(paths);

    // A theme switch replaces symlinks and files, so watch the parents too and
    // re-arm after every change. Watching the nearest existing ancestor means
    // installing Omarchy later works without restarting the app.
    QString ancestor = m_directory;
    while (!QFileInfo::exists(ancestor) && ancestor != "/")
        ancestor = QFileInfo(ancestor).absolutePath();
    QStringList candidates{ancestor, QFileInfo(ancestor).absolutePath(), m_directory,
                           m_directory + "/theme", m_directory + "/theme/colors.toml"};
    candidates.removeDuplicates();
    for (const auto &path : candidates)
        if (QFileInfo::exists(path))
            m_watcher.addPath(path);

    const Palette palette = readThemeColors(m_directory + "/theme/colors.toml");
    const bool light = palette.colors.isEmpty() ? false : palette.light;
    if (palette.colors != m_colors || light != m_light) {
        m_colors = palette.colors;
        m_light = light;
        updateLegibility();
        emit changed();
    }
}
