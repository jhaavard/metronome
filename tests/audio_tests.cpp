// The direct PipeWire output, against a server of the test's own: in a temp
// folder, with a sink that goes nowhere, so nothing is heard and the
// desktop's sound is never touched.

#include <QFile>
#include <QProcess>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QtTest>

#include "pipewireoutput.h"
#include "speakervolume.h"

class AudioTests : public QObject {
    Q_OBJECT

    static QTemporaryDir &dir() {
        static QTemporaryDir d;
        return d;
    }
    QProcess m_server;
    QProcess m_pulse;

    void stopServer() {
        m_pulse.kill();
        m_pulse.waitForFinished(5000);
        m_server.kill();
        m_server.waitForFinished(5000);
        QFile::remove(dir().path() + "/pipewire-0");
    }

public:
    // Before anything looks for a server.
    static void initMain() {
        const QByteArray path = QFile::encodeName(dir().path());
        qputenv("XDG_RUNTIME_DIR", path);
        qputenv("PIPEWIRE_RUNTIME_DIR", path);
        qunsetenv("PIPEWIRE_REMOTE");
        qputenv("PULSE_RUNTIME_PATH", path);
        qputenv("PULSE_SERVER", "unix:" + path + "/pulse");
        qputenv("DBUS_SESSION_BUS_ADDRESS", "unix:path=" + path + "/no-bus");
        qputenv("PIPEWIRE_PROPS", "{ adapter.auto-port-config = { mode = dsp } }");
    }

private slots:
    void initTestCase() {
        for (const char *tool : {"pipewire", "pw-link", "pactl"})
            QVERIFY2(!QStandardPaths::findExecutable(tool).isEmpty(), "PipeWire's tools are needed");
        QFile conf(dir().path() + "/server.conf");
        QVERIFY(conf.open(QIODevice::WriteOnly));
        conf.write("context.properties = { core.daemon = true core.name = pipewire-0 }\n"
                   "context.spa-libs = {\n"
                   "    audio.convert.* = audioconvert/libspa-audioconvert\n"
                   "    audio.adapt = audioconvert/libspa-audioconvert\n"
                   "    support.* = support/libspa-support\n"
                   "}\n"
                   "context.modules = [\n"
                   "    { name = libpipewire-module-protocol-native }\n"
                   "    { name = libpipewire-module-metadata }\n"
                   "    { name = libpipewire-module-spa-node-factory }\n"
                   "    { name = libpipewire-module-client-node }\n"
                   "    { name = libpipewire-module-access }\n"
                   "    { name = libpipewire-module-adapter }\n"
                   "    { name = libpipewire-module-link-factory }\n"
                   "]\n"
                   "context.objects = [\n"
                   "    { factory = adapter args = {\n"
                   "        factory.name = support.null-audio-sink\n"
                   "        node.name = nowhere\n"
                   "        media.class = Audio/Sink\n"
                   "        audio.position = [ FL FR ]\n"
                   "        adapter.auto-port-config = { mode = dsp }\n"
                   "    } }\n"
                   "]\n");
    }
    void cleanup() { stopServer(); }

