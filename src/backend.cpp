#include "backend.h"

#include <QMediaDevices>
#include <QSettings>
#include <QSpan>
#include <QtMath>
#include <algorithm>
#include <atomic>
#include <cmath>
#include <type_traits>

static void composeGroups(int left, QList<int> &groups, QList<QList<int>> &out) {
    if (left == 0) {
        out << groups;
        return;
    }
    for (const int part : {3, 2}) {
        if (part > left)
            continue;
        groups << part;
        composeGroups(left - part, groups, out);
        groups.removeLast();
    }
}

QStringList groupingsFor(int beats) {
    if (beats < 2)
        return {};
    QList<QList<int>> all;
    QList<int> groups;
    composeGroups(beats, groups, all);
    std::stable_sort(all.begin(), all.end(), [](const QList<int> &a, const QList<int> &b) { return a.size() < b.size(); });
    QStringList names;
    for (const QList<int> &grouping : all) {
        QStringList parts;
        for (const int part : grouping)
            parts << QString::number(part);
        names << parts.join(QLatin1Char('+'));
    }
    return names;
}

double tempoAt(const RampConfig &c, int beatsIn, double secondsIn) {
    beatsIn = std::max(0, beatsIn);
    secondsIn = std::max(0.0, secondsIn);
    const int beatsPerBar = std::max(1, c.beatsPerBar);
    if (c.mode == Backend::Continuous) {
        const double progress = c.byTime
            ? secondsIn / std::max(1, c.rampSeconds)
            : static_cast<double>(beatsIn) / std::max(1, c.rampBars * beatsPerBar);
        return c.startBpm + (c.endBpm - c.startBpm) * std::min(1.0, progress);
    }
    if (c.mode == Backend::Step) {
        // After every interval, move stepBpm toward the end tempo and stay there.
        const qint64 steps = c.byTime
            ? static_cast<qint64>(secondsIn / std::max(1, c.stepSeconds))
            : beatsIn / beatsPerBar / std::max(1, c.barsPerStep);
        const qint64 moved = std::min<qint64>(steps * c.stepBpm, std::abs(c.endBpm - c.startBpm));
        return c.startBpm + (c.endBpm >= c.startBpm ? moved : -moved);
    }
    return c.startBpm;
}

RampProgress rampProgress(const RampConfig &c, int beatsIn, double secondsIn) {
    if (c.mode != Backend::Continuous && c.mode != Backend::Step)
        return {};
    const int beatsPerBar = std::max(1, c.beatsPerBar);
    const int steps = (std::abs(c.endBpm - c.startBpm) + c.stepBpm - 1) / std::max(1, c.stepBpm);
    if (c.byTime) {
        const double total = c.mode == Backend::Continuous ? c.rampSeconds : steps * c.stepSeconds;
        const double left = std::max(0.0, total - std::max(0.0, secondsIn));
        return {total > 0 ? left / total : 0.0, static_cast<int>(std::ceil(left))};
    }
    const int totalBeats = (c.mode == Backend::Continuous ? c.rampBars : steps * c.barsPerStep) * beatsPerBar;
    const int left = std::max(0, totalBeats - std::max(0, beatsIn));
    return {totalBeats > 0 ? static_cast<double>(left) / totalBeats : 0.0, (left + beatsPerBar - 1) / beatsPerBar};
}

void BeatClock::restart() {
    m_untilBeat = m_leadIn;
    m_ticks = 0;
    m_beats = 0;
    m_interval = 0;
    m_sinceBeat = 0;
    m_nextSubdivision = 1;
    m_rampStartBeat = 0;
    m_rampStartTick = 0;
    m_mode = -1;
    m_byTime = false;
    m_started = false;
    m_beatInBar = 0;
    m_barLength = 1;
    m_bars = 0;
    m_countInBars = 0;
    m_silentBar = false;
}

BeatClock::Event BeatClock::tick(const RampConfig &config) {
    if (!m_started) {
        // A count-in is a bar before the ramp's first beat.
        m_started = true;
        m_rampStartBeat = config.countIn ? std::max(1, config.beatsPerBar) : 0;
        m_countInBars = config.countIn ? 1 : 0;
    } else if (!countingIn() && (config.mode != m_mode || config.byTime != m_byTime)) {
        // A new mode starts its ramp on the next beat.
        m_rampStartBeat = m_beats;
    }
    m_mode = config.mode;
    m_byTime = config.byTime;

    Event event = None;
    if (m_untilBeat <= 0) {
        ++m_beats;
        event = Beat;
        if (m_beats == 1 || m_beatInBar + 1 >= m_barLength) {
            m_beatInBar = 0;
            m_barLength = std::max(1, config.beatsPerBar);
            ++m_bars;
            // Gap bars count from the end of the count-in.
            const int bar = m_bars - 1 - m_countInBars;
            const int cycle = config.gapPlay + config.gapMute;
            m_silentBar = config.gapPlay > 0 && config.gapMute > 0 && bar >= 0 && bar % cycle >= config.gapPlay;
        } else {
            ++m_beatInBar;
        }
        if (m_beats - 1 == m_rampStartBeat) {
            m_rampStartTick = m_ticks;
        } else if (config.rampEnd == Backend::Loop && config.mode != Backend::Off && !countingIn()
                   && rampProgress(config, beatsIntoRamp(), secondsIntoRamp()).remaining == 0) {
            // Through the ramp: start it again from this beat.
            m_rampStartBeat = m_beats - 1;
            m_rampStartTick = m_ticks;
        }
        const double bpm = std::max(1.0, tempoAt(config, beatsIntoRamp(), secondsIntoRamp()));
        m_interval = std::llround(60.0 * m_rate / bpm);
        m_untilBeat = m_interval;
        m_sinceBeat = 0;
        m_nextSubdivision = 1;
    } else if (m_beats > 0 && m_nextSubdivision < config.subdivision
               && m_sinceBeat * config.subdivision >= m_nextSubdivision * m_interval) {
        // Evenly between this beat and the next.
        ++m_nextSubdivision;
        event = Subdivision;
    }
    --m_untilBeat;
    ++m_sinceBeat;
    // Ramp time counts from the first beat, not from the lead-in.
    if (m_beats > 0)
        ++m_ticks;
    return event;
}

