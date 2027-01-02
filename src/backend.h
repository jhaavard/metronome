#pragma once

#include <QAudioFormat>
#include <QAudioSink>
#include <QByteArray>
#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QVariantMap>
#include <QTimer>
#include <algorithm>
#include <array>
#include <memory>

class ClickAudioGenerator;
class PipeWireOutput;
class SpeakerVolume;
class QMediaDevices;
class QSettings;

// Everything the tempo depends on. Ramp modes are Backend::RampMode values.
struct RampConfig {
    int startBpm = 80;
    int endBpm = 120;
    int beatsPerBar = 4;
    int mode = 0;
    int rampBars = 16;
    bool byTime = false;
    int rampSeconds = 300;
    int stepSeconds = 5;
    int stepBpm = 2;
    int barsPerStep = 4;
    int subdivision = 1; // clicks per beat
    int accents = 1;     // bit i set: beat i+1 of the bar is accented
    int rampEnd = 0;     // Backend::RampEnd: what happens once the ramp is through
    int silentBeats = 0;  // bit i set: beat i+1 sounds no click (its subdivisions still do)
    // Gap training: gapPlay bars with clicks, then gapMute bars without; off when gapMute is 0.
    int gapPlay = 0;
    int gapMute = 0;
};

// The tempo beatsIn beats and secondsIn seconds after the ramp began. The
// clicks, the number on screen and the tests all use this one function.
double tempoAt(const RampConfig &config, int beatsIn, double secondsIn);

// How much of the ramp is left: a fraction (1 at the start, 0 at the end) and
// a count, in whole seconds for a timed ramp and in bars otherwise.
struct RampProgress {
    double fraction = 0;
    int remaining = 0;
};
RampProgress rampProgress(const RampConfig &config, int beatsIn, double secondsIn);

// The bell that ends a practice, as mono samples at this rate, from -1 to 1.
QList<float> bellSound(int sampleRate);

// Where the clicks are: beats is how many have sounded (0 before the first),
// bars how many bars have begun.
struct ClockPosition {
    int beats = 0;
    int beatInBar = 0; // from 0
    int bars = 0;
    int beatsIntoRamp = 0;
    double secondsIntoRamp = 0;
    bool silentBar = false; // a gap bar, with no clicks
};