    // A speaker's volume: read, set with its balance kept, and followed when
    // something else sets it. And without its server, that is told.
    void aSpeakersVolumeIsSetAndFollowed() {
        QFile conf(dir().path() + "/pulse.conf");
        QVERIFY(conf.open(QIODevice::WriteOnly));
        conf.write(QByteArray("context.spa-libs = { support.* = support/libspa-support\n"
                              "    audio.convert.* = audioconvert/libspa-audioconvert }\n"
                              "context.modules = [\n"
                              "    { name = libpipewire-module-protocol-native }\n"
                              "    { name = libpipewire-module-client-node }\n"
                              "    { name = libpipewire-module-adapter }\n"
                              "    { name = libpipewire-module-metadata }\n"
                              "    { name = libpipewire-module-protocol-pulse args = {} }\n"
                              "]\n"
                              "pulse.properties = { server.address = [ \"unix:")
                   + QFile::encodeName(dir().path()) + "/pulse\" ] }\n");
        conf.close();
        m_server.start("pipewire", {"-c", dir().path() + "/server.conf"});
        QTRY_VERIFY(QFile::exists(dir().path() + "/pipewire-0"));
        m_pulse.start("pipewire", {"-c", conf.fileName()});
        const auto pactl = [](const QStringList &arguments) {
            QProcess process;
            process.start("pactl", arguments);
            process.waitForFinished(5000);
            return QString::fromUtf8(process.readAllStandardOutput());
        };
        QTRY_VERIFY(pactl({"list", "short", "sinks"}).contains("nowhere"));
        pactl({"set-sink-volume", "nowhere", "20%", "10%"});

        SpeakerVolume speaker;
        QSignalSpy changed(&speaker, &SpeakerVolume::changed);
        QSignalSpy lost(&speaker, &SpeakerVolume::lost);
        const auto volume = [&] { return changed.isEmpty() ? -1 : changed.last().at(0).toInt(); };
        speaker.follow("nowhere");
        QTRY_COMPARE(volume(), 20);
        // Scrolled quickly, it ends where the last one put it.
        for (int percent = 25; percent <= 40; percent += 5)
            speaker.setVolume(percent);
        QTRY_COMPARE(volume(), 40);
        const QString now = pactl({"get-sink-volume", "nowhere"});
        QVERIFY2(now.contains(" 40%") && now.contains(" 20%"), qPrintable(now));
        // Down to nothing and up again, the balance is still there.
        speaker.setVolume(0);
        QTRY_COMPARE(volume(), 0);
        speaker.setVolume(30);
        QTRY_COMPARE(volume(), 30);
        const QString back = pactl({"get-sink-volume", "nowhere"});
        QVERIFY2(back.contains(" 30%") && back.contains(" 15%"), qPrintable(back));

        pactl({"set-sink-volume", "nowhere", "55%"});
        QTRY_COMPARE(volume(), 55);
        speaker.setMuted(true);
        QTRY_VERIFY(changed.last().at(1).toBool());
        QCOMPARE(lost.count(), 0);
        stopServer();
        QTRY_COMPARE(lost.count(), 1);
    }

    void withoutAServerItSaysSo() {
        PipeWireOutput output;
        QVERIFY(!output.open(48000, 2, 512, [](float *, int) {}));
    }

    // It asks for sound, says how long after it is heard, not less than the
    // chunk itself nor anything like a whole buffer, and tells when it is lost.
    void itRunsAndSaysItsDelay() {
        m_server.start("pipewire", {"-c", dir().path() + "/server.conf"});
        QVERIFY(m_server.waitForStarted(3000));
        QTRY_VERIFY(QFile::exists(dir().path() + "/pipewire-0"));

        std::atomic<int> frames{0}, lost{0};
        PipeWireOutput output;
        QVERIFY(output.open(48000, 2, 512, [&](float *samples, int n) {
            std::fill_n(samples, n * 2, 0.f);
            frames += n;
        }, [&](bool running) { lost += running ? 0 : 1; }));
        // With no session manager, the test connects the stream itself.
        for (const char *side : {"FL", "FR"})
            QVERIFY(QTest::qWaitFor([side] {
                return QProcess::execute("pw-link", {QString("tempo:output_") + side, QString("nowhere:playback_") + side}) == 0;
            }, 5000));
        QTRY_VERIFY(frames > 4800);
        const int chunk = output.chunkFrames() * 1000 / 48000;
        QVERIFY(chunk > 0);
        QVERIFY2(output.latencyMs() >= chunk && output.latencyMs() <= 4 * chunk + 5,
                 qPrintable(QString("%1 ms, in chunks of %2").arg(output.latencyMs()).arg(chunk)));
        QCOMPARE(lost.load(), 0);
        stopServer();
        QTRY_VERIFY(lost > 0);
    }
};

QTEST_GUILESS_MAIN(AudioTests)
#include "audio_tests.moc"