namespace {

enum ClickKind { Accent, Normal, Offbeat };

// One sample of a click, or NaN once it has ended. The sounds are Beep (a
// short sine) and Wood (two inharmonic partials, like a block); an accent is
// louder, a subdivision quieter.
double clickSample(int sound, ClickKind kind, int position, int rate) {
    const double t = static_cast<double>(position) / rate;
    const double level = kind == Accent ? 1.0 : kind == Normal ? 0.64 : 0.36;
    switch (sound) {
    case 1: {
        if (t > 0.045)
            return std::nan("");
        const double f = kind == Accent ? 1050.0 : 1400.0;
        return 0.4 * level * std::exp(-t * 110.0)
            * (std::sin(2.0 * M_PI * f * t) + 0.5 * std::sin(2.0 * M_PI * f * 2.76 * t));
    }
    default: {
        if (t > (kind == Accent ? 0.035 : 0.025))
            return std::nan("");
        const double f = kind == Accent ? 1760.0 : 880.0;
        return 0.55 * level * std::exp(-t * (kind == Accent ? 55.0 : 70.0)) * std::sin(2.0 * M_PI * f * t);
    }
    }
}

} // namespace

class ClickAudioGenerator {
public:
    explicit ClickAudioGenerator(const QAudioFormat &format)
        // A lead-in of one callback period, so the first click never lands in a
        // buffer that was already being rendered when Start was pressed.
        : m_format(format), m_clock(format.sampleRate(), std::max(1, format.sampleRate() / 20)) {}

    bool start(QAudioSink *sink) {
        switch (m_format.sampleFormat()) {
        case QAudioFormat::UInt8:
            sink->start([this](QSpan<quint8> samples) { render(samples); });
            break;
        case QAudioFormat::Int16:
            sink->start([this](QSpan<qint16> samples) { render(samples); });
            break;
        case QAudioFormat::Int32:
            sink->start([this](QSpan<qint32> samples) { render(samples); });
            break;
        case QAudioFormat::Float:
            sink->start([this](QSpan<float> samples) { render(samples); });
            break;
        default:
            return false;
        }
        return sink->error() == QtAudio::NoError && sink->state() != QtAudio::StoppedState;
    }

    void setConfig(const RampConfig &c) {
        m_startBpm.store(c.startBpm, std::memory_order_relaxed);
        m_endBpm.store(c.endBpm, std::memory_order_relaxed);
        m_beatsPerBar.store(c.beatsPerBar, std::memory_order_relaxed);
        m_rampMode.store(c.mode, std::memory_order_relaxed);
        m_rampBars.store(c.rampBars, std::memory_order_relaxed);
        m_rampByTime.store(c.byTime, std::memory_order_relaxed);
        m_rampSeconds.store(c.rampSeconds, std::memory_order_relaxed);
        m_stepSeconds.store(c.stepSeconds, std::memory_order_relaxed);
        m_stepBpm.store(c.stepBpm, std::memory_order_relaxed);
        m_barsPerStep.store(c.barsPerStep, std::memory_order_relaxed);
        m_subdivision.store(c.subdivision, std::memory_order_relaxed);
        m_accents.store(c.accents, std::memory_order_relaxed);
        m_rampEnd.store(c.rampEnd, std::memory_order_relaxed);
        m_countIn.store(c.countIn, std::memory_order_relaxed);
        m_silentBeats.store(c.silentBeats, std::memory_order_relaxed);
        m_gapPlay.store(c.gapPlay, std::memory_order_relaxed);
        m_gapMute.store(c.gapMute, std::memory_order_relaxed);
    }

    void setSound(int sound) { m_sound.store(sound, std::memory_order_relaxed); }

    void startMetronome() {
        publish({});
        m_generation.fetch_add(1, std::memory_order_acq_rel);
        m_playing.store(true, std::memory_order_release);
    }

    void stopMetronome() {
        m_playing.store(false, std::memory_order_release);
        m_generation.fetch_add(1, std::memory_order_acq_rel);
    }

    // Where the clicks are, as of the last buffer rendered.
    ClockPosition position() const {
        ClockPosition p;
        p.beats = m_beatCount.load(std::memory_order_acquire);
        p.beatInBar = m_beatInBar.load(std::memory_order_relaxed);
        p.bars = m_bars.load(std::memory_order_relaxed);
        p.beatsIntoRamp = m_beatsIntoRamp.load(std::memory_order_relaxed);
        p.secondsIntoRamp = m_secondsIntoRamp.load(std::memory_order_relaxed);
        p.countingIn = m_countingIn.load(std::memory_order_relaxed);
        p.silentBar = m_silentBar.load(std::memory_order_relaxed);
        return p;
    }

private:
    RampConfig loadConfig() const {
        RampConfig c;
        c.startBpm = m_startBpm.load(std::memory_order_relaxed);
        c.endBpm = m_endBpm.load(std::memory_order_relaxed);
        c.beatsPerBar = std::max(1, m_beatsPerBar.load(std::memory_order_relaxed));
        c.mode = m_rampMode.load(std::memory_order_relaxed);
        c.rampBars = m_rampBars.load(std::memory_order_relaxed);
        c.byTime = m_rampByTime.load(std::memory_order_relaxed);
        c.rampSeconds = m_rampSeconds.load(std::memory_order_relaxed);
        c.stepSeconds = m_stepSeconds.load(std::memory_order_relaxed);
        c.stepBpm = m_stepBpm.load(std::memory_order_relaxed);
        c.barsPerStep = m_barsPerStep.load(std::memory_order_relaxed);
        c.subdivision = m_subdivision.load(std::memory_order_relaxed);
        c.accents = m_accents.load(std::memory_order_relaxed);
        c.rampEnd = m_rampEnd.load(std::memory_order_relaxed);
        c.countIn = m_countIn.load(std::memory_order_relaxed);
        c.silentBeats = m_silentBeats.load(std::memory_order_relaxed);
        c.gapPlay = m_gapPlay.load(std::memory_order_relaxed);
        c.gapMute = m_gapMute.load(std::memory_order_relaxed);
        return c;
    }

