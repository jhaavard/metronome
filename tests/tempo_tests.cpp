#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPainterPath>
#include <QLocalServer>
#include <QLocalSocket>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QSettings>
#include <QTemporaryDir>
#include <QtTest>

#include "backend.h"
#include "glyphs.h"
#include "theme.h"
#include "translator.h"
#include "views.h"
#include <QQmlEngineExtensionPlugin>
Q_IMPORT_QML_PLUGIN(TempoPlugin)
#include "waterline.h"

namespace {

bool write(const QString &path, const QByteArray &contents) {
    QFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
}

int lines(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll().count('\n') : 0;
}

// The window's item with this objectName. What a Repeater, ListView or Loader
// makes isn't a QObject child of the window, so findChild never finds it; walk
// the items instead. Popups aren't items: find those with findChild.
QQuickItem *item(QQuickItem *from, const QString &name) {
    for (auto *child : from->childItems()) {
        if (child->objectName() == name)
            return child;
        if (auto *found = item(child, name))
            return found;
    }
    return nullptr;
}

// A hyprctl that answers with response.json beside it and counts its calls.
QString fakeHyprctl(const QString &directory) {
    const QString command = directory + "/hyprctl";
    write(command, "#!/bin/bash\necho >> '" + directory.toUtf8() + "/calls'\ncat '" + directory.toUtf8()
                       + "/response.json'\n");
    QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return command;
}

QJsonObject readCatalog(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

// The placeholders in a text, sorted: %1 to %99, and the count (%n, %Ln).
QStringList placeholders(const QString &text) {
    static const QRegularExpression placeholder("%L?(?:[1-9][0-9]?|n)");
    QStringList found;
    for (auto it = placeholder.globalMatch(text); it.hasNext();)
        found << it.next().captured();
    found.sort();
    return found;
}

// Every text the sources hand to qsTr() or tr(), and whether a call passes it
// a count. It walks the code a token at a time, so a string never hides a
// comment or the other way round, C++'s adjacent literals join, and QML's
// single quotes count. A text that isn't a literal can't be in a catalog.
QMap<QString, bool> translatables(const QString &folder, QStringList *problems) {
    QMap<QString, bool> found;
    for (QDirIterator files(folder, {"*.qml", "*.js", "*.cpp", "*.h"}, QDir::Files, QDirIterator::Subdirectories);
         files.hasNext();) {
        const QFileInfo info(files.next());
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QString code = QString::fromUtf8(file.readAll());
        qsizetype i = 0;
        auto literal = [&](QString *text) {
            const QChar quote = code[i++];
            for (; i < code.size() && code[i] != quote; ++i) {
                if (code[i] == '\\' && i + 1 < code.size()) {
                    const QChar escaped = code[++i];
                    const int digits = escaped == 'u' ? 4 : escaped == 'x' ? 2 : 0;
                    bool hex = false;
                    const ushort unit = code.mid(i + 1, digits).toUShort(&hex, 16);
                    if (digits && hex) {
                        *text += QChar(unit);
                        i += digits;
                    } else {
                        *text += escaped == 'n' ? QChar('\n') : escaped == 't' ? QChar('\t') : escaped;
                    }
                } else {
                    *text += code[i];
                }
            }
            ++i;
        };
        auto skipSpace = [&] {
            while (i < code.size() && code[i].isSpace())
                ++i;
        };
        while (i < code.size()) {
            const QChar c = code[i];
            if (code.mid(i, 2) == "//") {
                i = code.indexOf('\n', i);
                if (i < 0)
                    break;
            } else if (code.mid(i, 2) == "/*") {
                i = code.indexOf("*/", i + 2);
                if (i < 0)
                    break;
                i += 2;
            } else if (c == '"' || c == '\'') {
                QString skipped;
                literal(&skipped);
            } else if (c.isLetter() || c == '_') {
                const qsizetype start = i;
                while (i < code.size() && (code[i].isLetterOrNumber() || code[i] == '_'))
                    ++i;
                const QString word = code.mid(start, i - start);
                skipSpace();
                if ((word != "qsTr" && word != "tr") || i >= code.size() || code[i] != '(')
                    continue;
                ++i;
                skipSpace();
                if (i >= code.size() || (code[i] != '"' && code[i] != '\'')) {
                    *problems << info.fileName() + ": not a literal: " + code.mid(start, 40);
                    continue;
                }
                QString text;
                do {
                    literal(&text);
                    skipSpace();
                } while (i < code.size() && code[i] == '"');
                // The arguments after the text, to the call's closing parenthesis.
                int depth = 0, commas = 0;
                while (i < code.size()) {
                    const QChar d = code[i];
                    if (d == '"' || d == '\'') {
                        QString skipped;
                        literal(&skipped);
                        continue;
                    }
                    if (d == '(' || d == '[' || d == '{')
                        ++depth;
                    else if ((d == ')' || d == ']' || d == '}') && depth-- == 0)
                        break;
                    else if (d == ',' && depth == 0)
                        ++commas;
                    ++i;
                }
                found[text] = found.value(text) || commas >= 2;
            } else {
                ++i;
            }
        }
    }
    return found;
}

} // namespace

class TempoTests : public QObject {
    Q_OBJECT

    // Each test's settings in a file of its own, never the desktop's.
    QTemporaryDir m_settings;
    QString settingsFile() const {
        return m_settings.filePath(QString::fromLatin1(QTest::currentTestFunction()) + ".ini");
    }

private slots:
    void initTestCase() {
        QQuickStyle::setStyle("Material");
    }

    void clampsBpm() {
        Backend backend(settingsFile());
        backend.setStartBpm(10);
        QCOMPARE(backend.startBpm(), 30);
        backend.setStartBpm(400);
        QCOMPARE(backend.startBpm(), 300);
        backend.setEndBpm(20);
        QCOMPARE(backend.endBpm(), 30);
    }

    void continuousRampAtMidpoint() {
        Backend backend(settingsFile());
        backend.setStartBpm(80);
        backend.setEndBpm(120);
        backend.setBeatsPerBar(4);
        backend.setRampBars(16);
        backend.cycleRampMode(); // Off -> Continuous
        QCOMPARE(backend.rampMode(), int(Backend::Continuous));
        // Midway through 16 bars * 4 beats = 64 beats.
        QCOMPARE(tempoAt(backend.config(), 32, 0), 100.0);
        QCOMPARE(tempoAt(backend.config(), 0, 0), 80.0);
        QCOMPARE(tempoAt(backend.config(), 64, 0), 120.0);
        QCOMPARE(tempoAt(backend.config(), 100, 0), 120.0);
    }

    void continuousRampOverTime() {
        Backend backend(settingsFile());
        backend.setStartBpm(80);
        backend.setEndBpm(120);
        backend.setRampSeconds(300);
        backend.cycleRampMode(); // Continuous
        backend.toggleRampByTime();
        QVERIFY(backend.rampByTime());
        QCOMPARE(backend.rampTimeLabel(), QString("5:00"));
        QCOMPARE(tempoAt(backend.config(), 0, 0), 80.0);
        QCOMPARE(tempoAt(backend.config(), 0, 150), 100.0);
        QCOMPARE(tempoAt(backend.config(), 0, 300), 120.0);
        QCOMPARE(tempoAt(backend.config(), 0, 400), 120.0);
        QCOMPARE(rampProgress(backend.config(), 0, 150).fraction, 0.5);
        QCOMPARE(rampProgress(backend.config(), 0, 150).remaining, 150);
    }

    void toggleGlass() {
        Backend backend(settingsFile());
        QVERIFY(backend.glass());
        backend.toggleGlass();
        QVERIFY(!backend.glass());
    }

    void stepRampAdvancesEveryNBars() {
        Backend backend(settingsFile());
        backend.setStartBpm(80);
        backend.setEndBpm(120);
        backend.setBeatsPerBar(4);
        backend.setStepBpm(2);
        backend.setBarsPerStep(4);
        backend.cycleRampMode();
        backend.cycleRampMode(); // Continuous -> Step
        QCOMPARE(backend.rampMode(), int(Backend::Step));
        // 0 completed bars -> 80; after 4 bars (16 beats) -> +2.
        QCOMPARE(tempoAt(backend.config(), 0, 0), 80.0);
        QCOMPARE(tempoAt(backend.config(), 15, 0), 80.0);
        QCOMPARE(tempoAt(backend.config(), 16, 0), 82.0);
        QCOMPARE(tempoAt(backend.config(), 32, 0), 84.0);
        // 20 steps of 4 bars reach the end, and stay there.
        QCOMPARE(tempoAt(backend.config(), 20 * 16, 0), 120.0);
        QCOMPARE(tempoAt(backend.config(), 100 * 16, 0), 120.0);
        QCOMPARE(rampProgress(backend.config(), 0, 0).remaining, 80);
    }