// Counts ticks at a fixed rate (audio frames, or milliseconds when there is
// no audio) and says on which tick each beat starts, following the ramp.
// Switching the mode, or between bars and time, starts the ramp again from
// the next beat, so the tempo never jumps. A new number of beats per bar
// starts a new bar on the next beat, from beat 1.
class BeatClock {
public:
    BeatClock(int rate, qint64 leadInTicks) : m_rate(rate), m_leadIn(leadInTicks) { restart(); }
    void restart();
    enum Event { None, Beat, Subdivision };
    // Advances one tick, and says whether a beat or a subdivision of one starts on it.
    Event tick(const RampConfig &config);
    int beats() const { return m_beats; }
    int beatsIntoRamp() const { return std::max(0, m_beats - 1 - m_rampStartBeat); }
    double secondsIntoRamp() const {
        return rampPending() ? 0.0 : static_cast<double>(m_ticks - m_rampStartTick) / m_rate;
    }
    // A new mode waits for the next beat to start its ramp.
    bool rampPending() const { return m_beats - 1 < m_rampStartBeat; }
    int beatInBar() const { return m_beatInBar; }
    int bars() const { return m_bars; }
    bool silentBar() const { return m_silentBar; }
    ClockPosition position() const {
        return {m_beats, m_beatInBar, m_bars, beatsIntoRamp(), secondsIntoRamp(), m_silentBar};
    }

private:
    int m_rate;
    qint64 m_leadIn;
    qint64 m_untilBeat = 0;
    qint64 m_ticks = 0;
    int m_beats = 0;
    qint64 m_interval = 0;
    qint64 m_sinceBeat = 0;
    int m_nextSubdivision = 1;
    int m_rampStartBeat = 0;
    qint64 m_rampStartTick = 0;
    int m_mode = -1;
    bool m_byTime = false;
    bool m_started = false;
    int m_beatInBar = 0;
    int m_barLength = 1;
    int m_bars = 0;
    bool m_silentBar = false;
};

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
    Q_PROPERTY(bool rampByTime READ rampByTime NOTIFY rampByTimeChanged)
    Q_PROPERTY(int rampSeconds READ rampSeconds WRITE setRampSeconds NOTIFY rampSecondsChanged)
    Q_PROPERTY(QString rampTimeLabel READ rampTimeLabel NOTIFY rampSecondsChanged)
    Q_PROPERTY(int stepSeconds READ stepSeconds NOTIFY stepSecondsChanged)
    Q_PROPERTY(QString stepTimeLabel READ stepTimeLabel NOTIFY stepSecondsChanged)
    Q_PROPERTY(int stepBpm READ stepBpm WRITE setStepBpm NOTIFY stepBpmChanged)
    Q_PROPERTY(int barsPerStep READ barsPerStep WRITE setBarsPerStep NOTIFY barsPerStepChanged)
    Q_PROPERTY(int subdivision READ subdivision NOTIFY subdivisionChanged)
    Q_PROPERTY(int accents READ accents NOTIFY accentsChanged)
    Q_PROPERTY(int silentBeats READ silentBeats NOTIFY accentsChanged)
    Q_PROPERTY(int gapPlay READ gapPlay NOTIFY gapChanged)
    Q_PROPERTY(int gapMute READ gapMute NOTIFY gapChanged)
    Q_PROPERTY(bool silentBar READ silentBar NOTIFY silentBarChanged)
    Q_PROPERTY(bool muted READ muted NOTIFY mutedChanged)
    // The clicks' own volume; or, on an output picked that is not the
    // system's default, whose volume the volume keys do not reach, that
    // output's, and volumeOutput is its name.
    Q_PROPERTY(int volume READ volume NOTIFY volumeChanged)
    Q_PROPERTY(QString volumeOutput READ volumeOutput NOTIFY volumeChanged)
    Q_PROPERTY(double rampFraction READ rampFraction NOTIFY rampProgressChanged)
    Q_PROPERTY(int rampRemaining READ rampRemaining NOTIFY rampProgressChanged)
    Q_PROPERTY(int pulse READ pulse NOTIFY pulseChanged)
    Q_PROPERTY(QString rampModeName READ rampModeName NOTIFY rampModeChanged)
    Q_PROPERTY(bool glass READ glass NOTIFY glassChanged)
    Q_PROPERTY(QString view READ view NOTIFY viewChanged)
    Q_PROPERTY(QStringList views READ views CONSTANT)
    Q_PROPERTY(bool audioFailed READ audioFailed NOTIFY audioFailedChanged)
    Q_PROPERTY(int visualOffset READ visualOffset NOTIFY visualOffsetChanged)
    // The output the clicks play on, by name; changed when it switches.
    Q_PROPERTY(QString outputName READ outputName NOTIFY outputChanged)
    // The outputs to pick from, each {id, name, connected}, and the one
    // picked: empty for the system's default.
    Q_PROPERTY(QVariantList outputs READ outputs NOTIFY outputsChanged)
    Q_PROPERTY(QString chosenOutput READ chosenOutput NOTIFY outputsChanged)
    Q_PROPERTY(int rampEnd READ rampEnd NOTIFY rampEndChanged)
    // The presets are a list, in the order they were added, of at most maxPresets.
    Q_PROPERTY(int maxPresets READ maxPresets CONSTANT)
    Q_PROPERTY(int presetCount READ presetCount NOTIFY presetsChanged)
    Q_PROPERTY(int presetRevision READ presetRevision NOTIFY presetsChanged)
    // The preset last deleted or saved over, which undoPreset brings back, or
    // -1; and whether it was deleted.
    Q_PROPERTY(int undoSlot READ undoSlot NOTIFY presetsChanged)
    Q_PROPERTY(bool undoIsDelete READ undoIsDelete NOTIFY presetsChanged)
    Q_PROPERTY(int configRevision READ configRevision NOTIFY configRevisionChanged)
    // The practice timer: how long a practice is, in minutes (0 when off),
    // and how many seconds of it are left.
    Q_PROPERTY(int practiceMinutes READ practiceMinutes WRITE setPracticeMinutes NOTIFY practiceMinutesChanged)
    Q_PROPERTY(int practiceRemaining READ practiceRemaining NOTIFY practiceRemainingChanged)