    template<typename T>
    void render(QSpan<T> samples) {
        std::fill(samples.begin(), samples.end(), silence<T>());
        if (!m_playing.load(std::memory_order_acquire))
            return;

        const int generation = m_generation.load(std::memory_order_acquire);
        if (generation != m_audioGeneration) {
            m_audioGeneration = generation;
            m_clock.restart();
            m_clickPosition = -1;
        }

        // One snapshot of the settings per buffer.
        const RampConfig config = loadConfig();
        const int channels = std::max(1, m_format.channelCount());
        const qsizetype frameCount = samples.size() / channels;
        const int sampleRate = m_format.sampleRate();
        const int sound = m_sound.load(std::memory_order_relaxed);
        for (qsizetype frame = 0; frame < frameCount; ++frame) {
            const BeatClock::Event event = m_clock.tick(config);
            const bool silent = m_clock.silentBar()
                             || (event == BeatClock::Beat && (config.silentBeats >> m_clock.beatInBar()) & 1);
            if (event != BeatClock::None && !silent) {
                m_clickKind = event == BeatClock::Subdivision ? Offbeat
                            : (config.accents >> m_clock.beatInBar()) & 1 ? Accent : Normal;
                m_clickPosition = 0;
            }

            double value = 0.0;
            if (m_clickPosition >= 0) {
                value = clickSample(sound, m_clickKind, m_clickPosition++, sampleRate);
                if (std::isnan(value)) {
                    value = 0.0;
                    m_clickPosition = -1;
                }
            }

            const T sample = convert<T>(value);
            for (int channel = 0; channel < channels; ++channel)
                samples[frame * channels + channel] = sample;
        }

        publish(m_clock.position());
    }

    void publish(const ClockPosition &p) {
        m_beatInBar.store(p.beatInBar, std::memory_order_relaxed);
        m_bars.store(p.bars, std::memory_order_relaxed);
        m_beatsIntoRamp.store(p.beatsIntoRamp, std::memory_order_relaxed);
        m_secondsIntoRamp.store(p.secondsIntoRamp, std::memory_order_relaxed);
        m_countingIn.store(p.countingIn, std::memory_order_relaxed);
        m_silentBar.store(p.silentBar, std::memory_order_relaxed);
        m_beatCount.store(p.beats, std::memory_order_release);
    }

    template<typename T>
    static T silence() {
        if constexpr (std::is_same_v<T, quint8>)
            return 128;
        return T{};
    }

    template<typename T>
    static T convert(double value) {
        if constexpr (std::is_same_v<T, float>)
            return static_cast<float>(value);
        else if constexpr (std::is_same_v<T, quint8>)
            return static_cast<quint8>(std::clamp(value * 127.0 + 128.0, 0.0, 255.0));
        else if constexpr (std::is_same_v<T, qint16>)
            return static_cast<qint16>(value * 32767.0);
        else
            return static_cast<qint32>(value * 2147483647.0);
    }

    QAudioFormat m_format;
    std::atomic<int> m_startBpm{80};
    std::atomic<int> m_endBpm{120};
    std::atomic<int> m_beatsPerBar{4};
    std::atomic<int> m_rampMode{Backend::Off};
    std::atomic<int> m_rampBars{16};
    std::atomic<bool> m_rampByTime{false};
    std::atomic<int> m_rampSeconds{300};
    std::atomic<int> m_stepSeconds{5};
    std::atomic<int> m_stepBpm{2};
    std::atomic<int> m_barsPerStep{4};
    std::atomic<int> m_subdivision{1};
    std::atomic<int> m_accents{1};
    std::atomic<int> m_rampEnd{Backend::Hold};
    std::atomic<bool> m_countIn{false};
    std::atomic<int> m_silentBeats{0};
    std::atomic<int> m_gapPlay{0};
    std::atomic<int> m_gapMute{0};
    std::atomic<int> m_sound{0};
    std::atomic<bool> m_playing{false};
    std::atomic<int> m_generation{0};
    std::atomic<int> m_beatCount{0};
    std::atomic<int> m_beatInBar{0};
    std::atomic<int> m_bars{0};
    std::atomic<int> m_beatsIntoRamp{0};
    std::atomic<double> m_secondsIntoRamp{0};
    std::atomic<bool> m_countingIn{false};
    std::atomic<bool> m_silentBar{false};
    // Only the audio thread touches these.
    BeatClock m_clock;
    int m_audioGeneration = 0;
    int m_clickPosition = -1;
    ClickKind m_clickKind = Normal;
};

namespace {

// The settings a preset holds, and that are kept between runs.
const QStringList &configKeys() {
    static const QStringList keys{"startBpm", "endBpm", "beatsPerBar", "rampMode", "rampByTime", "rampBars",
                                  "rampSeconds", "stepSeconds", "stepBpm", "barsPerStep", "subdivision",
                                  "accents", "rampEnd", "countIn", "silentBeats", "gapPlay", "gapMute", "noteValue", "grouping"};
    return keys;
}

} // namespace