    void stepSizeCanChangeAndOvershootStopsAtTheEnd() {
        Backend backend(settingsFile());
        backend.setStartBpm(100);
        backend.setEndBpm(90);
        backend.cycleRampMode();
        backend.cycleRampMode(); // Step
        backend.toggleRampByTime();
        backend.setStepSeconds(10);
        backend.nudgeStepBpm(2);
        QCOMPARE(backend.stepBpm(), 4);
        QCOMPARE(tempoAt(backend.config(), 0, 9.9), 100.0);
        QCOMPARE(tempoAt(backend.config(), 0, 10), 96.0);
        QCOMPARE(tempoAt(backend.config(), 0, 20), 92.0);
        QCOMPARE(tempoAt(backend.config(), 0, 30), 90.0);
        // Three steps (the last one short) of ten seconds.
        QCOMPARE(rampProgress(backend.config(), 0, 0).remaining, 30);
    }

    void beatClockFollowsTheTempo() {
        // At 1000 ticks a second, 120 BPM is a beat every 500 ticks.
        RampConfig config;
        config.startBpm = 120;
        BeatClock clock(1000, 0);
        QList<int> onsets;
        for (int tick = 0; tick < 2000; ++tick)
            if (clock.tick(config) == BeatClock::Beat)
                onsets << tick;
        QCOMPARE(onsets, (QList<int>{0, 500, 1000, 1500}));
    }

    void beatClockRestartsTheRampOnAModeChange() {
        RampConfig config;
        config.startBpm = 60;
        config.endBpm = 120;
        config.rampBars = 1;
        BeatClock clock(1000, 0);
        for (int tick = 0; tick < 3000; ++tick)
            clock.tick(config);
        QCOMPARE(clock.beats(), 3);
        // Gradual from here: the next beat is the ramp's first, at the start tempo.
        config.mode = Backend::Continuous;
        QVERIFY(clock.tick(config));
        QCOMPARE(clock.beatsIntoRamp(), 0);
        // So it lasts a whole beat at 60 BPM before the next one.
        int ticks = 1;
        while (!clock.tick(config))
            ++ticks;
        QCOMPARE(ticks, 1000);
        QCOMPARE(clock.beatsIntoRamp(), 1);
    }

    void beatClockSubdividesEvenly() {
        RampConfig config;
        config.startBpm = 60;
        config.subdivision = 4;
        BeatClock clock(1000, 0);
        QList<int> beats, subdivisions;
        for (int tick = 0; tick < 2000; ++tick) {
            const BeatClock::Event event = clock.tick(config);
            if (event == BeatClock::Beat)
                beats << tick;
            else if (event == BeatClock::Subdivision)
                subdivisions << tick;
        }
        QCOMPARE(beats, (QList<int>{0, 1000}));
        QCOMPARE(subdivisions, (QList<int>{250, 500, 750, 1250, 1500, 1750}));
    }

    void tapSetsTheStartTempo() {
        Backend backend(settingsFile());
        backend.tapAt(1000);
        QCOMPARE(backend.startBpm(), 80);
        backend.tapAt(1500);
        QCOMPARE(backend.startBpm(), 120);
        backend.tapAt(2000);
        backend.tapAt(2520);
        // The average of the gaps: 1520 ms over 3.
        QCOMPARE(backend.startBpm(), 118);
        // After a pause the count starts again.
        backend.tapAt(6000);
        backend.tapAt(7000);
        QCOMPARE(backend.startBpm(), 60);
    }

    // The Drops water stays calm under a minute of landings and frames of
    // uneven length (uneven steps once fed it energy until it blew up), and
    // settles once they stop.
    void waterStaysBoundedAndSettles() {
        WaterLine water;
        water.setZoom(1.3);
        water.setWidth(1400);
        water.setHeight(40);
        QRandomGenerator random(1);
        const auto highest = [&] {
            double most = 0;
            for (int x = 0; x <= 1400; x += 2)
                most = std::max(most, std::abs(water.levelAt(x)));
            return most;
        };
        for (int frame = 0; frame < 3600; ++frame) {
            if (frame % 11 == 0)
                water.push(400 + random.bounded(600), 1.4);
            if (frame % 3 == 0)
                water.push(400 + random.bounded(600), 0.12);
            water.flow((5 + random.bounded(30)) / 1000.0);
            if (frame % 60 == 0) {
                const double most = highest();
                QVERIFY2(std::isfinite(most) && most < 40, qPrintable(QString::number(most)));
            }
        }
        for (int frame = 0; frame < 60 * 30 && water.stirring(); ++frame)
            water.flow(1.0 / 60);
        QVERIFY(!water.stirring());
        QVERIFY(highest() < 0.05);
    }

    // The views are the files in src/views, found as the app starts and
    // gone through in alphabetical order; the Tunnel is the usual one.
    // Zen was called Blank: a view saved by that name shows Zen.
    void blankIsNowZen() {
        const QString file = settingsFile();
        {
            QSettings stored(file, QSettings::IniFormat);
            stored.setValue("current/view", "Blank");
        }
        Backend backend(file);
        QCOMPARE(backend.view(), QString("Zen"));
    }

    // Heartbeat was called Trace: a view saved by that name shows Heartbeat.
    void traceIsNowHeartbeat() {
        const QString file = settingsFile();
        {
            QSettings stored(file, QSettings::IniFormat);
            stored.setValue("current/view", "Trace");
        }
        Backend backend(file);
        QCOMPARE(backend.view(), QString("Heartbeat"));
    }

    // Every shader the QML names is built into the app: a missing one
    // draws nothing, and says nothing where the tests run.
    void everyShaderNamedIsBuiltIn() {
        static const QRegularExpression named("(?:fragment|vertex)Shader:\\s*\"(qrc:/[^\"]+)\"");
        int found = 0;
        for (QDirIterator it(":/qt/qml/Tempo", {"*.qml"}, QDir::Files, QDirIterator::Subdirectories); it.hasNext();) {
            QFile file(it.next());
            QVERIFY(file.open(QIODevice::ReadOnly));
            const QString text = QString::fromUtf8(file.readAll());
            for (auto match = named.globalMatch(text); match.hasNext();) {
                const QString path = match.next().captured(1).mid(3);
                QVERIFY2(QFile::exists(path), qPrintable(file.fileName() + " names " + path));
                ++found;
            }
        }
        QVERIFY(found > 0);
    }

    void viewsAreFoundFromTheirFiles() {
        const QStringList views = Views::names();
        QVERIFY(views.size() >= 2);
        QVERIFY(views.contains("Tunnel"));
        QCOMPARE(Views::fallback(), QString("Tunnel"));
        // Zen, which draws nothing, comes last: straight after the Tunnel.
        QCOMPARE(views.last(), QString("Zen"));
        QStringList sorted = views;
        std::sort(sorted.begin(), sorted.end(), [](const QString &a, const QString &b) {
            return a.compare(b, Qt::CaseInsensitive) < 0;
        });
        QCOMPARE(views, sorted);
        for (const QString &name : views)
            QVERIFY(QFile::exists(":/qt/qml/Tempo/views/" + name + ".qml"));
    }

    // The view was once kept by its number, in a list that has since
    // changed: a view still here is found by name, one gone falls back to
    // the usual one, and so does a name that is no longer a view.
    void anOldViewNumberCarriesOver() {
        for (const auto &[number, view] : {std::pair{12, "Tunnel"}, std::pair{6, "Drops"}, std::pair{7, "Heartbeat"}, std::pair{0, "Tunnel"},
                                           std::pair{3, "Tunnel"}, std::pair{5, "Tunnel"}, std::pair{8, "Tunnel"}}) {
            QFile::remove(settingsFile());
            {
                QSettings stored(settingsFile(), QSettings::IniFormat);
                stored.setValue("current/visualization", number);
            }
            Backend backend(settingsFile());
            QCOMPARE(backend.view(), QString(view));
            backend.cycleView();
            backend.cycleView();
        }
        QFile::remove(settingsFile());
        {
            QSettings stored(settingsFile(), QSettings::IniFormat);
            stored.setValue("current/view", "Baton");
        }
        QCOMPARE(Backend(settingsFile()).view(), QString("Tunnel"));
        {
            Backend backend(settingsFile());
            backend.cycleView();
        }
        // Now kept by name.
        QSettings stored(settingsFile(), QSettings::IniFormat);
        QVERIFY(stored.contains("current/view"));
        QVERIFY(!stored.contains("current/visualization"));
    }