public:
    enum RampMode { Off = 0, Continuous = 1, Step = 2 };
    Q_ENUM(RampMode)
    enum RampEnd { Hold = 0, Loop = 1, StopAtEnd = 2 };
    Q_ENUM(RampEnd)

    // Settings live in the app's QSettings; tests pass a file of their own.
    explicit Backend(const QString &settingsFile = {}, QObject *parent = nullptr);
    ~Backend() override;

    bool playing() const { return m_playing; }
    double bpm() const { return m_bpm; }
    int startBpm() const { return m_config.startBpm; }
    int endBpm() const { return m_config.endBpm; }
    int beatsPerBar() const { return m_config.beatsPerBar; }
    int beat() const { return m_beat; }
    int bar() const { return m_bar; }
    int rampMode() const { return m_config.mode; }
    int rampBars() const { return m_config.rampBars; }
    bool rampByTime() const { return m_config.byTime; }
    int rampSeconds() const { return m_config.rampSeconds; }
    QString rampTimeLabel() const;
    int stepSeconds() const { return m_config.stepSeconds; }
    QString stepTimeLabel() const;
    int stepBpm() const { return m_config.stepBpm; }
    int barsPerStep() const { return m_config.barsPerStep; }
    int subdivision() const { return m_config.subdivision; }
    int accents() const { return m_config.accents; }
    int silentBeats() const { return m_config.silentBeats; }
    int gapPlay() const { return m_config.gapPlay; }
    int gapMute() const { return m_config.gapMute; }
    bool silentBar() const { return m_silentBar; }
    bool muted() const { return m_muted || m_speakerMuted; }
    int volume() const { return m_speakerVolume >= 0 ? m_speakerVolume : m_volume; }
    QString volumeOutput() const { return m_speakerVolume >= 0 ? m_outputName : QString(); }
    // The volume of the output whose volume is set here, or -1 for none.
    void setSpeaker(int percent, bool muted);
    double rampFraction() const { return m_progress.fraction; }
    int rampRemaining() const { return m_progress.remaining; }
    int pulse() const { return m_pulse; }
    QString rampModeName() const;
    bool glass() const { return m_glass; }
    // How the beats are drawn: the name of a view in src/views (views.h),
    // kept in the settings by name.
    QString view() const { return m_view; }
    QStringList views() const;
    bool audioFailed() const { return m_audioFailed; }
    int rampEnd() const { return m_config.rampEnd; }
    // Milliseconds the beats on screen are moved against the clicks: positive later.
    int visualOffset() const { return m_visualOffset; }
    QString outputName() const { return m_outputName; }
    struct Output {
        QByteArray id;
        QString name;
    };
    QVariantList outputs() const;
    // A screen's output by the screen's own name, which comes last, in
    // brackets, after the graphics card's.
    static QString shortOutputName(const QString &name);
    QString chosenOutput() const { return QString::fromUtf8(m_chosenId); }
    // Sends the clicks to this output, now and whenever it is connected;
    // empty for the system's default, as it changes.
    Q_INVOKABLE void chooseOutput(const QString &id);
    // The outputs there are now, and the default among them.
    void setOutputs(const QList<Output> &outputs, const QByteArray &defaultId);
    static constexpr int maxPresets() { return 9; }
    int presetCount() const { return static_cast<int>(m_presets.size()); }
    int presetRevision() const { return m_presetRevision; }
    int undoSlot() const { return m_undo.isEmpty() ? -1 : m_undo.last().slot; }
    bool undoIsDelete() const { return !m_undo.isEmpty() && m_undo.last().isDelete; }
    int configRevision() const { return m_configRevision; }
    const RampConfig &config() const { return m_config; }
    int practiceMinutes() const { return m_practiceMinutes; }
    int practiceRemaining() const { return static_cast<int>((m_practiceLeftMs + 999) / 1000); }

    void setStartBpm(int bpm);
    void setEndBpm(int bpm);
    void setBeatsPerBar(int beats);
    void setRampBars(int bars);
    void setRampSeconds(int seconds);
    void setStepSeconds(int seconds);
    void setStepBpm(int step);
    void setBarsPerStep(int bars);
    void setSubdivision(int clicks);
    void setAccents(int mask);
    void setSilentBeats(int mask);
    void setGap(int play, int mute);
    void setMuted(bool muted);
    void setVolume(int percent);
    void setRampEnd(int end);
    void setVisualOffset(int ms);
    void setPracticeMinutes(int minutes);

    Q_INVOKABLE void togglePlay();
    Q_INVOKABLE void stop();
    Q_INVOKABLE void cycleRampMode();
    Q_INVOKABLE void setRampMode(int mode);
    Q_INVOKABLE void cycleRampEnd();
    // The next way to end, or the one before, round and round.
    Q_INVOKABLE void nudgeRampEnd(int delta);
    Q_INVOKABLE void toggleRampByTime();
    Q_INVOKABLE void setRampByTime(bool byTime);
    Q_INVOKABLE void toggleGlass();
    Q_INVOKABLE void cycleView();
    // Shows this view, by its name (one of views).
    Q_INVOKABLE void setView(const QString &name);
    Q_INVOKABLE void nudgeStartBpm(int delta);
    Q_INVOKABLE void nudgeEndBpm(int delta);
    Q_INVOKABLE void nudgeBeatsPerBar(int delta);
    Q_INVOKABLE void nudgeRampBars(int delta);
    Q_INVOKABLE void nudgeRampSeconds(int delta);
    Q_INVOKABLE void nudgeStepSeconds(int delta);
    Q_INVOKABLE void nudgeStepBpm(int delta);
    Q_INVOKABLE void nudgeBarsPerStep(int delta);
    // The start tempo follows the taps: the average of the last few gaps.
    Q_INVOKABLE void tap();
    void tapAt(qint64 ms);
    // A beat goes normal → accented → silent → normal.
    Q_INVOKABLE void cycleBeat(int beatIndex);
    Q_INVOKABLE void cycleGap();
    Q_INVOKABLE void nudgeGapMute(int delta);
    Q_INVOKABLE void toggleMute();
    Q_INVOKABLE void cycleSubdivision();
    Q_INVOKABLE void nudgeSubdivision(int delta);
    Q_INVOKABLE void nudgeVolume(int delta);
    Q_INVOKABLE void nudgeVisualOffset(int delta);
    // Off, then 5, 10, 15, 20, 30, 45 and 60 minutes.
    Q_INVOKABLE void cyclePracticeMinutes();
    Q_INVOKABLE void nudgePracticeMinutes(int delta);
    // The whole practice is left again.
    Q_INVOKABLE void restartPractice();
    // Counts this much practice, while playing; at the end the clicks stop
    // and the bell rings. The tests call it to skip ahead.
    void spendPractice(qint64 ms);
    // The clicks are on this output now (its id and name), as the audio
    // opens on it; the tests call it without a device.
    void useOutput(const QByteArray &id, const QString &name);
    Q_INVOKABLE QVariantMap preset(int slot) const;
    // Replaces a preset with the settings now, or adds them past the last.
    Q_INVOKABLE void savePreset(int slot);
    Q_INVOKABLE void deletePreset(int slot);
    Q_INVOKABLE void undoPreset();
    // Whether the settings now are the ones this slot holds.
    Q_INVOKABLE bool presetIsCurrent(int slot) const;
    Q_INVOKABLE void loadPreset(int slot);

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
    void rampByTimeChanged();
    void rampSecondsChanged();
    void stepSecondsChanged();
    void stepBpmChanged();
    void barsPerStepChanged();
    void subdivisionChanged();
    void accentsChanged();
    void volumeChanged();
    // It was changed here, not by another program or another output.
    void volumeSet();
    void rampProgressChanged();
    void pulseChanged();
    void glassChanged();
    void viewChanged();
    void presetsChanged();
    void rampEndChanged();
    // The ramp has reached its end tempo.
    void rampFinished();
    // A tap of the tempo, and how many in a row so far.
    void tapped(int count);
    void configRevisionChanged();
    void audioFailedChanged();
    void gapChanged();
    void silentBarChanged();
    void mutedChanged();
    void visualOffsetChanged();
    // The clicks moved to another output (not when the first one opens).
    void outputChanged();
    void outputsChanged();
    void practiceMinutesChanged();
    void practiceRemainingChanged();
    // The practice timer ran out: the clicks stopped and the bell rang.
    void practiceFinished();