Backend::Backend(const QString &settingsFile, QObject *parent) : QObject(parent), m_settingsFile(settingsFile) {
    auto stored = settings();
    for (int i = 0; i < static_cast<int>(m_presets.size()); ++i) {
        stored->beginGroup(QStringLiteral("presets/%1").arg(i + 1));
        if (stored->value(QStringLiteral("saved"), false).toBool()) {
            QVariantMap saved{{QStringLiteral("saved"), true},
                              {QStringLiteral("name"), stored->value(QStringLiteral("name")).toString()}};
            for (const QString &key : configKeys())
                if (stored->contains(key))
                    saved.insert(key, stored->value(key));
            m_presets[static_cast<size_t>(i)] = saved;
        }
        stored->endGroup();
    }

    // Whatever was set when the app last closed.
    stored->beginGroup(QStringLiteral("current"));
    QVariantMap current;
    for (const QString &key : stored->childKeys())
        current.insert(key, stored->value(key));
    stored->endGroup();
    applySettings(current);
    m_glass = current.value(QStringLiteral("glass"), m_glass).toBool();
    m_volume = std::clamp(current.value(QStringLiteral("volume"), m_volume).toInt(), 0, 100);
    m_muted = current.value(QStringLiteral("muted"), false).toBool();
    m_practiceGoal = std::clamp(current.value(QStringLiteral("practiceGoal"), 0).toInt(), 0, 180);
    m_sound = std::clamp(current.value(QStringLiteral("sound"), m_sound).toInt(), 0, 1);
    m_visualization = std::clamp(current.value(QStringLiteral("visualization"), m_visualization).toInt(),
                                 int(Balls), int(Pulse));
    m_visualOffset = std::clamp(current.value(QStringLiteral("visualOffset"), 0).toInt(), -200, 200);
    stored.reset();

    m_saveTimer.setSingleShot(true);
    m_saveTimer.setInterval(500);
    connect(&m_saveTimer, &QTimer::timeout, this, &Backend::saveSettings);

    m_timer.setTimerType(Qt::PreciseTimer);
    m_timer.setInterval(10);
    connect(&m_timer, &QTimer::timeout, this, &Backend::onTick);

    // Offscreen / CI runs have no usable audio device; skip clicks there.
    m_audioOff = qEnvironmentVariable("QT_QPA_PLATFORM") == QLatin1String("offscreen");

    // Open the output stream while the app is idle. Starting it on the first
    // beat can take long enough for the click to be lost on some audio servers.
    ensureAudio();
    if (!m_audioOff) {
        m_devices = new QMediaDevices(this);
        connect(m_devices, &QMediaDevices::audioOutputsChanged, this, &Backend::followDefaultOutput);
    }
    configChanged();
    m_saveTimer.stop();
}

Backend::~Backend() {
    if (m_saveTimer.isActive())
        saveSettings();
    // The audio callback captures m_audioSource, so stop it before the owned
    // generator is destroyed with the rest of this object.
    if (m_sink)
        m_sink->stop();
}

std::unique_ptr<QSettings> Backend::settings() const {
    if (m_settingsFile.isEmpty())
        return std::make_unique<QSettings>();
    return std::make_unique<QSettings>(m_settingsFile, QSettings::IniFormat);
}

QVariantMap Backend::settingsMap() const {
    return {
        {QStringLiteral("startBpm"), m_config.startBpm},
        {QStringLiteral("endBpm"), m_config.endBpm},
        {QStringLiteral("beatsPerBar"), m_config.beatsPerBar},
        {QStringLiteral("rampMode"), m_config.mode},
        {QStringLiteral("rampByTime"), m_config.byTime},
        {QStringLiteral("rampBars"), m_config.rampBars},
        {QStringLiteral("rampSeconds"), m_config.rampSeconds},
        {QStringLiteral("stepSeconds"), m_config.stepSeconds},
        {QStringLiteral("stepBpm"), m_config.stepBpm},
        {QStringLiteral("barsPerStep"), m_config.barsPerStep},
        {QStringLiteral("subdivision"), m_config.subdivision},
        {QStringLiteral("accents"), m_config.accents},
        {QStringLiteral("rampEnd"), m_config.rampEnd},
        {QStringLiteral("countIn"), m_config.countIn},
        {QStringLiteral("silentBeats"), m_config.silentBeats},
        {QStringLiteral("gapPlay"), m_config.gapPlay},
        {QStringLiteral("gapMute"), m_config.gapMute},
        {QStringLiteral("noteValue"), m_noteValue},
        {QStringLiteral("grouping"), m_grouping},
    };
}

void Backend::applySettings(const QVariantMap &values) {
    auto get = [&](const char *key, int fallback) { return values.value(QLatin1String(key), fallback).toInt(); };
    setRampMode(get("rampMode", m_config.mode));
    setRampByTime(values.value(QStringLiteral("rampByTime"), m_config.byTime).toBool());
    setStartBpm(get("startBpm", m_config.startBpm));
    setEndBpm(get("endBpm", m_config.endBpm));
    setBeatsPerBar(get("beatsPerBar", m_config.beatsPerBar));
    // The meter before the accents, which it would otherwise set.
    setNoteValue(get("noteValue", m_noteValue));
    setGrouping(values.value(QStringLiteral("grouping"), m_grouping).toString());
    setRampBars(get("rampBars", m_config.rampBars));
    setRampSeconds(get("rampSeconds", m_config.rampSeconds));
    setStepSeconds(get("stepSeconds", m_config.stepSeconds));
    setStepBpm(get("stepBpm", m_config.stepBpm));
    setBarsPerStep(get("barsPerStep", m_config.barsPerStep));
    setSubdivision(get("subdivision", m_config.subdivision));
    setAccents(get("accents", m_config.accents));
    setRampEnd(get("rampEnd", m_config.rampEnd));
    setCountIn(values.value(QStringLiteral("countIn"), m_config.countIn).toBool());
    setSilentBeats(get("silentBeats", m_config.silentBeats));
    setGap(get("gapPlay", m_config.gapPlay), get("gapMute", m_config.gapMute));
}

