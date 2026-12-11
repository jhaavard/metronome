#pragma once

#include <QAudioFormat>
#include <QAudioSink>
#include <QByteArray>
#include <QElapsedTimer>
#include <QObject>
#include <QVariantMap>
#include <QTimer>
#include <algorithm>
#include <array>
#include <memory>

class ClickAudioGenerator;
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
    bool countIn = false; // a bar at the start tempo before the ramp begins
    int silentBeats = 0;  // bit i set: beat i+1 sounds no click (its subdivisions still do)
    // Gap training: gapPlay bars with clicks, then gapMute bars without; off when gapMute is 0.
    int gapPlay = 0;
    int gapMute = 0;
};

// The ways to group n eighths into twos and threes, fewest groups first, as
// text like "3+2+2". Empty below two.
QStringList groupingsFor(int beats);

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

// Where the clicks are: beats is how many have sounded (0 before the first),
// bars how many bars have begun.
struct ClockPosition {
    int beats = 0;
    int beatInBar = 0; // from 0
    int bars = 0;
    int beatsIntoRamp = 0;
    double secondsIntoRamp = 0;
    bool countingIn = false;
    bool silentBar = false; // a gap bar, with no clicks
};

// Counts ticks at a fixed rate (audio frames, or milliseconds when there is
// no audio) and says on which tick each beat starts, following the ramp.
// Switching the mode, or between bars and time, starts the ramp again from
// the next beat, so the tempo never jumps. A new number of beats per bar
// starts with the next bar.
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
        return countingIn() ? 0.0 : static_cast<double>(m_ticks - m_rampStartTick) / m_rate;
    }
    // Still in the bar before the ramp starts.
    bool countingIn() const { return m_beats - 1 < m_rampStartBeat; }
    int beatInBar() const { return m_beatInBar; }
    int bars() const { return m_bars; }
    bool silentBar() const { return m_silentBar; }
    ClockPosition position() const {
        return {m_beats, m_beatInBar, m_bars, beatsIntoRamp(), secondsIntoRamp(), countingIn(), m_silentBar};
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
    int m_countInBars = 0;
    bool m_silentBar = false;
};

class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool playing READ playing NOTIFY playingChanged)
    Q_PROPERTY(double bpm READ bpm NOTIFY bpmChanged)
    Q_PROPERTY(int startBpm READ startBpm WRITE setStartBpm NOTIFY startBpmChanged)
    Q_PROPERTY(int endBpm READ endBpm WRITE setEndBpm NOTIFY endBpmChanged)
    Q_PROPERTY(int beatsPerBar READ beatsPerBar WRITE setBeatsPerBar NOTIFY beatsPerBarChanged)
    Q_PROPERTY(int noteValue READ noteValue NOTIFY meterChanged)
    Q_PROPERTY(QString grouping READ grouping NOTIFY meterChanged)
    Q_PROPERTY(QStringList groupings READ groupings NOTIFY meterChanged)
    Q_PROPERTY(int groupStarts READ groupStarts NOTIFY meterChanged)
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
    Q_PROPERTY(int volume READ volume NOTIFY volumeChanged)
    Q_PROPERTY(int sound READ sound NOTIFY soundChanged)
    Q_PROPERTY(double rampFraction READ rampFraction NOTIFY rampProgressChanged)
    Q_PROPERTY(int rampRemaining READ rampRemaining NOTIFY rampProgressChanged)
    Q_PROPERTY(int pulse READ pulse NOTIFY pulseChanged)
    Q_PROPERTY(QString rampModeName READ rampModeName NOTIFY rampModeChanged)
    Q_PROPERTY(bool glass READ glass NOTIFY glassChanged)
    Q_PROPERTY(int visualization READ visualization NOTIFY visualizationChanged)
    Q_PROPERTY(bool audioFailed READ audioFailed NOTIFY audioFailedChanged)
    Q_PROPERTY(int visualOffset READ visualOffset NOTIFY visualOffsetChanged)
    Q_PROPERTY(int rampEnd READ rampEnd NOTIFY rampEndChanged)
    Q_PROPERTY(bool countIn READ countIn NOTIFY countInChanged)
    Q_PROPERTY(bool countingIn READ countingIn NOTIFY countingInChanged)
    Q_PROPERTY(int practiceSeconds READ practiceSeconds NOTIFY practiceChanged)
    Q_PROPERTY(int practiceBars READ practiceBars NOTIFY practiceChanged)
    Q_PROPERTY(int practiceGoal READ practiceGoal NOTIFY practiceGoalChanged)
    Q_PROPERTY(int presetSlots READ presetSlots CONSTANT)
    Q_PROPERTY(int presetRevision READ presetRevision NOTIFY presetsChanged)
    Q_PROPERTY(int configRevision READ configRevision NOTIFY configRevisionChanged)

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
    // A bar of quarters (4) or of eighths (8); in eighths, the beats come in
    // groups of two and three, and the tempo counts eighths.
    int noteValue() const { return m_noteValue; }
    QString grouping() const { return m_grouping; }
    QStringList groupings() const { return m_noteValue == 8 ? groupingsFor(m_config.beatsPerBar) : QStringList(); }
    // Bit i set: a group starts on beat i+1.
    int groupStarts() const;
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
    bool muted() const { return m_muted; }
    int volume() const { return m_volume; }
    int sound() const { return m_sound; }
    double rampFraction() const { return m_progress.fraction; }
    int rampRemaining() const { return m_progress.remaining; }
    int pulse() const { return m_pulse; }
    QString rampModeName() const;
    bool glass() const { return m_glass; }
    // How the beats are drawn: Balls, Pendulum, Ring or Pulse.
    enum Visualization { Balls = 0, Pendulum = 1, Ring = 2, Pulse = 3 };
    Q_ENUM(Visualization)
    int visualization() const { return m_visualization; }
    bool audioFailed() const { return m_audioFailed; }
    int rampEnd() const { return m_config.rampEnd; }
    bool countIn() const { return m_config.countIn; }
    bool countingIn() const { return m_countingIn; }
    // Milliseconds the beats on screen are moved against the clicks: positive later.
    int visualOffset() const { return m_visualOffset; }
    // Time spent playing since the app started (or the timer was reset), the
    // bars played in it, and a goal in minutes (0 for none).
    int practiceSeconds() const;
    int practiceBars() const { return m_practiceBars; }
    int practiceGoal() const { return m_practiceGoal; }
    int presetSlots() const { return static_cast<int>(m_presets.size()); }
    int presetRevision() const { return m_presetRevision; }
    int configRevision() const { return m_configRevision; }
    const RampConfig &config() const { return m_config; }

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
    void setNoteValue(int value);
    void setGrouping(const QString &grouping);
    void setGap(int play, int mute);
    void setMuted(bool muted);
    void setVolume(int percent);
    void setSound(int sound);
    void setRampEnd(int end);
    void setCountIn(bool countIn);
    void setVisualOffset(int ms);

    Q_INVOKABLE void togglePlay();
    Q_INVOKABLE void stop();
    Q_INVOKABLE void cycleRampMode();
    Q_INVOKABLE void setRampMode(int mode);
    Q_INVOKABLE void cycleRampEnd();
    Q_INVOKABLE void toggleCountIn();
    Q_INVOKABLE void toggleRampByTime();
    Q_INVOKABLE void toggleGlass();
    Q_INVOKABLE void cycleVisualization();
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
    Q_INVOKABLE void toggleNoteValue();
    Q_INVOKABLE void cycleGrouping();
    Q_INVOKABLE void cycleGap();
    Q_INVOKABLE void nudgeGapMute(int delta);
    Q_INVOKABLE void toggleMute();
    Q_INVOKABLE void resetPractice();
    Q_INVOKABLE void nudgePracticeGoal(int minutes);
    Q_INVOKABLE void cycleSubdivision();
    Q_INVOKABLE void nudgeSubdivision(int delta);
    Q_INVOKABLE void nudgeSound(int delta);
    Q_INVOKABLE void cycleSound();
    Q_INVOKABLE void nudgeVolume(int delta);
    Q_INVOKABLE void nudgeVisualOffset(int delta);
    Q_INVOKABLE QVariantMap preset(int slot) const;
    // Saving keeps the slot's name.
    Q_INVOKABLE void savePreset(int slot);
    Q_INVOKABLE void renamePreset(int slot, const QString &name);
    Q_INVOKABLE void deletePreset(int slot);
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
    void soundChanged();
    void rampProgressChanged();
    void pulseChanged();
    void glassChanged();
    void visualizationChanged();
    void presetsChanged();
    void rampEndChanged();
    void countInChanged();
    void countingInChanged();
    // The ramp has reached its end tempo.
    void rampFinished();
    // A tap of the tempo, and how many in a row so far.
    void tapped(int count);
    void configRevisionChanged();
    void audioFailedChanged();
    void gapChanged();
    void meterChanged();
    void practiceChanged();
    void practiceGoalChanged();
    void practiceGoalReached();
    void silentBarChanged();
    void mutedChanged();
    void visualOffsetChanged();