    void beatsCycleAndAreKept() {
        {
            Backend backend(settingsFile());
            QCOMPARE(backend.accents(), 1);
            // Normal, accented, silent, normal again.
            backend.cycleBeat(2);
            QCOMPARE(backend.accents(), 0b101);
            backend.cycleBeat(0);
            QCOMPARE(backend.accents(), 0b100);
            QCOMPARE(backend.silentBeats(), 0b001);
            backend.cycleBeat(1);
            backend.cycleBeat(1);
            backend.cycleBeat(1);
            QCOMPARE(backend.silentBeats(), 0b001);
            backend.cycleGap();
            backend.cycleGap();
            backend.toggleMute();
            backend.cycleSubdivision();
            QCOMPARE(backend.subdivision(), 2);
            backend.nudgeVolume(50);
            QCOMPARE(backend.volume(), 100);
            backend.cycleView();
            backend.cycleView();
            backend.nudgeVisualOffset(-15);
            backend.savePreset(0);
        }
        Backend backend(settingsFile());
        QCOMPARE(backend.accents(), 0b100);
        QCOMPARE(backend.subdivision(), 2);
        QCOMPARE(backend.volume(), 100);
        // Two on from the Tunnel, the usual one.
        const QStringList views = Views::names();
        QCOMPARE(backend.view(), views.value((views.indexOf("Tunnel") + 2) % views.size()));
        QCOMPARE(backend.visualOffset(), -15);
        QCOMPARE(backend.silentBeats(), 0b001);
        QCOMPARE(backend.gapPlay(), 2);
        QCOMPARE(backend.gapMute(), 2);
        QVERIFY(backend.muted());
        backend.cycleBeat(0);
        backend.setSubdivision(1);
        backend.loadPreset(0);
        QCOMPARE(backend.accents(), 0b100);
        QCOMPARE(backend.subdivision(), 2);
    }

    void gapBarsAreSilent() {
        RampConfig config;
        config.startBpm = 60;
        config.beatsPerBar = 2;
        config.gapPlay = 2;
        config.gapMute = 1;
        BeatClock clock(1000, 0);
        QList<bool> silent;
        for (int tick = 0; tick < 14000; ++tick)
            if (clock.tick(config) == BeatClock::Beat && clock.beatInBar() == 0)
                silent << clock.silentBar();
        // Two bars on and one off.
        QCOMPARE(silent, (QList<bool>{false, false, true, false, false, true, false}));
    }

    void presetsAreAListThatGrowsAndShrinks() {
        QTemporaryDir dir;
        const QString file = dir.filePath("presets.conf");
        const auto tempos = [](const Backend &backend) {
            QList<int> list;
            for (int i = 0; i < backend.presetCount(); ++i)
                list << backend.preset(i).value("startBpm").toInt();
            return list;
        };
        {
            Backend backend(file);
            QCOMPARE(backend.presetCount(), 0);
            for (int bpm : {60, 70, 80, 90}) {
                backend.setStartBpm(bpm);
                backend.savePreset(8); // past the last, it is added after it
            }
            QCOMPARE(tempos(backend), (QList<int>{60, 70, 80, 90}));
            backend.deletePreset(1);
            QCOMPARE(tempos(backend), (QList<int>{60, 80, 90}));
            backend.setStartBpm(100);
            backend.savePreset(0);
        }
        Backend backend(file);
        QCOMPARE(tempos(backend), (QList<int>{100, 80, 90}));
        QVERIFY(!backend.preset(0).contains("name"));
        // Nine at the most.
        for (int i = 0; i < 12; ++i) {
            backend.setStartBpm(110 + i);
            backend.savePreset(backend.presetCount());
        }
        QCOMPARE(backend.presetCount(), 9);
        QCOMPARE(backend.preset(8).value("startBpm").toInt(), 115);
    }

    // Presets were kept in fixed slots up to 0.2.0.
    void presetsInOldSlotsCloseUp() {
        QTemporaryDir dir;
        const QString file = dir.filePath("presets.conf");
        {
            QSettings old(file, QSettings::IniFormat);
            for (int slot : {2, 5, 9}) {
                old.setValue(QString("presets/%1/saved").arg(slot), true);
                old.setValue(QString("presets/%1/startBpm").arg(slot), 60 + slot);
            }
        }
        {
            Backend backend(file);
            QCOMPARE(backend.presetCount(), 3);
            backend.deletePreset(0);
        }
        Backend backend(file);
        QCOMPARE(backend.presetCount(), 2);
        QCOMPARE(backend.preset(0).value("startBpm").toInt(), 65);
        QCOMPARE(backend.preset(1).value("startBpm").toInt(), 69);
    }

    void presetsDeletedOrReplacedComeBack() {
        QTemporaryDir dir;
        Backend backend(dir.filePath("presets.conf"));
        const auto tempo = [&](int slot) { return backend.preset(slot).value("startBpm").toInt(); };
        for (int bpm : {60, 70, 80}) {
            backend.setStartBpm(bpm);
            backend.savePreset(backend.presetCount());
        }
        QCOMPARE(backend.undoSlot(), -1);
        // One replaced and two deleted come back one by one, where they were.
        backend.setStartBpm(90);
        backend.savePreset(1);
        backend.savePreset(1); // the same again changes nothing
        backend.deletePreset(0);
        backend.deletePreset(0);
        QCOMPARE(backend.presetCount(), 1);
        QVERIFY(backend.undoIsDelete());
        backend.undoPreset();
        backend.undoPreset();
        QCOMPARE(tempo(0), 60);
        QCOMPARE(tempo(1), 90);
        QVERIFY(!backend.undoIsDelete());
        backend.undoPreset();
        QCOMPARE(tempo(1), 70);
        QCOMPARE(tempo(2), 80);
        QCOMPARE(backend.undoSlot(), -1);

        // One deleted comes back among those added since, while there is room.
        backend.deletePreset(0);
        for (int i = 0; i < 6; ++i) {
            backend.setStartBpm(100 + i);
            backend.savePreset(backend.presetCount());
        }
        QCOMPARE(backend.undoSlot(), 0);
        backend.undoPreset();
        QCOMPARE(backend.presetCount(), 9);
        QCOMPARE(tempo(0), 60);
        backend.deletePreset(0);
        backend.setStartBpm(120);
        backend.savePreset(8);
        QCOMPARE(backend.presetCount(), 9);
        QCOMPARE(backend.undoSlot(), -1);
    }

    void gapCycles() {
        Backend backend(settingsFile());
        QList<int> play;
        for (int i = 0; i < 4; ++i) {
            backend.cycleGap();
            play << backend.gapPlay();
        }
        QCOMPARE(play, (QList<int>{1, 2, 4, 0}));
        backend.nudgeGapMute(3);
        QCOMPARE(backend.gapPlay(), 1);
        QCOMPARE(backend.gapMute(), 3);
        backend.nudgeGapMute(-3);
        QCOMPARE(backend.gapPlay(), 0);
    }

    void aNewBarLengthStartsABarOnTheNextBeat() {
        RampConfig config;
        config.startBpm = 60;
        BeatClock clock(1000, 0);
        QList<int> beats;
        for (int tick = 0; tick < 9000; ++tick) {
            // Down to three beats a bar halfway through the first bar: the
            // next beat is beat 1 of a bar of three.
            if (tick == 1500)
                config.beatsPerBar = 3;
            if (clock.tick(config) == BeatClock::Beat)
                beats << clock.beatInBar();
        }
        QCOMPARE(beats, (QList<int>{0, 1, 0, 1, 2, 0, 1, 2, 0}));
        QCOMPARE(clock.bars(), 4);
    }

    void aLoopingRampStartsAgain() {
        RampConfig config;
        config.startBpm = 60;
        config.endBpm = 120;
        config.mode = Backend::Continuous;
        config.beatsPerBar = 2;
        config.rampBars = 1;
        config.rampEnd = Backend::Loop;
        BeatClock clock(1000, 0);
        QList<int> intoRamp;
        for (int tick = 0; tick < 4000; ++tick)
            if (clock.tick(config) == BeatClock::Beat)
                intoRamp << clock.beatsIntoRamp();
        // Two beats of ramp, then from the start again.
        QCOMPARE(intoRamp.mid(0, 5), (QList<int>{0, 1, 0, 1, 0}));
    }