void Backend::saveSettings() {
    m_saveTimer.stop();
    auto stored = settings();
    stored->beginGroup(QStringLiteral("current"));
    const QVariantMap values = settingsMap();
    for (auto it = values.cbegin(); it != values.cend(); ++it)
        stored->setValue(it.key(), it.value());
    stored->setValue(QStringLiteral("glass"), m_glass);
    stored->setValue(QStringLiteral("volume"), m_volume);
    stored->setValue(QStringLiteral("muted"), m_muted);
    stored->setValue(QStringLiteral("practiceGoal"), m_practiceGoal);
    stored->setValue(QStringLiteral("sound"), m_sound);
    stored->setValue(QStringLiteral("visualization"), m_visualization);
    stored->setValue(QStringLiteral("visualOffset"), m_visualOffset);
    stored->endGroup();
}

// Every change to the settings: the clicks follow it, it is saved, and while
// stopped the display shows where the next start begins.
void Backend::configChanged() {
    ++m_configRevision;
    emit configRevisionChanged();
    updateAudioConfig();
    m_saveTimer.start();
    if (!m_playing)
        showPosition({});
}

QString Backend::rampModeName() const {
    switch (m_config.mode) {
    case Continuous:
        return QStringLiteral("continuous");
    case Step:
        return QStringLiteral("step");
    default:
        return QStringLiteral("off");
    }
}

static QString minutesAndSeconds(int total) {
    total = std::max(1, total);
    return QStringLiteral("%1:%2").arg(total / 60).arg(total % 60, 2, 10, QLatin1Char('0'));
}

QString Backend::rampTimeLabel() const { return minutesAndSeconds(m_config.rampSeconds); }
QString Backend::stepTimeLabel() const { return minutesAndSeconds(m_config.stepSeconds); }

// Each setter clamps, and does nothing more when the value stays the same.
#define TEMPO_SETTER(name, field, low, high, signal) \
    void Backend::name(int value) {                  \
        value = std::clamp(value, low, high);        \
        if (m_config.field == value)                 \
            return;                                  \
        m_config.field = value;                      \
        emit signal();                               \
        configChanged();                             \
    }

TEMPO_SETTER(setStartBpm, startBpm, 30, 300, startBpmChanged)
TEMPO_SETTER(setEndBpm, endBpm, 30, 300, endBpmChanged)
TEMPO_SETTER(setRampBars, rampBars, 1, 256, rampBarsChanged)
TEMPO_SETTER(setRampSeconds, rampSeconds, 15, 60 * 60, rampSecondsChanged)
TEMPO_SETTER(setStepSeconds, stepSeconds, 1, 60 * 60, stepSecondsChanged)
TEMPO_SETTER(setStepBpm, stepBpm, 1, 30, stepBpmChanged)
TEMPO_SETTER(setBarsPerStep, barsPerStep, 1, 64, barsPerStepChanged)
TEMPO_SETTER(setSubdivision, subdivision, 1, 6, subdivisionChanged)
TEMPO_SETTER(setAccents, accents, 0, (1 << 12) - 1, accentsChanged)
TEMPO_SETTER(setSilentBeats, silentBeats, 0, (1 << 12) - 1, accentsChanged)
#undef TEMPO_SETTER

void Backend::setBeatsPerBar(int beats) {
    beats = std::clamp(beats, 1, 12);
    if (m_config.beatsPerBar == beats)
        return;
    m_config.beatsPerBar = beats;
    emit beatsPerBarChanged();
    emit meterChanged();
    // In eighths, a new length is grouped afresh.
    if (m_noteValue == 8)
        setGrouping({});
    configChanged();
}

int Backend::groupStarts() const {
    if (m_grouping.isEmpty())
        return 1;
    int mask = 0;
    int beat = 0;
    for (const QString &part : m_grouping.split(QLatin1Char('+'))) {
        mask |= 1 << beat;
        beat += part.toInt();
    }
    return mask;
}

void Backend::setNoteValue(int value) {
    value = value == 8 ? 8 : 4;
    if (m_noteValue == value)
        return;
    m_noteValue = value;
    if (value == 8) {
        m_grouping.clear();
        setGrouping({});
    } else {
        m_grouping.clear();
        setAccents(1);
    }
    emit meterChanged();
    configChanged();
}

// An unknown grouping, or none, is the first there is. Each group's first beat
// is accented.
void Backend::setGrouping(const QString &grouping) {
    const QStringList all = groupings();
    const QString next = all.contains(grouping) ? grouping : all.value(0);
    if (m_grouping == next)
        return;
    m_grouping = next;
    setAccents(groupStarts());
    setSilentBeats(m_config.silentBeats & ~groupStarts());
    emit meterChanged();
    configChanged();
}

void Backend::toggleNoteValue() { setNoteValue(m_noteValue == 8 ? 4 : 8); }

void Backend::cycleGrouping() {
    const QStringList all = groupings();
    if (all.size() > 1)
        setGrouping(all.value((all.indexOf(m_grouping) + 1) % all.size()));
}

void Backend::setRampMode(int mode) {
    mode = std::clamp(mode, int(Off), int(Step));
    if (m_config.mode == mode)
        return;
    m_config.mode = mode;
    emit rampModeChanged();
    configChanged();
}

