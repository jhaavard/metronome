#pragma once

#include <QObject>
#include <QString>
#include <functional>

// Widens or narrows the app's own window for the view shown: the count's
// tape wants a wide window, and the other views the small one. Wayland
// leaves a window's size and place to the compositor, so this asks
// Hyprland, through hyprctl, to resize the window and move it by half the
// change, keeping its middle where it was. Only a floating window is
// changed: a tiled or full-screen one is the layout's to size, and without
// Hyprland nothing happens.
class WindowFit : public QObject {
    Q_OBJECT

public:
    // hyprctl and the process to look for, for tests; by default Hyprland's
    // own hyprctl, when running under Hyprland, and this process.
    explicit WindowFit(QObject *parent = nullptr, const QString &hyprctl = {}, qint64 pid = 0);

    // Makes the window this wide, keeping its height and middle. Asked
    // again before the last is done, it goes on to the latest width.
    Q_INVOKABLE void setWidth(int width);

signals:
    // A width asked for has been dealt with, done or not (for tests).
    void settled();

private:
    void fit();
    void run(const QStringList &arguments, std::function<void(bool ok, const QByteArray &output)> then);
    // Sends a Hyprland dispatch in the Lua form Hyprland 0.55 and later
    // take, and in the older form when that is refused.
    void dispatch(const QString &lua, const QStringList &legacy, std::function<void()> then);

    QString m_hyprctl;
    qint64 m_pid = 0;
    int m_wanted = 0;
    bool m_busy = false;
    int m_tries = 0;
};