    void aRampCanStopAtItsEnd() {
        Backend backend(settingsFile());
        backend.setStartBpm(300);
        backend.setEndBpm(300);
        backend.setBeatsPerBar(1);
        backend.setRampBars(2);
        backend.setRampMode(Backend::Continuous);
        backend.cycleRampEnd();
        backend.cycleRampEnd();
        QCOMPARE(backend.rampEnd(), int(Backend::StopAtEnd));
        QSignalSpy finished(&backend, &Backend::rampFinished);
        backend.togglePlay();
        QTRY_VERIFY(!backend.playing());
        QCOMPARE(finished.count(), 1);
    }

    void practiceTimerLengthsAreKept() {
        {
            Backend backend(settingsFile());
            QCOMPARE(backend.practiceMinutes(), 0);
            QCOMPARE(backend.practiceRemaining(), 0);
            backend.cyclePracticeMinutes();
            QCOMPARE(backend.practiceMinutes(), 5);
            backend.nudgePracticeMinutes(3);
            QCOMPARE(backend.practiceMinutes(), 8);
            // From a length between them, C goes on to the next one.
            backend.cyclePracticeMinutes();
            QCOMPARE(backend.practiceMinutes(), 10);
            for (int i = 0; i < 5; ++i)
                backend.cyclePracticeMinutes();
            QCOMPARE(backend.practiceMinutes(), 60);
            backend.cyclePracticeMinutes();
            QCOMPARE(backend.practiceMinutes(), 0);
            backend.nudgePracticeMinutes(-1);
            QCOMPARE(backend.practiceMinutes(), 0);
            backend.setPracticeMinutes(20);
            QCOMPARE(backend.practiceRemaining(), 20 * 60);
        }
        Backend backend(settingsFile());
        QCOMPARE(backend.practiceMinutes(), 20);
        QCOMPARE(backend.practiceRemaining(), 20 * 60);
    }

    void practiceTimerCountsOnlyWhilePlaying() {
        Backend backend(settingsFile());
        backend.setPracticeMinutes(2);
        QSignalSpy finished(&backend, &Backend::practiceFinished);
        // Stopped, nothing counts.
        backend.spendPractice(30000);
        QCOMPARE(backend.practiceRemaining(), 120);
        backend.togglePlay();
        backend.spendPractice(30000);
        QVERIFY(backend.practiceRemaining() <= 90 && backend.practiceRemaining() > 85);
        // A pause keeps what is left.
        backend.stop();
        const int left = backend.practiceRemaining();
        backend.togglePlay();
        QVERIFY(backend.practiceRemaining() >= left - 1);
        // At the end the clicks stop, and the next practice is ready.
        backend.spendPractice(90000);
        QVERIFY(!backend.playing());
        QCOMPARE(finished.count(), 1);
        QCOMPARE(backend.practiceRemaining(), 120);
        // A new length, or a restart, starts from the whole of it.
        backend.togglePlay();
        backend.spendPractice(30000);
        backend.restartPractice();
        QCOMPARE(backend.practiceRemaining(), 120);
        backend.stop();
        // Off, it never ends a practice.
        backend.setPracticeMinutes(0);
        backend.togglePlay();
        backend.spendPractice(3600000);
        QVERIFY(backend.playing());
        QCOMPARE(finished.count(), 1);
        backend.stop();
    }

    void practiceTimerRunsOutInRealTime() {
        Backend backend(settingsFile());
        backend.setPracticeMinutes(1);
        backend.togglePlay();
        QTRY_VERIFY(backend.practiceRemaining() < 60);
        backend.spendPractice(59000);
        QTRY_VERIFY(!backend.playing());
    }

    void theBellRingsSoftlyAndFades() {
        const int rate = 48000;
        const QList<float> bell = bellSound(rate);
        // A few seconds long.
        QVERIFY(bell.size() >= 4 * rate && bell.size() <= 10 * rate);
        float peak = 0;
        for (float sample : bell)
            peak = std::max(peak, std::abs(sample));
        // No louder than a click, and no harder than a soft strike: the
        // first samples rise from nothing.
        QVERIFY(peak > 0.4f && peak <= 0.56f);
        QVERIFY(std::abs(bell.first()) < 0.01f);
        QVERIFY(std::abs(bell.at(rate / 2000)) < peak);
        // Still ringing after two seconds, and gone at the end.
        float later = 0;
        for (qsizetype i = 2 * rate; i < 2 * rate + rate / 10; ++i)
            later = std::max(later, std::abs(bell.at(i)));
        QVERIFY(later > 0.05f);
        QVERIFY(std::abs(bell.last()) < 0.001f);
    }

    void theBallRestsOnTheInk() {
        // As the Bounce draws them: bold, centred by their outline.
        QFont font;
        font.setPixelSize(80);
        font.setWeight(QFont::Bold);
        Glyphs glyphs;
        // Round, and squashed as the ball lands.
        for (const auto &[rx, ry] : {std::pair<qreal, qreal>{10, 10}, std::pair<qreal, qreal>{12.5, 7}}) {
            for (int number = 1; number <= 12; ++number) {
                const QString text = QString::number(number);
                QPainterPath path;
                path.addText(0, 0, font, text);
                const QRectF bounds = path.boundingRect();
                path.translate(-bounds.center());
                const QVariantMap rest = glyphs.ballRest(text, font, rx, ry);
                const qreal rise = rest.value("rise").toReal();
                const qreal offset = rest.value("offset").toReal();
                QVERIFY2(rise <= bounds.height() / 2 + 0.01 && rise >= bounds.height() / 2 - 2 * ry, qPrintable(text));
                QVERIFY(std::abs(offset) <= rx);
                // Resting there, the ball touches the ink without sinking in.
                const QPointF centre(0, -rise - ry);
                const auto ball = [&](qreal grow) {
                    QPainterPath shape;
                    shape.addEllipse(centre, rx + grow, ry + grow);
                    return shape;
                };
                QVERIFY2(path.intersected(ball(-0.5)).isEmpty(), qPrintable(text));
                QVERIFY2(!path.intersected(ball(1)).isEmpty(), qPrintable(text));
            }
        }
        // A flat top is touched at its middle.
        QVERIFY(std::abs(glyphs.ballRest("7", font, 10, 10).value("offset").toReal()) < 1);
    }

    void tapsAreCounted() {
        Backend backend(settingsFile());
        QSignalSpy taps(&backend, &Backend::tapped);
        backend.tapAt(0);
        backend.tapAt(500);
        backend.tapAt(1000);
        backend.tapAt(5000);
        QCOMPARE(taps.count(), 4);
        QCOMPARE(taps.at(2).at(0).toInt(), 3);
        QCOMPARE(taps.at(3).at(0).toInt(), 1);
    }

    void settingsAreKept() {
        {
            Backend backend(settingsFile());
            backend.setStartBpm(97);
            backend.cycleRampMode();
            backend.toggleGlass();
        }
        Backend backend(settingsFile());
        QCOMPARE(backend.startBpm(), 97);
        QCOMPARE(backend.bpm(), 97.0);
        QCOMPARE(backend.rampMode(), int(Backend::Continuous));
        QVERIFY(!backend.glass());
    }

    void beatsAdvanceWithoutAudio() {
        // Offscreen has no audio, so the silent clock keeps time.
        Backend backend(settingsFile());
        backend.setStartBpm(300);
        QSignalSpy pulses(&backend, &Backend::pulseChanged);
        backend.togglePlay();
        QTRY_VERIFY(pulses.count() >= 3);
        QVERIFY(backend.beat() > 1);
        backend.stop();
    }

    void togglePlayAndStop() {
        Backend backend(settingsFile());
        QVERIFY(!backend.playing());
        backend.togglePlay();
        QVERIFY(backend.playing());
        QCOMPARE(backend.beat(), 1);
        QCOMPARE(backend.bar(), 1);
        backend.stop();
        QVERIFY(!backend.playing());
        QCOMPARE(backend.beat(), 1);
    }