void Backend::setRampEnd(int end) {
    end = std::clamp(end, int(Hold), int(StopAtEnd));
    if (m_config.rampEnd == end)
        return;
    m_config.rampEnd = end;
    emit rampEndChanged();
    configChanged();
}

void Backend::setCountIn(bool countIn) {
    if (m_config.countIn == countIn)
        return;
    m_config.countIn = countIn;
    emit countInChanged();
    configChanged();
}

void Backend::cycleRampEnd() { setRampEnd((m_config.rampEnd + 1) % 3); }
void Backend::toggleCountIn() { setCountIn(!m_config.countIn); }

void Backend::setRampByTime(bool byTime) {
    if (m_config.byTime == byTime)
        return;
    m_config.byTime = byTime;
    emit rampByTimeChanged();
    configChanged();
}

void Backend::nudgeStartBpm(int delta) { setStartBpm(m_config.startBpm + delta); }
void Backend::nudgeEndBpm(int delta) { setEndBpm(m_config.endBpm + delta); }
void Backend::nudgeBeatsPerBar(int delta) { setBeatsPerBar(m_config.beatsPerBar + delta); }
void Backend::nudgeRampBars(int delta) { setRampBars(m_config.rampBars + delta); }
void Backend::nudgeRampSeconds(int delta) { setRampSeconds(m_config.rampSeconds + delta); }
void Backend::nudgeStepSeconds(int delta) { setStepSeconds(m_config.stepSeconds + delta); }
void Backend::nudgeStepBpm(int delta) { setStepBpm(m_config.stepBpm + delta); }
void Backend::nudgeBarsPerStep(int delta) { setBarsPerStep(m_config.barsPerStep + delta); }
void Backend::cycleBeat(int beatIndex) {
    if (beatIndex < 0 || beatIndex >= 12)
        return;
    const int bit = 1 << beatIndex;
    if (m_config.silentBeats & bit) {
        setSilentBeats(m_config.silentBeats & ~bit);
    } else if (m_config.accents & bit) {
        setAccents(m_config.accents & ~bit);
        setSilentBeats(m_config.silentBeats | bit);
    } else {
        setAccents(m_config.accents | bit);
    }
}

void Backend::setGap(int play, int mute) {
    mute = std::clamp(mute, 0, 16);
    play = mute == 0 ? 0 : std::clamp(play, 1, 16);
    if (m_config.gapPlay == play && m_config.gapMute == mute)
        return;
    m_config.gapPlay = play;
    m_config.gapMute = mute;
    emit gapChanged();
    configChanged();
}

// Off, then a bar on and a bar off, two and two, four and four.
void Backend::cycleGap() {
    const int next = m_config.gapMute == 0 ? 1 : m_config.gapPlay * 2;
    if (next > 4 || m_config.gapPlay != m_config.gapMute)
        setGap(0, 0);
    else
        setGap(next, next);
}

void Backend::nudgeGapMute(int delta) {
    if (m_config.gapMute == 0 && delta > 0)
        setGap(1, delta);
    else
        setGap(m_config.gapPlay, m_config.gapMute + delta);
}

void Backend::toggleMute() { setMuted(!m_muted); }

int Backend::practiceSeconds() const {
    return static_cast<int>((m_practiceMs + (m_playing ? m_clock.elapsed() : 0)) / 1000);
}

void Backend::resetPractice() {
    m_practiceMs = m_playing ? -m_clock.elapsed() : 0;
    m_practiceBars = 0;
    m_goalReached = false;
    updatePractice();
    emit practiceChanged();
}

void Backend::nudgePracticeGoal(int minutes) {
    const int goal = std::clamp(m_practiceGoal + minutes, 0, 180);
    if (goal == m_practiceGoal)
        return;
    m_practiceGoal = goal;
    m_goalReached = goal > 0 && practiceSeconds() >= goal * 60;
    emit practiceGoalChanged();
    m_saveTimer.start();
}

// Says when the shown time moves on a second, and when the goal is reached.
void Backend::updatePractice() {
    const int seconds = practiceSeconds();
    if (seconds != m_shownPracticeSeconds) {
        m_shownPracticeSeconds = seconds;
        emit practiceChanged();
    }
    if (m_practiceGoal > 0 && !m_goalReached && seconds >= m_practiceGoal * 60) {
        m_goalReached = true;
        emit practiceGoalReached();
    }
}

void Backend::setMuted(bool muted) {
    if (m_muted == muted)
        return;
    m_muted = muted;
    applyVolume();
    emit mutedChanged();
    m_saveTimer.start();
}

void Backend::applyVolume() {
    if (m_sink)
        m_sink->setVolume(m_muted ? 0.0
                                  : QtAudio::convertVolume(m_volume / 100.0, QtAudio::LogarithmicVolumeScale,
                                                           QtAudio::LinearVolumeScale));
}
void Backend::cycleSubdivision() { setSubdivision(m_config.subdivision % 6 + 1); }
void Backend::cycleSound() { setSound((m_sound + 1) % 2); }
void Backend::nudgeSubdivision(int delta) { setSubdivision(m_config.subdivision + delta); }
void Backend::nudgeSound(int delta) { setSound(((m_sound + delta) % 2 + 2) % 2); }
void Backend::nudgeVolume(int delta) { setVolume(m_volume + delta); }
void Backend::nudgeVisualOffset(int delta) { setVisualOffset(m_visualOffset + delta); }

void Backend::setVisualOffset(int ms) {
    ms = std::clamp(ms, -200, 200);
    if (m_visualOffset == ms)
        return;
    m_visualOffset = ms;
    emit visualOffsetChanged();
    m_saveTimer.start();
}

