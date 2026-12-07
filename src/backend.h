#pragma once

#include <QAudioFormat>
#include <QAudioSink>
#include <QBuffer>
#include <QByteArray>
#include <QElapsedTimer>
#include <QObject>
#include <QTimer>

class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool playing READ playing NOTIFY playingChanged)
    Q_PROPERTY(double bpm READ bpm NOTIFY bpmChanged)
    Q_PROPERTY(int startBpm READ startBpm WRITE setStartBpm NOTIFY startBpmChanged)
    Q_PROPERTY(int endBpm READ endBpm WRITE setEndBpm NOTIFY endBpmChanged)
    Q_PROPERTY(int beatsPerBar READ beatsPerBar WRITE setBeatsPerBar NOTIFY beatsPerBarChanged)
    Q_PROPERTY(int beat READ beat NOTIFY beatChanged)
    Q_PROPERTY(int bar READ bar NOTIFY barChanged)
    Q_PROPERTY(int rampMode READ rampMode NOTIFY rampModeChanged)
    Q_PROPERTY(int rampBars READ rampBars WRITE setRampBars NOTIFY rampBarsChanged)
    Q_PROPERTY(int stepBpm READ stepBpm WRITE setStepBpm NOTIFY stepBpmChanged)
    Q_PROPERTY(int barsPerStep READ barsPerStep WRITE setBarsPerStep NOTIFY barsPerStepChanged)
    Q_PROPERTY(int pulse READ pulse NOTIFY pulseChanged)
    Q_PROPERTY(QString rampModeName READ rampModeName NOTIFY rampModeChanged)

public:
    enum RampMode { Off = 0, Continuous = 1, Step = 2 };
    Q_ENUM(RampMode)

    explicit Backend(QObject *parent = nullptr);

    bool playing() const { return m_playing; }
    double bpm() const { return m_bpm; }
    int startBpm() const { return m_startBpm; }
    int endBpm() const { return m_endBpm; }
    int beatsPerBar() const { return m_beatsPerBar; }
    int beat() const { return m_beat; }
    int bar() const { return m_bar; }
    int rampMode() const { return m_rampMode; }
    int rampBars() const { return m_rampBars; }
    int stepBpm() const { return m_stepBpm; }
    int barsPerStep() const { return m_barsPerStep; }
    int pulse() const { return m_pulse; }
    QString rampModeName() const;

    void setStartBpm(int bpm);
    void setEndBpm(int bpm);
    void setBeatsPerBar(int beats);
    void setRampBars(int bars);
    void setStepBpm(int step);
    void setBarsPerStep(int bars);

    // Pure ramp math for tests: bpm after beatIndex completed beats (0 = first beat).
    Q_INVOKABLE double bpmAtBeat(int beatIndex) const;

    Q_INVOKABLE void togglePlay();
    Q_INVOKABLE void stop();
    Q_INVOKABLE void cycleRampMode();
    Q_INVOKABLE void nudgeStartBpm(int delta);
    Q_INVOKABLE void nudgeEndBpm(int delta);
    Q_INVOKABLE void nudgeBeatsPerBar(int delta);
    Q_INVOKABLE void nudgeRampBars(int delta);
    Q_INVOKABLE void nudgeStepBpm(int delta);
    Q_INVOKABLE void nudgeBarsPerStep(int delta);

signals:
    void playingChanged();
    void bpmChanged();
    void startBpmChanged();
    void endBpmChanged();
    void beatsPerBarChanged();
    void beatChanged();
    void barChanged();
    void rampModeChanged();
    void rampBarsChanged();
    void stepBpmChanged();
    void barsPerStepChanged();
    void pulseChanged();

private:
    static int clampBpm(int bpm);
    void setBpm(double bpm);
    void refreshBpmFromRamp();
    void onBeat();
    void scheduleNext();
    void ensureAudio();
    void playClick(bool accent);
    QByteArray makeClick(bool accent) const;

    bool m_playing = false;
    double m_bpm = 80.0;
    int m_startBpm = 80;
    int m_endBpm = 120;
    int m_beatsPerBar = 4;
    int m_beat = 1;
    int m_bar = 1;
    int m_rampMode = Off;
    int m_rampBars = 16;
    int m_stepBpm = 2;
    int m_barsPerStep = 4;
    int m_pulse = 0;
    int m_beatIndex = 0;

    QElapsedTimer m_clock;
    qint64 m_nextBeatUs = 0;
    QTimer m_timer;

    QAudioFormat m_format;
    QAudioSink *m_sink = nullptr;
    QBuffer m_clickBuffer;
    QByteArray m_accentClick;
    QByteArray m_normalClick;
    bool m_audioReady = false;
    bool m_audioDisabled = false;
};
