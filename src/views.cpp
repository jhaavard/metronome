#include "views.h"

#include <QDir>
#include <QtQml>

#include "waterline.h"

namespace Views {

QStringList names() {
    static const QStringList found = [] {
        QStringList list;
        for (const QFileInfo &file : QDir(QStringLiteral(":/views")).entryInfoList({QStringLiteral("*.qml")}, QDir::Files))
            list << file.completeBaseName();
        std::sort(list.begin(), list.end(), [](const QString &a, const QString &b) {
            return a.compare(b, Qt::CaseInsensitive) < 0;
        });
        return list;
    }();
    return found;
}

QString fallback() {
    const QStringList all = names();
    return all.contains(QStringLiteral("Tunnel")) ? QStringLiteral("Tunnel") : all.value(0);
}

void registerTypes() {
    qmlRegisterType<WaterLine>("Tempo", 1, 0, "WaterLine");
    for (const char *name : {"Scene", "BeatTimeline", "Clock"})
        qmlRegisterType(QUrl(QStringLiteral("qrc:/scene/%1.qml").arg(QLatin1String(name))), "Tempo", 1, 0, name);
}

} // namespace Views