void Backend::setVolume(int percent) {
    percent = std::clamp(percent, 0, 100);
    if (m_volume == percent)
        return;
    m_volume = percent;
    applyVolume();
    emit volumeChanged();
    m_saveTimer.start();
}

void Backend::setSound(int sound) {
    sound = std::clamp(sound, 0, 1);
    if (m_sound == sound)
        return;
    m_sound = sound;
    if (m_audioSource)
        m_audioSource->setSound(m_sound);
    emit soundChanged();
    m_saveTimer.start();
}

void Backend::tap() {
    if (!m_tapClock.isValid())
        m_tapClock.start();
    tapAt(m_tapClock.elapsed());
}

// A pause of two seconds starts a new count.
void Backend::tapAt(qint64 ms) {
    if (!m_taps.isEmpty() && (ms - m_taps.last() > 2000 || ms <= m_taps.last()))
        m_taps.clear();
    m_taps << ms;
    m_tapCount = m_taps.size() == 1 ? 1 : m_tapCount + 1;
    emit tapped(m_tapCount);
    while (m_taps.size() > 5)
        m_taps.removeFirst();
    if (m_taps.size() < 2)
        return;
    const double gap = static_cast<double>(m_taps.last() - m_taps.first()) / (m_taps.size() - 1);
    setStartBpm(static_cast<int>(std::lround(60000.0 / gap)));
}

QVariantMap Backend::preset(int slot) const {
    if (slot < 0 || slot >= static_cast<int>(m_presets.size()))
        return {};
    return m_presets[static_cast<size_t>(slot)];
}

void Backend::savePreset(int slot) {
    if (slot < 0 || slot >= static_cast<int>(m_presets.size()))
        return;

    QVariantMap saved = settingsMap();
    saved.insert(QStringLiteral("saved"), true);
    saved.insert(QStringLiteral("name"), m_presets[static_cast<size_t>(slot)].value(QStringLiteral("name")));
    m_presets[static_cast<size_t>(slot)] = saved;
    storePreset(slot);
}

void Backend::renamePreset(int slot, const QString &name) {
    if (slot < 0 || slot >= presetSlots() || !preset(slot).value(QStringLiteral("saved")).toBool())
        return;
    const QString trimmed = name.simplified().left(40);
    if (preset(slot).value(QStringLiteral("name")).toString() == trimmed)
        return;
    m_presets[static_cast<size_t>(slot)].insert(QStringLiteral("name"), trimmed);
    storePreset(slot);
}

void Backend::deletePreset(int slot) {
    if (slot < 0 || slot >= presetSlots())
        return;
    m_presets[static_cast<size_t>(slot)].clear();
    storePreset(slot);
}

// Writes a slot as it is now, or takes it away when it is empty.
void Backend::storePreset(int slot) {
    const QVariantMap &saved = m_presets[static_cast<size_t>(slot)];
    auto stored = settings();
    stored->remove(QStringLiteral("presets/%1").arg(slot + 1));
    if (!saved.isEmpty()) {
        stored->beginGroup(QStringLiteral("presets/%1").arg(slot + 1));
        for (auto it = saved.cbegin(); it != saved.cend(); ++it)
            stored->setValue(it.key(), it.value());
        stored->endGroup();
    }
    ++m_presetRevision;
    emit presetsChanged();
}

bool Backend::presetIsCurrent(int slot) const {
    const QVariantMap saved = preset(slot);
    if (!saved.value(QStringLiteral("saved"), false).toBool())
        return false;
    // Stored values come back as text, so compare them as text. A setting
    // older presets lack counts as matching.
    const QVariantMap now = settingsMap();
    for (auto it = now.cbegin(); it != now.cend(); ++it)
        if (saved.value(it.key(), it.value()).toString() != it.value().toString())
            return false;
    return true;
}

void Backend::loadPreset(int slot) {
    const QVariantMap saved = preset(slot);
    if (!saved.value(QStringLiteral("saved"), false).toBool())
        return;
    stop();
    applySettings(saved);
}

void Backend::cycleRampMode() { setRampMode((m_config.mode + 1) % 3); }
void Backend::toggleRampByTime() { setRampByTime(!m_config.byTime); }

void Backend::toggleGlass() {
    m_glass = !m_glass;
    emit glassChanged();
    m_saveTimer.start();
}

void Backend::cycleVisualization() {
    m_visualization = (m_visualization + 1) % 4;
    emit visualizationChanged();
    m_saveTimer.start();
}

void Backend::togglePlay() {
    if (m_playing) {
        stop();
        return;
    }

    m_playing = true;
    m_clock.start();
    m_practiceBarMark = 0;
    m_rendered.clear();
    ensureAudio();
    updateAudioConfig();
    if (m_audioSource) {
        m_audioSource->startMetronome();
    } else {
        m_silentClock.restart();
        m_clockTicks = 0;
    }
    showPosition({});
    emit playingChanged();
    m_timer.start();
}

void Backend::stop() {
    if (!m_playing)
        return;
    m_timer.stop();
    if (m_audioSource)
        m_audioSource->stopMetronome();
    m_practiceMs += m_clock.elapsed();
    m_playing = false;
    showPosition({});
    emit playingChanged();
}

