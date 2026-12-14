#include "views.h"

#include <QDir>

namespace Views {

QStringList names() {
    static const QStringList found = [] {
        QStringList list;
        for (const QFileInfo &file : QDir(QStringLiteral(":/qt/qml/Tempo/views")).entryInfoList({QStringLiteral("*.qml")}, QDir::Files))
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

} // namespace Views