private:
    std::unique_ptr<QSettings> settings() const;
    QVariantMap settingsMap() const;
    void applySettings(const QVariantMap &values);
    void saveSettings();
    void setRampByTime(bool byTime);
    void configChanged();
    void showPosition(const ClockPosition &position);
    void onTick();
    void updateAudioConfig();
    void ensureAudio();
    void openAudio();
    void closeAudio();
    void followDefaultOutput();
    void setAudioFailed(bool failed);
    void applyVolume();
    void storePreset(int slot);
    void updatePractice();

    QString m_settingsFile;
    RampConfig m_config;
    bool m_playing = false;
    double m_bpm = 80.0;
    int m_beat = 1;
    int m_bar = 1;
    int m_beats = 0;
    RampProgress m_progress;
    int m_pulse = 0;
    bool m_countingIn = false;
    bool m_silentBar = false;
    bool m_muted = false;
    int m_noteValue = 4;
    qint64 m_practiceMs = 0;
    int m_practiceBars = 0;
    int m_practiceBarMark = 0;
    int m_shownPracticeSeconds = 0;
    int m_practiceGoal = 0;
    bool m_goalReached = false;
    QString m_grouping;
    bool m_stopAtEnd = false;
    bool m_glass = true;
    int m_visualization = Balls;
    int m_presetRevision = 0;
    int m_configRevision = 0;
    std::array<QVariantMap, 9> m_presets;

    int m_volume = 85;
    int m_sound = 0;
    QList<qint64> m_taps;
    int m_tapCount = 0;
    QElapsedTimer m_tapClock;

    // What the clicks have reached, as rendered: shown once the output has
    // played it, m_latencyMs later, so the beats on screen land with the sound.
    struct Rendered {
        qint64 at;
        ClockPosition position;
    };
    QList<Rendered> m_rendered;
    qint64 m_latencyMs = 0;
    int m_visualOffset = 0;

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
    QAudioSink *m_sink = nullptr;
    QMediaDevices *m_devices = nullptr;
    std::unique_ptr<ClickAudioGenerator> m_audioSource;
    bool m_audioOff = false;
    bool m_audioFailed = false;
};