// The beat, bar, tempo and ramp progress for a position.
void Backend::showPosition(const ClockPosition &p) {
    const int beats = p.beats;
    const int beatsIntoRamp = p.beatsIntoRamp;
    const double secondsIntoRamp = p.secondsIntoRamp;
    const bool countingIn = p.countingIn;
    if (countingIn != m_countingIn) {
        m_countingIn = countingIn;
        emit countingInChanged();
    }
    if (p.silentBar != m_silentBar) {
        m_silentBar = p.silentBar;
        emit silentBarChanged();
    }
    if (m_playing && p.bars > m_practiceBarMark) {
        m_practiceBars += p.bars - m_practiceBarMark;
        m_practiceBarMark = p.bars;
        emit practiceChanged();
    }
    const int beat = p.beatInBar + 1;
    const int bar = std::max(1, p.bars);
    if (bar != m_bar) {
        m_bar = bar;
        emit barChanged();
    }
    if (beat != m_beat) {
        m_beat = beat;
        emit beatChanged();
    }
    const double bpm = std::clamp(tempoAt(m_config, beatsIntoRamp, secondsIntoRamp), 30.0, 300.0);
    if (!qFuzzyCompare(m_bpm, bpm)) {
        m_bpm = bpm;
        emit bpmChanged();
    }
    // A new beat pulses the view even when the beat number stays the same
    // (one beat per bar). It comes after the tempo, so a view timing the beat
    // that just began reads that beat's tempo.
    for (; m_beats < beats; ++m_beats) {
        ++m_pulse;
        emit pulseChanged();
    }
    m_beats = beats;

    const RampProgress progress = rampProgress(m_config, beatsIntoRamp, secondsIntoRamp);
    const bool finished = m_playing && !countingIn && m_config.mode != Off && m_progress.remaining > 0
                          && progress.remaining == 0;
    if (!qFuzzyCompare(1.0 + progress.fraction, 1.0 + m_progress.fraction) || progress.remaining != m_progress.remaining) {
        m_progress = progress;
        emit rampProgressChanged();
    }
    if (finished) {
        emit rampFinished();
        // Stopped by onTick once this position is shown, not from inside it.
        m_stopAtEnd = m_config.rampEnd == StopAtEnd;
    }
}

void Backend::onTick() {
    if (!m_playing)
        return;
    if (m_audioSource) {
        const qint64 now = m_clock.elapsed();
        m_rendered.append({now, m_audioSource->position()});
        const qint64 delay = std::clamp<qint64>(m_latencyMs + m_visualOffset, 0, 600);
        qsizetype heard = -1;
        while (heard + 1 < m_rendered.size() && m_rendered[heard + 1].at <= now - delay)
            ++heard;
        if (heard >= 0) {
            const ClockPosition position = m_rendered[heard].position;
            m_rendered.remove(0, heard);
            showPosition(position);
        }
    } else {
        for (const qint64 now = m_clock.elapsed(); m_clockTicks < now; ++m_clockTicks)
            m_silentClock.tick(m_config);
        showPosition(m_silentClock.position());
    }
    updatePractice();
    if (m_stopAtEnd) {
        m_stopAtEnd = false;
        stop();
    }
}

void Backend::updateAudioConfig() {
    if (m_audioSource)
        m_audioSource->setConfig(m_config);
}

void Backend::setAudioFailed(bool failed) {
    if (m_audioFailed == failed)
        return;
    m_audioFailed = failed;
    emit audioFailedChanged();
}

// Opens the output once, while idle; and again if it failed, in case a
// device has come since.
void Backend::ensureAudio() {
    if (!m_sink && !m_audioOff)
        openAudio();
}

static bool canRender(const QAudioFormat &format) {
    switch (format.sampleFormat()) {
    case QAudioFormat::UInt8:
    case QAudioFormat::Int16:
    case QAudioFormat::Int32:
    case QAudioFormat::Float:
        return true;
    default:
        return false;
    }
}

// Starts the clicks on the default output. An existing generator is kept, so
// clicks that are playing carry on where they were.
void Backend::openAudio() {
    const QAudioDevice device = QMediaDevices::defaultAudioOutput();
    // Use the output's native format to avoid format rejection or conversion
    // delays when PipeWire selects a different device or profile.
    const QAudioFormat format = device.isNull() ? QAudioFormat() : device.preferredFormat();
    if (!canRender(format)) {
        setAudioFailed(true);
        return;
    }
    if (m_audioSource && format != m_format)
        m_audioSource.reset();
    m_format = format;
    m_deviceId = device.id();

    m_sink = new QAudioSink(device, m_format, this);
    applyVolume();
    if (!m_audioSource) {
        m_audioSource = std::make_unique<ClickAudioGenerator>(m_format);
        m_audioSource->setConfig(m_config);
        m_audioSource->setSound(m_sound);
    }
    // The callback emits a continuous sample stream (silence between clicks),
    // and schedules each onset against the audio device's sample clock.
    if (!m_audioSource->start(m_sink)) {
        closeAudio();
        m_audioSource.reset();
        setAudioFailed(true);
        return;
    }
    setAudioFailed(false);
    // What the output holds before it is heard.
    m_latencyMs = std::clamp<qint64>(m_format.durationForBytes(m_sink->bufferSize()) / 1000, 0, 400);
}

void Backend::closeAudio() {
    if (!m_sink)
        return;
    // The callback uses the generator, so it stops before anything else goes.
    m_sink->stop();
    m_sink->deleteLater();
    m_sink = nullptr;
    m_deviceId.clear();
}

// Headphones plugged in, or another output chosen: the clicks move to the
// new default. In the same format they carry on; otherwise playing starts
// again on the new output.
void Backend::followDefaultOutput() {
    const QAudioDevice device = QMediaDevices::defaultAudioOutput();
    if (m_sink && device.id() == m_deviceId)
        return;
    const bool seamless = m_sink && m_audioSource && !device.isNull() && device.preferredFormat() == m_format;
    const bool wasPlaying = m_playing;
    if (!seamless)
        stop();
    closeAudio();
    if (!seamless)
        m_audioSource.reset();
    openAudio();
    if (wasPlaying && !seamless)
        togglePlay();
    m_rendered.clear();
}