    // Whatever the theme's colours, plain or as glass, the text, the beat
    // dots, the accent and the warning read against what is behind them:
    // each at least its contrast, or as much as the theme's text has.
    void everyThemeStaysLegible() {
        const auto mix = [](const QColor &a, const QColor &b, double s) {
            return QColor::fromRgbF(float(a.redF() * s + b.redF() * (1 - s)), float(a.greenF() * s + b.greenF() * (1 - s)),
                                    float(a.blueF() * s + b.blueF() * (1 - s)));
        };
        QRandomGenerator random(7);
        const auto any = [&] { return QColor::fromRgb(random.bounded(256), random.bounded(256), random.bounded(256)); };
        int themes = 0;
        while (themes < 400) {
            const QColor background = any(), foreground = any(), accent = any(), red = any();
            // A theme's text stands well clear of its background.
            if (Theme::contrast(foreground, background) < 4)
                continue;
            ++themes;
            for (bool glass : {false, true}) {
                const Theme::Legibility l = Theme::legibility(background, foreground, accent, red, glass);
                const QColor behind = l.behind;
                QVERIFY(l.glassOpacity >= 0.72 && l.glassOpacity <= 1);
                QCOMPARE(behind == background, !glass || l.glassOpacity >= 1);
                const double most = Theme::contrast(foreground, behind);
                const auto reads = [&](const QColor &colour, double strength, double need) {
                    return Theme::contrast(mix(colour, behind, strength), behind) + 0.02 >= need;
                };
                QVERIFY(l.inkHigh >= 0.95 && reads(foreground, l.inkHigh, std::min(7.0, most)));
                QVERIFY(l.inkMid >= 0.65 && reads(foreground, l.inkMid, std::min(5.5, most)));
                QVERIFY(l.inkLow >= 0.4 && reads(foreground, l.inkLow, std::min(4.5, most)));
                QVERIFY(l.inkDot >= 0.3 && reads(foreground, l.inkDot, std::min(3.0, most)));
                QVERIFY(l.inkHigh >= l.inkMid && l.inkMid >= l.inkLow && l.inkLow >= l.inkDot);
                QVERIFY(reads(l.accent, 1, 3));
                QVERIFY(reads(l.accent, l.accentDot, 3));
                QVERIFY(reads(l.warning, 1, 4.5));
                const QColor heading = Theme::headingColor({any(), any(), any()}, l.accent, foreground, behind);
                QVERIFY(reads(heading, 1, 3));
                // A colour that reads already is left as it is.
                if (Theme::contrast(accent, behind) >= 3)
                    QCOMPARE(l.accent, accent);
            }
        }
    }

    void headingsStandApart() {
        const QColor behind("#101010"), text("#eeeeee"), orange("#ffa060"), teal("#60c0b0"), blue("#80a0ff");
        // The first choice that differs from the accent and the text.
        QCOMPARE(Theme::headingColor({teal, blue}, orange, text, behind), teal);
        QCOMPARE(Theme::headingColor({teal, blue}, teal, text, behind), blue);
        QCOMPARE(Theme::headingColor({text, blue}, orange, text, behind), blue);
        // With none to choose from, the accent.
        QCOMPARE(Theme::headingColor({}, orange, text, behind), orange);
        // Never a red, which warns, even one a theme calls yellow.
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(write(dir.filePath("theme/colors.toml"),
                      "background = \"#121212\"\nforeground = \"#bebebe\"\naccent = \"#e68e0d\"\nred = \"#D35F5F\"\n"
                      "yellow = \"#b91c1c\"\ngreen = \"#FFC107\"\ncyan = \"#bebebe\"\nblue = \"#e68e0d\"\nmagenta = \"#D35F5F\"\n"));
        const Theme theme(dir.path());
        QCOMPARE(theme.heading(), QColor("#FFC107"));
    }

    void themeFallsBack() {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QColor("black"));
        QVERIFY(!theme.light());
        QCOMPARE(theme.radius(), 0);
    }