private:
    std::unique_ptr<QSettings> settings() const;
    QVariantMap settingsMap() const;
    void applySettings(const QVariantMap &values);
    void saveSettings();
    void configChanged();
    void showPosition(const ClockPosition &position);
    void onTick();
    void updateAudioConfig();
    void ensureAudio();
    void openAudio();
    void closeAudio();
    void readOutputs();
    void switchOutput();
    void moveClicks();
    // Where the clicks should go: the one picked if it is connected, or
    // the default. The id is empty if there is none.
    Output wantedOutput() const;
    // What to ask PipeWire for: nothing for the default, which it follows.
    QByteArray wantedTarget() const;
    void setAudioFailed(bool failed);
    void applyVolume();
    void followSpeaker();
    bool openPipeWire();
    void onOutputLost(int serial);
    // How long after it is rendered the sound now is heard.
    qint64 heardAfterMs() const;
    void storePresets();

    QString m_settingsFile;
    RampConfig m_config;
    bool m_playing = false;
    double m_bpm = 80.0;
    int m_beat = 1;
    int m_bar = 1;
    int m_beats = 0;
    RampProgress m_progress;
    int m_pulse = 0;
    bool m_silentBar = false;
    bool m_muted = false;
    bool m_goalReached = false;
    bool m_stopAtEnd = false;
    bool m_glass = true;
    QString m_view;
    int m_presetRevision = 0;
    int m_configRevision = 0;
    QList<QVariantMap> m_presets;
    // What undoPreset brings back, the latest last.
    struct PresetUndo {
        int slot;
        bool isDelete;
        QVariantMap preset;
    };
    QList<PresetUndo> m_undo;

    int m_volume = 85;
    std::unique_ptr<SpeakerVolume> m_speaker;
    QByteArray m_speakerId;
    int m_speakerVolume = -1;
    bool m_speakerMuted = false;
    int m_practiceMinutes = 0;
    qint64 m_practiceLeftMs = 0;
    // Time played since the practice was last counted.
    QElapsedTimer m_practiceClock;
    QList<qint64> m_taps;
    int m_tapCount = 0;
    QElapsedTimer m_tapClock;

    // What the clicks have reached, as rendered: shown once the output has
    // played it, heardAfterMs() later, so the beats on screen land with the sound.
    struct Rendered {
        qint64 at;
        ClockPosition position;
    };
    QList<Rendered> m_rendered;
    int m_visualOffset = 0;
    // Each output delays its sound by its own amount, which PipeWire tells
    // (a Bluetooth speaker's is far more than a screen's). What the ear
    // still finds off is set by hand, kept by the output's id and back with
    // it. With no output to tell by, there is one setting.
    QHash<QByteArray, int> m_visualOffsets;
    int m_defaultVisualOffset = 0;
    QString m_outputName;
    QList<Output> m_outputs;
    QByteArray m_defaultId;
    // The output picked, and its name for when it is not connected.
    QByteArray m_chosenId;
    QString m_chosenName;
    // What the PipeWire stream now open was asked to go to.
    QByteArray m_target;

    QTimer m_timer;
    QTimer m_saveTimer;
    // Without audio the beats follow this clock instead, so the metronome
    // still shows them.
    QElapsedTimer m_clock;
    qint64 m_clockTicks = 0;
    BeatClock m_silentClock{1000, 0};

    // The clicks go to the default output, and move when it changes.
    QAudioFormat m_format;
    QByteArray m_deviceId;
    // The output: PipeWire's, or Qt's where that is not to be had.
    std::unique_ptr<PipeWireOutput> m_pipewire;
    QAudioSink *m_sink = nullptr;
    // Counts the outputs opened, so word from one already gone is ignored;
    // and tries again after one was lost.
    int m_outputSerial = 0;
    QTimer m_retry;
    QMediaDevices *m_devices = nullptr;
    std::unique_ptr<ClickAudioGenerator> m_audioSource;
    bool m_audioOff = false;
    bool m_audioFailed = false;
};
