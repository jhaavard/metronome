#include "windowfit.h"

#include <QCoreApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QStandardPaths>
#include <QTimer>

WindowFit::WindowFit(QObject *parent, const QString &hyprctl, qint64 pid)
    : QObject(parent), m_pid(pid > 0 ? pid : QCoreApplication::applicationPid()) {
    const bool hyprland = !qEnvironmentVariableIsEmpty("HYPRLAND_INSTANCE_SIGNATURE");
    m_hyprctl = !hyprctl.isEmpty() ? hyprctl : hyprland ? QStandardPaths::findExecutable("hyprctl") : QString();
}

void WindowFit::setWidth(int width) {
    if (m_hyprctl.isEmpty() || width <= 0)
        return;
    m_wanted = width;
    m_tries = 0;
    if (!m_busy)
        fit();
}

void WindowFit::run(const QStringList &arguments, std::function<void(bool, const QByteArray &)> then) {
    auto *process = new QProcess(this);
    connect(process, &QProcess::finished, this, [process, then](int code, QProcess::ExitStatus status) {
        const QByteArray output = process->readAllStandardOutput();
        process->deleteLater();
        then(status == QProcess::NormalExit && code == 0, output);
    });
    connect(process, &QProcess::errorOccurred, this, [process, then](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            process->deleteLater();
            then(false, {});
        }
    });
    process->start(m_hyprctl, arguments);
}

void WindowFit::dispatch(const QString &lua, const QStringList &legacy, std::function<void()> then) {
    run({"dispatch", lua}, [this, legacy, then](bool ok, const QByteArray &output) {
        // hyprctl answers "ok"; an older Hyprland, not knowing the Lua
        // form, answers with an error, and gets the older one.
        if (ok && output.trimmed() == "ok") {
            then();
            return;
        }
        run(QStringList{"dispatch"} + legacy, [then](bool, const QByteArray &) { then(); });
    });
}

void WindowFit::fit() {
    m_busy = true;
    const int width = m_wanted;
    run({"-j", "clients"}, [this, width](bool ok, const QByteArray &output) {
        QJsonObject window;
        if (ok) {
            for (const QJsonValue &client : QJsonDocument::fromJson(output).array()) {
                const QJsonObject object = client.toObject();
                if (object.value("pid").toInteger() == m_pid && object.value("mapped").toBool(true)) {
                    window = object;
                    break;
                }
            }
        }
        const auto finish = [this, width] {
            m_busy = false;
            if (m_wanted != width)
                fit();
            else
                emit settled();
        };
        // Not on screen yet, as when the app has just started: asked again
        // shortly, a few times.
        if (window.isEmpty()) {
            if (ok && m_tries++ < 10) {
                QTimer::singleShot(150, this, [this] { fit(); });
                return;
            }
            finish();
            return;
        }
        const QJsonArray size = window.value("size").toArray(), at = window.value("at").toArray();
        if (!window.value("floating").toBool() || window.value("fullscreen").toInt() != 0 || size.size() != 2
            || at.size() != 2 || size[0].toInt() == width) {
            finish();
            return;
        }
        const QString address = window.value("address").toString();
        const int height = size[1].toInt();
        const int x = at[0].toInt() + (size[0].toInt() - width) / 2, y = at[1].toInt();
        const QString target = QStringLiteral("window = \"address:%1\"").arg(address);
        dispatch(QStringLiteral("hl.dsp.window.resize({ x = %1, y = %2, relative = false, %3 })").arg(width).arg(height).arg(target),
                 {"resizewindowpixel", QStringLiteral("exact %1 %2,address:%3").arg(width).arg(height).arg(address)},
                 [this, x, y, target, address, finish] {
                     dispatch(QStringLiteral("hl.dsp.window.move({ x = %1, y = %2, relative = false, %3 })").arg(x).arg(y).arg(target),
                              {"movewindowpixel", QStringLiteral("exact %1 %2,address:%3").arg(x).arg(y).arg(address)},
                              finish);
                 });
    });
}