    void themeReadsThePalette() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(write(dir.path() + "/theme/colors.toml", "mode = \"light\"\n"
                                                         "theme_type = \"dark\"\n"
                                                         "accent = \"#112233\"\n"
                                                         "bg = #fafafa # paper\n"
                                                         "foreground = '#202020'\n"
                                                         "color1 = \"#aa0000\"\n"));

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#112233"));
        QCOMPARE(theme.accentForeground(), QColor("white"));
        QCOMPARE(theme.background(), QColor("#fafafa"));
        QCOMPARE(theme.foreground(), QColor("#202020"));
        QCOMPARE(theme.colors().value("red").value<QColor>(), QColor("#aa0000"));
        QVERIFY(theme.light());
    }

    void themeAsksHyprlandAgainOnlyWhenItReloads() {
        // The fake Hyprland lives outside the theme directory, whose changes
        // the Theme also follows.
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));

        // Once on start, and once more when the event socket connects.
        Theme theme(dir.path(), nullptr, command, events.fullServerName());
        QTRY_VERIFY(events.hasPendingConnections());
        QLocalSocket *hyprland = events.nextPendingConnection();
        QTRY_COMPARE(lines(hypr.filePath("calls")), 2);
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":10}"));
        QTest::qWait(300);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        // Events arrive in pieces; only a whole configreloaded line counts.
        hyprland->write("activewindow>>kitty,~\nconfigrel");
        hyprland->flush();
        QTest::qWait(100);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        hyprland->write("oaded>>\n");
        QTRY_COMPARE(theme.radius(), 10);
        QCOMPARE(lines(hypr.filePath("calls")), 3);
    }

    void themeReachesHyprlandOnceItListens() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        Theme theme(dir.path(), nullptr, command, hypr.filePath("events.sock"));
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":8}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));
        QTRY_VERIFY_WITH_TIMEOUT(events.hasPendingConnections(), 5000);
        QTRY_COMPARE(theme.radius(), 8);
    }

    void translatorFallsBackToEnglish() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void translatorFollowsTheLanguageFile() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "pt-BR\n"));
        QVERIFY(write(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})"));
        QVERIFY(write(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorSeesAFirstPick() {
        // Before the first pick there is no ~/.config/omarchy to watch.
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/da.json", R"({"Save": "Gem"})"));
        Translator translator(dir.path() + "/omarchy/language", dir.path());
        QVERIFY(QDir(dir.path()).mkpath("omarchy"));
        QVERIFY(write(dir.path() + "/omarchy/language", "da\n"));
        QTRY_COMPARE(translator.translate("Main", "Save"), QString("Gem"));
    }

    void translatorPicksPluralForms() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "ru\n"));
        QVERIFY(write(dir.path() + "/en.json", R"({"%n clips": {"one": "%n clip", "other": "%n clips"},
                                                   "%n files": {"one": "%n file", "other": "%n files"}})"));
        QVERIFY(write(dir.path() + "/ru.json", R"({"%n clips": {"one": "%n клип", "few": "%n клипа", "many": "%n клипов", "other": "%n клипа"}})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 21), QString("%n клип"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 22), QString("%n клипа"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 25), QString("%n клипов"));
        // An untranslated counted string falls back to English, with English rules.
        QCOMPARE(translator.translate("Main", "%n files", nullptr, 21), QString("%n files"));
    }

    void englishCatalogListsEveryString() {
        // en.json is what translators work from: every text the sources
        // translate is in it, as itself or, when counted, as its English
        // plural forms, and nothing else is.
        const QString sources = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        QStringList problems;
        const QMap<QString, bool> used = translatables(sources, &problems);
        const QJsonObject english = readCatalog(sources + "/i18n/en.json");
        for (auto it = used.begin(); it != used.end(); ++it) {
            const QJsonValue value = english.value(it.key());
            if (value.isUndefined())
                problems << "missing from en.json: " + it.key();
            else if (it.value() && (value.toObject().keys() != QStringList{"one", "other"}
                                    || value.toObject().value("other").toString() != it.key()))
                problems << "counted, so needs its one and other forms: " + it.key();
            else if (!it.value() && value.toString() != it.key())
                problems << "should be itself: " + it.key();
        }
        for (const QString &key : english.keys())
            if (!used.contains(key))
                problems << "in en.json but no source translates it: " + key;
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void catalogsMatchTheEnglishOne() {
        // A catalog may lack a string (it shows in English meanwhile), but what
        // it has translates something in en.json, with the same placeholders,
        // and a counted string has every form its language uses.
        const QString folder = QFileInfo(QFINDTESTDATA("../src/i18n/en.json")).absolutePath();
        const QJsonObject english = readCatalog(folder + "/en.json");
        QStringList problems;
        for (const QFileInfo &file : QDir(folder).entryInfoList({"*.json"}, QDir::Files)) {
            const QString code = file.completeBaseName();
            const QJsonObject catalog = readCatalog(file.filePath());
            if (catalog.isEmpty())
                problems << code + ": not a JSON object, or empty";
            // Some languages reach a form only at a million ("many" in French).
            QSet<QString> categories{"other", Translator::pluralCategory(code, 1000000)};
            for (long long n = 0; n <= 1000; ++n)
                categories << Translator::pluralCategory(code, n);
            for (auto it = catalog.begin(); it != catalog.end(); ++it) {
                const QString where = code + ": " + it.key() + ": ";
                const QJsonValue source = english.value(it.key());
                if (source.isUndefined()) {
                    problems << where + "not in en.json";
                } else if (source.isString()) {
                    if (!it.value().isString() || it.value().toString().isEmpty())
                        problems << where + "needs a translation";
                    else if (placeholders(it.value().toString()) != placeholders(it.key()))
                        problems << where + "has other placeholders than the English";
                } else {
                    const QJsonObject forms = it.value().toObject();
                    const QStringList wanted = placeholders(source.toObject().value("other").toString());
                    for (const QString &category : categories)
                        if (forms.value(category).toString().isEmpty())
                            problems << where + "needs its " + category + " form";
                    // A form other than "other" may say its number in words.
                    for (auto form = forms.begin(); form != forms.end(); ++form) {
                        const QStringList has = placeholders(form.value().toString());
                        QStringList needed = wanted;
                        if (form.key() != "other")
                            needed.removeIf([&](const QString &p) { return p.endsWith('n') && !has.contains(p); });
                        if (has != needed)
                            problems << where + form.key() + " has other placeholders than the English";
                    }
                }
            }
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    // Each output delays its sound by its own amount, so the visual sync
    // set on one is kept for it, comes back when the clicks return to it,
    // and is saved; an output never set takes the setting from before.
    void visualSyncIsKeptForEachOutput() {
        const QString file = settingsFile();
        {
            Backend backend(file);
            QSignalSpy switched(&backend, &Backend::outputChanged);
            backend.useOutput("bluez_output.1", "JBL Charge 5");
            QCOMPARE(switched.count(), 0);
            backend.nudgeVisualOffset(30);
            QCOMPARE(backend.visualOffset(), 30);

            backend.useOutput("hdmi-stereo", "Screen");
            QCOMPARE(switched.count(), 1);
            QCOMPARE(backend.outputName(), QString("Screen"));
            QCOMPARE(backend.visualOffset(), 0);
            backend.nudgeVisualOffset(-45);

            backend.useOutput("bluez_output.1", "JBL Charge 5");
            QCOMPARE(backend.visualOffset(), 30);
        } // Saved as it closes.
        Backend backend(file);
        backend.useOutput("hdmi-stereo", "Screen");
        QCOMPARE(backend.visualOffset(), -45);
        backend.useOutput("bluez_output.1", "JBL Charge 5");
        QCOMPARE(backend.visualOffset(), 30);
        backend.useOutput("usb", "Headphones");
        QCOMPARE(backend.visualOffset(), 0);
    }

    // On an output with a volume of its own to set, the volume is that one,
    // and the clicks' own comes back after it, and is what is saved.
    void theVolumeIsTheSpeakersOwn() {
        const QString file = settingsFile();
        {
            Backend backend(file);
            backend.setVolume(80);
            QSignalSpy told(&backend, &Backend::volumeSet);
            backend.setSpeaker(10, false);
            QCOMPARE(backend.volume(), 10);
            QCOMPARE(told.count(), 0);
            backend.nudgeVolume(5);
            QCOMPARE(backend.volume(), 15);
            QCOMPARE(told.count(), 1);
            // Muted by the speaker, one press is heard again.
            backend.setSpeaker(15, true);
            QVERIFY(backend.muted());
            backend.toggleMute();
            QVERIFY(!backend.muted());
            // Turned past 100% elsewhere, it only comes down.
            backend.setSpeaker(120, false);
            backend.nudgeVolume(5);
            QCOMPARE(backend.volume(), 120);
            backend.nudgeVolume(-5);
            QCOMPARE(backend.volume(), 115);
        }
        Backend backend(file);
        QCOMPARE(backend.volume(), 80);
        backend.setSpeaker(30, false);
        backend.setSpeaker(-1, false);
        QCOMPARE(backend.volume(), 80);
        QVERIFY(backend.volumeOutput().isEmpty());
    }

    void screensGoByTheirOwnName() {
        QCOMPARE(Backend::shortOutputName("GB206 Digital Stereo (HDMI) [ASUS PA279]"), QString("ASUS PA279"));
        QCOMPARE(Backend::shortOutputName("JBL Charge 5"), QString("JBL Charge 5"));
        QCOMPARE(Backend::shortOutputName("Speakers []"), QString("Speakers []"));
    }

    // The clicks go to the output picked while it is connected, to the
    // default while it is not, and the pick is saved.
    void theOutputPickedIsKept() {
        const Backend::Output jbl{"bluez_output.1", "JBL Charge 5"}, screen{"hdmi-stereo", "Screen"};
        const QString file = settingsFile();
        {
            Backend backend(file);
            backend.setOutputs({jbl, screen}, screen.id);
            QCOMPARE(backend.chosenOutput(), QString());
            QCOMPARE(backend.outputName(), screen.name);
            backend.setOutputs({jbl, screen}, jbl.id);
            QCOMPARE(backend.outputName(), jbl.name);

            backend.chooseOutput("hdmi-stereo");
            QCOMPARE(backend.outputName(), screen.name);
            backend.chooseOutput("bluez_output.1");
            backend.setOutputs({jbl, screen}, screen.id);
            QCOMPARE(backend.outputName(), jbl.name);
        }
        Backend backend(file);
        QCOMPARE(backend.chosenOutput(), QString("bluez_output.1"));
        // Away: the default plays, and the list still has it.
        backend.setOutputs({screen}, screen.id);
        QCOMPARE(backend.outputName(), screen.name);
        QCOMPARE(backend.outputs().size(), 2);
        QCOMPARE(backend.outputs().at(1).toMap().value("name").toString(), jbl.name);
        QCOMPARE(backend.outputs().at(1).toMap().value("connected").toBool(), false);
        backend.setOutputs({jbl, screen}, screen.id);
        QCOMPARE(backend.outputName(), jbl.name);
        QCOMPARE(backend.outputs().size(), 2);
        backend.chooseOutput("");
        QCOMPARE(backend.outputName(), screen.name);
    }

    void windowLoadsAndAnswersTheKeyboard() {
        // A temp language and theme, so the test never depends on the desktop's.
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(settingsFile());

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.loadFromModule("Tempo", "Main");
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        auto *bpm = item(window->contentItem(), "bpm");
        QVERIFY(bpm);
        QCOMPARE(bpm->property("text").toString(), QString("80"));

        QTest::keyClick(window, Qt::Key_Space);
        QVERIFY(backend.playing());
        QTest::keyClick(window, Qt::Key_Space);
        QVERIFY(!backend.playing());

        QTest::keyClick(window, Qt::Key_Up, Qt::ShiftModifier);
        QCOMPARE(bpm->property("text").toString(), QString("85"));

        auto *mode = item(window->contentItem(), "modeSwitch");
        QVERIFY(mode);
        QCOMPARE(mode->property("current").toString(), QString("Constant"));
        // Constant has no ramp to lengthen.
        QTest::keyClick(window, '.');
        QCOMPARE(backend.rampBars(), 16);
        QTest::keyClick(window, Qt::Key_R);
        QCOMPARE(backend.rampMode(), int(Backend::Continuous));
        QCOMPARE(mode->property("current").toString(), QString("Gradual"));
        QTest::keyClick(window, '.');
        QCOMPARE(backend.rampBars(), 17);
        auto *remaining = item(window->contentItem(), "rampRemaining");
        QVERIFY(remaining);
        QCOMPARE(remaining->property("text").toString(), QString("17 bars"));
        // Gradual has no steps to mark on the ramp.
        auto *steps = item(window->contentItem(), "rampSteps");
        QVERIFY(steps);
        QCOMPARE(steps->property("count").toInt(), 0);

        // The mode switch picks a mode at a click.
        auto *stepwise = mode->childItems().at(2);
        QTest::mouseClick(window, Qt::LeftButton, {}, stepwise->mapToScene(QPointF(4, 4)).toPoint());
        QCOMPARE(backend.rampMode(), int(Backend::Step));
        QCOMPARE(mode->property("current").toString(), QString("Stepwise"));
        QTest::keyClick(window, ']');
        QCOMPARE(backend.stepBpm(), 3);
        const auto rampText = [&](const QString &name) {
            return item(window->contentItem(), name)->property("text").toString();
        };
        QCOMPARE(rampText("rampStep"), QString("+3 BPM"));
        QCOMPARE(rampText("rampLength"), QString("4"));
        QCOMPARE(rampText("rampUnit"), QString("bars"));
        QCOMPARE(rampText("rampEnding"), QString("hold"));
        // A tick where each step lands, short of the end.
        const int span = std::abs(backend.endBpm() - backend.startBpm());
        QCOMPARE(steps->property("count").toInt(), (span + 2) / 3 - 1);
        QTest::keyClick(window, Qt::Key_E);
        QCOMPARE(rampText("rampEnding"), QString("loop"));

        // Each value of the ramp is set by scrolling over it, and only it.
        const auto scrollOver = [&](const QString &name, int notches, Qt::KeyboardModifiers modifiers = {}) {
            QTest::qWait(30); // The line is laid out for what it says now.
            auto *value = item(window->contentItem(), name);
            const QPoint at = value->mapToScene(QPointF(value->width() / 2, value->height() / 2)).toPoint();
            QTest::mouseMove(window, at);
            QWheelEvent scroll(at, window->mapToGlobal(at), {}, {0, 120 * notches}, Qt::NoButton, modifiers,
                               Qt::NoScrollPhase, false);
            QCoreApplication::sendEvent(window, &scroll);
        };
        scrollOver("rampStep", 1);
        QCOMPARE(backend.stepBpm(), 4);
        scrollOver("rampStep", 1, Qt::ShiftModifier);
        QCOMPARE(backend.stepBpm(), 9);
        scrollOver("rampStep", -6);
        QCOMPARE(backend.stepBpm(), 3);
        scrollOver("rampLength", 1);
        QCOMPARE(backend.barsPerStep(), 5);
        scrollOver("rampLength", -1);
        QCOMPARE(backend.barsPerStep(), 4);
        // A value keeps the pointer until the mouse moves, though the values
        // shift as they change: the wheel goes on changing the unit.
        const auto scrollHere = [&](const QPoint &at, int notches) {
            QWheelEvent scroll(at, window->mapToGlobal(at), {}, {0, 120 * notches}, Qt::NoButton, Qt::NoModifier,
                               Qt::NoScrollPhase, false);
            QCoreApplication::sendEvent(window, &scroll);
            QTest::qWait(30);
        };
        QTest::qWait(30);
        const QPoint onUnit = item(window->contentItem(), "rampUnit")->mapToScene(QPointF(2, 5)).toPoint();
        QTest::mouseMove(window, onUnit);
        const int seconds = backend.stepSeconds();
        auto *rampArea = item(window->contentItem(), "rampArea");
        QCOMPARE(rampArea->cursor().shape(), Qt::PointingHandCursor);
        scrollHere(onUnit, 1);
        // Scrolling hides the pointer, which would cover the value, until
        // the mouse is moved, more than a finger on the wheel nudges it.
        QCOMPARE(rampArea->cursor().shape(), Qt::BlankCursor);
        QTest::mouseMove(window, onUnit + QPoint(1, 1));
        QCOMPARE(rampArea->cursor().shape(), Qt::BlankCursor);
        QVERIFY(backend.rampByTime());
        QCOMPARE(rampText("rampUnit"), QString("min"));
        scrollHere(onUnit, 1);
        QCOMPARE(backend.stepSeconds(), seconds);
        scrollHere(onUnit, -1);
        QVERIFY(!backend.rampByTime());
        QCOMPARE(backend.barsPerStep(), 4);
        QTest::mouseMove(window, onUnit + QPoint(6, 1));
        QCOMPARE(rampArea->cursor().shape(), Qt::PointingHandCursor);
        // A click on it switches too.
        QTest::mouseClick(window, Qt::LeftButton, {}, onUnit);
        QVERIFY(backend.rampByTime());
        scrollOver("rampLength", 1);
        QCOMPARE(backend.stepSeconds(), seconds + 1);
        scrollOver("rampLength", -1);
        scrollOver("rampUnit", -1);
        QVERIFY(!backend.rampByTime());
        scrollOver("rampEnding", -1);
        QCOMPARE(rampText("rampEnding"), QString("hold"));
        scrollOver("rampEnding", -1);
        QCOMPARE(rampText("rampEnding"), QString("stop"));
        scrollOver("rampEnding", -1);
        QCOMPARE(rampText("rampEnding"), QString("loop"));

        // Back to Constant, the ramp fades out as it was, and out of reach.
        QTest::keyClick(window, Qt::Key_R);
        QCOMPARE(backend.rampMode(), int(Backend::Off));
        QCOMPARE(rampText("rampStep"), QString("+3 BPM"));
        scrollOver("rampStep", 1);
        QCOMPARE(backend.stepBpm(), 3);
        QTest::keyClick(window, Qt::Key_R);
        QTest::keyClick(window, Qt::Key_R);
        QCOMPARE(backend.rampMode(), int(Backend::Step));

        // A round play button, not one Material insets into a pill.
        auto *button = item(window->contentItem(), "playButton");
        QVERIFY(button);
        auto *background = button->property("background").value<QQuickItem *>();
        QCOMPARE(background->height(), background->width());

        // Tapping on the number sets the tempo; scrolling over it changes it.
        QTest::mouseClick(window, Qt::LeftButton, {}, bpm->mapToScene(QPointF(bpm->width() / 2, 60)).toPoint());
        QTest::qWait(400);
        QTest::mouseClick(window, Qt::LeftButton, {}, bpm->mapToScene(QPointF(bpm->width() / 2, 60)).toPoint());
        QVERIFY(backend.startBpm() > 120 && backend.startBpm() < 170);
        auto *toast = item(window->contentItem(), "toast");
        QVERIFY(toast);
        QCOMPARE(toast->property("text").toString(), QString("Tap 2"));
        const int tapped = backend.startBpm();
        const QPoint centre = bpm->mapToScene(QPointF(bpm->width() / 2, 60)).toPoint();
        QWheelEvent wheel(centre, window->mapToGlobal(centre), {}, {0, 120}, Qt::NoButton, Qt::NoModifier,
                          Qt::NoScrollPhase, false);
        QCoreApplication::sendEvent(window, &wheel);
        QCOMPARE(backend.startBpm(), tapped + 1);

        // The speaker mutes at a click, and scrolling over it says how loud.
        auto *speaker = item(window->contentItem(), "volumeSetting");
        QVERIFY(speaker);
        const QPoint onSpeaker = speaker->mapToScene(QPointF(speaker->width() / 2, speaker->height() / 2)).toPoint();
        QTest::mouseClick(window, Qt::LeftButton, {}, onSpeaker);
        QVERIFY(backend.muted());
        QTest::mouseClick(window, Qt::LeftButton, {}, onSpeaker);
        QVERIFY(!backend.muted());
        const int loud = backend.volume();
        QWheelEvent quieter(onSpeaker, window->mapToGlobal(onSpeaker), {}, {0, -120}, Qt::NoButton, Qt::NoModifier,
                            Qt::NoScrollPhase, false);
        QCoreApplication::sendEvent(window, &quieter);
        QCOMPARE(backend.volume(), loud - 5);
        QCOMPARE(toast->property("text").toString(), QString("Volume %1%").arg(loud - 5));

        // The settings line shows what the keys change.
        QTest::keyClick(window, Qt::Key_D);
        QCOMPARE(item(window->contentItem(), "subdivisionSetting")->property("clicks").toInt(), 2);
        QCOMPARE(toast->property("text").toString(), QString("Eighth notes"));
        QTest::keyClick(window, Qt::Key_Right);
        QCOMPARE(backend.beatsPerBar(), 5);

        // Silencing a beat takes its heartbeat off the Heartbeat: with every
        // beat silent, the line is flat but for the clicks between beats.
        {
            while (backend.view() != "Heartbeat")
                QTest::keyClick(window, Qt::Key_V);
            auto *viewLoader = item(window->contentItem(), "viewLoader");
            QTRY_COMPARE(viewLoader->property("item").value<QObject *>()->property("title").toString(), QString("Heartbeat"));
            QObject *trace = viewLoader->property("item").value<QObject *>();
            auto highest = [&] {
                double top = 1e9;
                for (const QVariant &point : trace->property("line").toList())
                    top = std::min(top, point.toMap().value("y").toDouble());
                return trace->property("level").toDouble() - top;
            };
            const int subdivision = backend.subdivision();
            while (backend.subdivision() != 1)
                backend.cycleSubdivision();
            QVERIFY(highest() > 1);
            const int accents = backend.accents(), silent = backend.silentBeats();
            for (int beat = 0; beat < backend.beatsPerBar(); ++beat)
                while (!((backend.silentBeats() >> beat) & 1))
                    backend.cycleBeat(beat);
            QTRY_VERIFY(highest() < 0.01);
            for (int beat = 0; beat < backend.beatsPerBar(); ++beat)
                while (((backend.accents() >> beat) & 1) != ((accents >> beat) & 1)
                       || ((backend.silentBeats() >> beat) & 1) != ((silent >> beat) & 1))
                    backend.cycleBeat(beat);
            while (backend.subdivision() != subdivision)
                backend.cycleSubdivision();
            QTRY_VERIFY(highest() > 1);
        }

        // V goes through every view, a new one too; each loads and runs a
        // few beats without a warning, and round it comes back.
        backend.setStartBpm(240);
        const QString first = backend.view();
        const QStringList views = backend.views();
        auto *loader = item(window->contentItem(), "viewLoader");
        for (int i = 1; i <= views.size(); ++i) {
            QTest::keyClick(window, Qt::Key_V);
            const QString name = views.value((views.indexOf(first) + i) % views.size());
            QCOMPARE(backend.view(), name);
            // The old view dips out, and the new one is named as it comes in.
            QTRY_COMPARE(toast->property("text").toString(), name);
            QTRY_COMPARE(loader->property("opacity").toDouble(), loader->property("shown").toDouble());
            backend.togglePlay();
            QTest::qWait(400);
            backend.stop();
        }
        QCOMPARE(backend.view(), first);

        // The practice timer: C sets it, its button too, and what is left
        // shows at the top once the note about it has gone.
        {
            auto *practiceButton = item(window->contentItem(), "practiceButton");
            auto *practiceRemaining = item(window->contentItem(), "practiceRemaining");
            QVERIFY(practiceButton && practiceRemaining);
            QVERIFY(!practiceRemaining->isVisible());
            QTest::keyClick(window, Qt::Key_C);
            QCOMPARE(backend.practiceMinutes(), 5);
            QCOMPARE(toast->property("text").toString(), QString("Practice for 5 minutes"));
            QTest::mouseClick(window, Qt::LeftButton, {}, practiceButton->mapToScene(QPointF(11, 11)).toPoint());
            QCOMPARE(backend.practiceMinutes(), 10);
            const QPoint at = practiceButton->mapToScene(QPointF(11, 11)).toPoint();
            QWheelEvent scroll(at, window->mapToGlobal(at), {}, {0, -120}, Qt::NoButton, Qt::NoModifier,
                               Qt::NoScrollPhase, false);
            QCoreApplication::sendEvent(window, &scroll);
            QCOMPARE(backend.practiceMinutes(), 9);
            QTRY_VERIFY_WITH_TIMEOUT(practiceRemaining->isVisible(), 3000);
            QCOMPARE(practiceRemaining->property("text").toString(), QString("9:00"));
            backend.togglePlay();
            backend.spendPractice(9 * 60 * 1000);
            QVERIFY(!backend.playing());
            QCOMPARE(toast->property("text").toString(), QString("Practice time is up"));
            QVERIFY(!practiceRemaining->isVisible());
            QTest::keyClick(window, Qt::Key_C, Qt::ShiftModifier);
            QCOMPARE(toast->property("text").toString(), QString("Practice timer restarted"));
            backend.setPracticeMinutes(0);
        }

        // While playing, the settings fade after a moment and come back on a change.
        auto *settings = item(window->contentItem(), "settings");
        backend.togglePlay();
        QCOMPARE(settings->property("opacity").toReal(), 1.0);
        QTRY_COMPARE_WITH_TIMEOUT(settings->property("opacity").toReal(), 0.0, 5000);
        QTest::keyClick(window, Qt::Key_Up);
        QTRY_COMPARE(settings->property("opacity").toReal(), 1.0);
        backend.stop();

        auto *help = window->findChild<QObject *>("help");
        QTest::keyClick(window, Qt::Key_H);
        QTRY_VERIFY(help->property("opened").toBool());
        // While it is open, the keys behind it do nothing.
        const int before = backend.startBpm();
        QTest::keyClick(window, Qt::Key_Down);
        QCOMPARE(backend.startBpm(), before);
        // The panels open and close without animating.
        QTest::keyClick(window, Qt::Key_Escape);
        QVERIFY(!help->property("visible").toBool());

        // Settings: S opens it, and a view picked there is shown; the cog
        // in the corner opens it too.
        auto *settingsPanel = window->findChild<QObject *>("settingsPanel");
        QTest::keyClick(window, Qt::Key_S);
        QTRY_VERIFY(settingsPanel->property("opened").toBool());
        // Made by a Repeater, the choices are found through the items.
        auto *content = settingsPanel->property("contentItem").value<QQuickItem *>();
        const auto choice = [content](const QString &name) {
            QList<QQuickItem *> items{content};
            while (!items.isEmpty()) {
                QQuickItem *item = items.takeLast();
                if (item->objectName() == name)
                    return item;
                items << item->childItems();
            }
            return static_cast<QQuickItem *>(nullptr);
        };
        QVERIFY(choice("viewPopcorn"));
        QVERIFY(!choice("viewWeave"));
        QMetaObject::invokeMethod(choice("viewPopcorn"), "picked");
        QCOMPARE(backend.view(), QString("Popcorn"));
        const int sync = backend.visualOffset();
        QVERIFY(choice("syncLater"));
        QMetaObject::invokeMethod(choice("syncLater"), "picked");
        QCOMPARE(backend.visualOffset(), sync + 5);
        // The outputs are listed as they come and go, and picked the same way.
        backend.setOutputs({{"jbl", "JBL Charge 5"}, {"screen", "Screen"}}, "screen");
        QTRY_VERIFY(choice("outputjbl"));
        QMetaObject::invokeMethod(choice("outputjbl"), "picked");
        QCOMPARE(backend.chosenOutput(), QString("jbl"));
        QVERIFY(choice("outputjbl")->property("chosen").toBool());
        backend.setOutputs({{"screen", "Screen"}}, "screen");
        QTRY_COMPARE(choice("outputjbl")->property("text").toString(), QString("JBL Charge 5 (not connected)"));
        QMetaObject::invokeMethod(choice("outputDefault"), "picked");
        QCOMPARE(backend.chosenOutput(), QString());
        // Tab goes through the choices, and Space picks the one reached.
        QTest::keyClick(window, Qt::Key_Tab);
        QVERIFY(choice("viewBounce")->hasActiveFocus());
        QTest::keyClick(window, Qt::Key_Tab);
        QVERIFY(choice("viewDrops")->hasActiveFocus());
        QTest::keyClick(window, Qt::Key_Space);
        QCOMPARE(backend.view(), QString("Drops"));
        QVERIFY(!backend.playing());
        QTest::keyClick(window, Qt::Key_S);
        QTRY_VERIFY(!settingsPanel->property("visible").toBool());
        backend.nudgeVisualOffset(-5);
        backend.setView("Zen");

        auto *presets = window->findChild<QObject *>("presetPopup");
        QTest::keyClick(window, Qt::Key_P);
        QVERIFY(presets->property("opened").toBool());
        // Empty at first. Ctrl+S adds the settings now, but not twice.
        auto *list = window->findChild<QObject *>("presetList");
        auto *note = window->findChild<QObject *>("presetNote");
        QVERIFY(list && note);
        QCOMPARE(list->property("count").toInt(), 0);
        QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
        QCOMPARE(list->property("count").toInt(), 1);
        QVERIFY(backend.presetIsCurrent(0));
        QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
        QCOMPARE(backend.presetCount(), 1);
        QCOMPARE(note->property("text").toString(), QString("Already saved as preset 1"));
        QVERIFY(presets->property("opened").toBool());
        backend.nudgeStartBpm(1);
        QVERIFY(!backend.presetIsCurrent(0));
        QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
        QCOMPARE(list->property("count").toInt(), 2);
        // Saved over, the preset comes back with Ctrl+Z, as the note says.
        QTest::keyClick(window, Qt::Key_1, Qt::ControlModifier);
        QVERIFY(backend.presetIsCurrent(0));
        QVERIFY(note->property("text").toString().startsWith("Replaced preset 1"));
        QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier);
        QVERIFY(!backend.presetIsCurrent(0));
        QCOMPARE(backend.undoSlot(), -1);
        QMetaObject::invokeMethod(presets, "remove", Q_ARG(QVariant, 0));
        QCOMPARE(list->property("count").toInt(), 1);
        QVERIFY(note->property("text").toString().startsWith("Deleted preset 1"));
        QTest::keyClick(window, Qt::Key_P);
        QTRY_VERIFY(!presets->property("visible").toBool());

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }
};

QTEST_MAIN(TempoTests)
#include "tempo_tests.moc"
