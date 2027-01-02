#include "backend.h"
#include "pipewireoutput.h"
#include "speakervolume.h"
#include "views.h"

#include <QMediaDevices>
#include <QSettings>
#include <QSpan>
#include <QtMath>
#include <algorithm>
#include <atomic>
#include <cmath>
#include <type_traits>
#include <utility>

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
    m_silentBar = false;
}

BeatClock::Event BeatClock::tick(const RampConfig &config) {
    if (!m_started) {
        // A count-in is a bar before the ramp's first beat.
        m_started = true;
        m_rampStartBeat = 0;
    } else if (config.mode != m_mode || config.byTime != m_byTime) {
        // A new mode starts its ramp on the next beat.
        m_rampStartBeat = m_beats;
    }
    m_mode = config.mode;
    m_byTime = config.byTime;

    Event event = None;
    if (m_untilBeat <= 0) {
        ++m_beats;
        event = Beat;
        // A new number of beats per bar starts a bar at once, from beat 1.
        if (m_beats == 1 || m_beatInBar + 1 >= m_barLength || config.beatsPerBar != m_barLength) {
            m_beatInBar = 0;
            m_barLength = std::max(1, config.beatsPerBar);
            ++m_bars;
            const int bar = m_bars - 1;
            const int cycle = config.gapPlay + config.gapMute;
            m_silentBar = config.gapPlay > 0 && config.gapMute > 0 && bar >= 0 && bar % cycle >= config.gapPlay;
        } else {
            ++m_beatInBar;
        }
        if (m_beats - 1 == m_rampStartBeat) {
            m_rampStartTick = m_ticks;
        } else if (config.rampEnd == Backend::Loop && config.mode != Backend::Off && !rampPending()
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

// One sample of a click, or NaN once it has ended: a short sine beep, an
// accent higher and louder, a subdivision quieter.
double clickSample(ClickKind kind, int position, int rate) {
    const double t = static_cast<double>(position) / rate;
    const double level = kind == Accent ? 1.0 : kind == Normal ? 0.64 : 0.36;
    if (t > (kind == Accent ? 0.035 : 0.025))
        return std::nan("");
    const double f = kind == Accent ? 1760.0 : 880.0;
    return 0.55 * level * std::exp(-t * (kind == Accent ? 55.0 : 70.0)) * std::sin(2.0 * M_PI * f * t);
}

} // namespace

// A small bowl struck twice, the second time softer, ringing on for a few
// seconds: each of its partials (a bowl's, not in tune with each other) is a
// pair a little apart, so the ring shimmers, and the higher ones die away
// first. The strikes start softly, and the end fades to nothing.
QList<float> bellSound(int sampleRate) {
    struct Partial {
        double ratio, level, decay, beat;
    };
    static constexpr Partial partials[] = {
        {1.0, 1.0, 2.0, 1.1}, {2.76, 0.38, 1.0, 1.7}, {5.40, 0.14, 0.5, 2.3}, {8.93, 0.05, 0.28, 3.1}};
    static constexpr double base = 528.0;
    static constexpr struct {
        double at, level;
    } strikes[] = {{0.0, 1.0}, {1.5, 0.7}};
    static constexpr double length = 7.0;
    static constexpr double attack = 0.004;
    static constexpr double fade = 2.0;

    const int rate = std::max(1, sampleRate);
    QList<float> samples(static_cast<qsizetype>(length * rate));
    double peak = 0;
    QList<double> values(samples.size());
    for (qsizetype i = 0; i < samples.size(); ++i) {
        const double t = static_cast<double>(i) / rate;
        double value = 0;
        for (const auto &strike : strikes) {
            const double s = t - strike.at;
            if (s < 0)
                continue;
            double ring = 0;
            for (const Partial &p : partials) {
                const double f = base * p.ratio;
                ring += p.level * std::exp(-s / p.decay)
                        * (std::sin(2 * M_PI * f * s) + 0.5 * std::sin(2 * M_PI * (f + p.beat) * s));
            }
            const double onset = s < attack ? std::pow(std::sin(M_PI / 2 * s / attack), 2) : 1.0;
            value += strike.level * onset * ring;
        }
        if (t > length - fade)
            value *= 0.5 * (1 + std::cos(M_PI * (t - (length - fade)) / fade));
        values[i] = value;
        peak = std::max(peak, std::abs(value));
    }
    // As loud as an accented click at its loudest.
    const double gain = peak > 0 ? 0.55 / peak : 0;
    for (qsizetype i = 0; i < samples.size(); ++i)
        samples[i] = static_cast<float>(values[i] * gain);
    return samples;
}

class ClickAudioGenerator {
public:
    explicit ClickAudioGenerator(const QAudioFormat &format)
        // A lead-in of one callback period, so the first click never lands in a
        // buffer that was already being rendered when Start was pressed.
        : m_format(format), m_clock(format.sampleRate(), std::max(1, format.sampleRate() / 20)),
          m_bell(bellSound(format.sampleRate())) {}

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
        m_silentBeats.store(c.silentBeats, std::memory_order_relaxed);
        m_gapPlay.store(c.gapPlay, std::memory_order_relaxed);
        m_gapMute.store(c.gapMute, std::memory_order_relaxed);
    }

    void startMetronome() {
        publish({});
        m_generation.fetch_add(1, std::memory_order_acq_rel);
        m_playing.store(true, std::memory_order_release);
    }

    void stopMetronome() {
        m_playing.store(false, std::memory_order_release);
        m_generation.fetch_add(1, std::memory_order_acq_rel);
    }

    // Muted, the clicks are silent; the bell still rings.
    void setClicksMuted(bool muted) { m_clicksMuted.store(muted, std::memory_order_relaxed); }

    // Rings the bell from its start, playing or not.
    void ringBell() { m_bellRings.fetch_add(1, std::memory_order_acq_rel); }

    // How loud, from 0 to 1.
    void setGain(double gain) { m_gain.store(gain, std::memory_order_relaxed); }

    // Fills interleaved float samples, for PipeWire.
    void renderFloat(float *samples, int frames) {
        render(QSpan<float>(samples, qsizetype(frames) * std::max(1, m_format.channelCount())));
    }
    // How much was asked for last, in ms.
    double chunkMs() const { return m_chunkFrames.load(std::memory_order_relaxed) * 1000.0 / m_format.sampleRate(); }

    // Where the clicks are, as of the last buffer rendered.
    ClockPosition position() const {
        ClockPosition p;
        p.beats = m_beatCount.load(std::memory_order_acquire);
        p.beatInBar = m_beatInBar.load(std::memory_order_relaxed);
        p.bars = m_bars.load(std::memory_order_relaxed);
        p.beatsIntoRamp = m_beatsIntoRamp.load(std::memory_order_relaxed);
        p.secondsIntoRamp = m_secondsIntoRamp.load(std::memory_order_relaxed);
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
        c.silentBeats = m_silentBeats.load(std::memory_order_relaxed);
        c.gapPlay = m_gapPlay.load(std::memory_order_relaxed);
        c.gapMute = m_gapMute.load(std::memory_order_relaxed);
        return c;
    }

    template<typename T>
    void render(QSpan<T> samples) {
        std::fill(samples.begin(), samples.end(), silence<T>());
        m_chunkFrames.store(int(samples.size() / std::max(1, m_format.channelCount())), std::memory_order_relaxed);
        const int rings = m_bellRings.load(std::memory_order_acquire);
        if (rings != m_bellRingsHeard) {
            m_bellRingsHeard = rings;
            m_bellPosition = 0;
        }
        const bool playing = m_playing.load(std::memory_order_acquire);
        if (!playing && m_bellPosition < 0)
            return;

        if (playing) {
            const int generation = m_generation.load(std::memory_order_acquire);
            if (generation != m_audioGeneration) {
                m_audioGeneration = generation;
                m_clock.restart();
                m_clickPosition = -1;
            }
        }

        // One snapshot of the settings per buffer.
        const RampConfig config = loadConfig();
        const bool muted = m_clicksMuted.load(std::memory_order_relaxed);
        const int channels = std::max(1, m_format.channelCount());
        const qsizetype frameCount = samples.size() / channels;
        const int sampleRate = m_format.sampleRate();
        const double gain = m_gain.load(std::memory_order_relaxed);
        for (qsizetype frame = 0; frame < frameCount; ++frame) {
            // Eased over a few ms, so changing it does not crackle.
            m_gainNow += (gain - m_gainNow) * 0.005;
            double value = 0.0;
            if (playing) {
                const BeatClock::Event event = m_clock.tick(config);
                const bool silent = muted || m_clock.silentBar()
                                 || (event == BeatClock::Beat && (config.silentBeats >> m_clock.beatInBar()) & 1);
                if (event != BeatClock::None && !silent) {
                    m_clickKind = event == BeatClock::Subdivision ? Offbeat
                                : (config.accents >> m_clock.beatInBar()) & 1 ? Accent : Normal;
                    m_clickPosition = 0;
                }

                if (m_clickPosition >= 0) {
                    value = clickSample(m_clickKind, m_clickPosition++, sampleRate);
                    if (std::isnan(value)) {
                        value = 0.0;
                        m_clickPosition = -1;
                    }
                }
            }
            if (m_bellPosition >= 0) {
                value += m_bell.value(m_bellPosition++);
                if (m_bellPosition >= m_bell.size())
                    m_bellPosition = -1;
            }

            const T sample = convert<T>(std::clamp(value * m_gainNow, -1.0, 1.0));
            for (int channel = 0; channel < channels; ++channel)
                samples[frame * channels + channel] = sample;
        }

        if (playing)
            publish(m_clock.position());
    }

    void publish(const ClockPosition &p) {
        m_beatInBar.store(p.beatInBar, std::memory_order_relaxed);
        m_bars.store(p.bars, std::memory_order_relaxed);
        m_beatsIntoRamp.store(p.beatsIntoRamp, std::memory_order_relaxed);
        m_secondsIntoRamp.store(p.secondsIntoRamp, std::memory_order_relaxed);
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
    std::atomic<double> m_gain{1};
    double m_gainNow = 1;
    std::atomic<int> m_chunkFrames{0};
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
    std::atomic<int> m_silentBeats{0};
    std::atomic<int> m_gapPlay{0};
    std::atomic<int> m_gapMute{0};
    std::atomic<bool> m_playing{false};
    std::atomic<int> m_generation{0};
    std::atomic<int> m_beatCount{0};
    std::atomic<int> m_beatInBar{0};
    std::atomic<int> m_bars{0};
    std::atomic<int> m_beatsIntoRamp{0};
    std::atomic<double> m_secondsIntoRamp{0};
    std::atomic<bool> m_silentBar{false};
    std::atomic<bool> m_clicksMuted{false};
    std::atomic<int> m_bellRings{0};
    // Only the audio thread touches these.
    BeatClock m_clock;
    int m_audioGeneration = 0;
    int m_clickPosition = -1;
    ClickKind m_clickKind = Normal;
    const QList<float> m_bell;
    int m_bellRingsHeard = 0;
    qsizetype m_bellPosition = -1;
};

namespace {

// The settings a preset holds, and that are kept between runs.
const QStringList &configKeys() {
    static const QStringList keys{"startBpm", "endBpm", "beatsPerBar", "rampMode", "rampByTime", "rampBars",
                                  "rampSeconds", "stepSeconds", "stepBpm", "barsPerStep", "subdivision",
                                  "accents", "rampEnd", "silentBeats", "gapPlay", "gapMute"};
    return keys;
}

} // namespace

// The view kept in the settings: by name, or by its number before views were
// kept by name; one that has gone falls back to the usual one.
static QString viewFromSettings(const QVariantMap &current) {
    static const QStringList numbered{"Balls", "Pendulum", "Ring", "Pulse", "Polygon", "Baton", "Drops",
                                      "Trace", "Bloom", "Liquid", "Tesseract", "Lissajous", "Tunnel"};
    QString name = current.contains(QStringLiteral("view"))
                             ? current.value(QStringLiteral("view")).toString()
                             : numbered.value(current.value(QStringLiteral("visualization"), -1).toInt());
    // Some views have been renamed: Zen was called Blank, and Heartbeat Trace.
    if (name == QStringLiteral("Blank"))
        name = QStringLiteral("Zen");
    else if (name == QStringLiteral("Trace"))
        name = QStringLiteral("Heartbeat");
    return Views::names().contains(name) ? name : Views::fallback();
}

QStringList Backend::views() const {
    return Views::names();
}

Backend::Backend(const QString &settingsFile, QObject *parent) : QObject(parent), m_settingsFile(settingsFile) {
    auto stored = settings();
    for (int i = 0; i < static_cast<int>(m_presets.size()); ++i) {
        stored->beginGroup(QStringLiteral("presets/%1").arg(i + 1));
        if (stored->value(QStringLiteral("saved"), false).toBool()) {
            QVariantMap saved{{QStringLiteral("saved"), true}};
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
    m_practiceMinutes = std::clamp(current.value(QStringLiteral("practiceMinutes"), 0).toInt(), 0, 180);
    m_practiceLeftMs = m_practiceMinutes * 60000LL;
    m_view = viewFromSettings(current);
    // Settings from before the output's delay was known (visualOffset and
    // visualSync) made up for a wrong one, so they are
    // left in the file but not read.
    m_visualOffset = std::clamp(current.value(QStringLiteral("syncTrim"), 0).toInt(), -200, 200);
    m_defaultVisualOffset = m_visualOffset;
    m_chosenId = current.value(QStringLiteral("output")).toString().toUtf8();
    m_chosenName = current.value(QStringLiteral("outputName")).toString();
    // The sync for each output, by its id (encoded, as an id may hold
    // characters a settings key cannot).
    stored->beginGroup(QStringLiteral("outputSync"));
    for (const QString &key : stored->childKeys())
        m_visualOffsets.insert(QByteArray::fromBase64(key.toLatin1(), QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals),
                               std::clamp(stored->value(key).toInt(), -200, 200));
    stored->endGroup();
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
    m_retry.setSingleShot(true);
    m_retry.setInterval(2000);
    connect(&m_retry, &QTimer::timeout, this, [this] {
        // Not into a run that goes on without sound.
        if (m_playing || (ensureAudio(), m_audioFailed))
            m_retry.start();
    });
    if (!m_audioOff) {
        m_devices = new QMediaDevices(this);
        connect(m_devices, &QMediaDevices::audioOutputsChanged, this, [this] {
            readOutputs();
            switchOutput();
        });
    }
    configChanged();
    m_saveTimer.stop();
}

Backend::~Backend() {
    if (m_saveTimer.isActive())
        saveSettings();
    // The audio callback captures m_audioSource, so stop it before the owned
    // generator is destroyed with the rest of this object.
    closeAudio();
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
        {QStringLiteral("silentBeats"), m_config.silentBeats},
        {QStringLiteral("gapPlay"), m_config.gapPlay},
        {QStringLiteral("gapMute"), m_config.gapMute},
    };
}

void Backend::applySettings(const QVariantMap &values) {
    auto get = [&](const char *key, int fallback) { return values.value(QLatin1String(key), fallback).toInt(); };
    setRampMode(get("rampMode", m_config.mode));
    setRampByTime(values.value(QStringLiteral("rampByTime"), m_config.byTime).toBool());
    setStartBpm(get("startBpm", m_config.startBpm));
    setEndBpm(get("endBpm", m_config.endBpm));
    setBeatsPerBar(get("beatsPerBar", m_config.beatsPerBar));
    setRampBars(get("rampBars", m_config.rampBars));
    setRampSeconds(get("rampSeconds", m_config.rampSeconds));
    setStepSeconds(get("stepSeconds", m_config.stepSeconds));
    setStepBpm(get("stepBpm", m_config.stepBpm));
    setBarsPerStep(get("barsPerStep", m_config.barsPerStep));
    setSubdivision(get("subdivision", m_config.subdivision));
    setAccents(get("accents", m_config.accents));
    setRampEnd(get("rampEnd", m_config.rampEnd));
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
    stored->setValue(QStringLiteral("practiceMinutes"), m_practiceMinutes);
    stored->remove(QStringLiteral("sound"));
    stored->setValue(QStringLiteral("view"), m_view);
    stored->remove(QStringLiteral("visualization"));
    stored->setValue(QStringLiteral("syncTrim"), m_defaultVisualOffset);
    stored->setValue(QStringLiteral("output"), QString::fromUtf8(m_chosenId));
    stored->setValue(QStringLiteral("outputName"), m_chosenName);
    stored->endGroup();
    stored->beginGroup(QStringLiteral("outputSync"));
    stored->remove(QString());
    for (auto it = m_visualOffsets.cbegin(); it != m_visualOffsets.cend(); ++it)
        stored->setValue(QString::fromLatin1(it.key().toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals)),
                         it.value());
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
    configChanged();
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

void Backend::cycleRampEnd() { nudgeRampEnd(1); }
void Backend::nudgeRampEnd(int delta) { setRampEnd(((m_config.rampEnd + delta) % 3 + 3) % 3); }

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

void Backend::toggleMute() {
    // Muted by the speaker or by the clicks, they are to be heard again.
    if (m_speakerMuted) {
        if (m_speaker)
            m_speaker->setMuted(false);
        const bool clicks = m_muted;
        m_speakerMuted = false;
        if (clicks)
            setMuted(false);
        else
            emit mutedChanged();
        return;
    }
    setMuted(!m_muted);
}

void Backend::setMuted(bool muted) {
    if (m_muted == muted)
        return;
    m_muted = muted;
    applyVolume();
    emit mutedChanged();
    m_saveTimer.start();
}

// Muting silences the clicks alone, in the generator, so the bell still rings.
void Backend::setSpeaker(int percent, bool muted) {
    const bool wasMuted = this->muted();
    const bool changed = percent != m_speakerVolume;
    m_speakerVolume = percent;
    m_speakerMuted = muted;
    applyVolume();
    if (changed)
        emit volumeChanged();
    if (wasMuted != this->muted())
        emit mutedChanged();
}

// Takes up the volume of the output the clicks go to, if it was picked and is
// not the default; until it is known, and otherwise, the volume is the clicks'.
void Backend::followSpeaker() {
    const QByteArray target = wantedTarget();
    const bool own = !target.isEmpty() && target != m_defaultId && m_pipewire;
    if (own && !m_speaker) {
        m_speaker = std::make_unique<SpeakerVolume>();
        connect(m_speaker.get(), &SpeakerVolume::changed, this, &Backend::setSpeaker);
        connect(m_speaker.get(), &SpeakerVolume::lost, this, [this] { setSpeaker(-1, false); });
    }
    if (m_speaker)
        m_speaker->follow(own ? target : QByteArray());
    if (!own || target != m_speakerId)
        setSpeaker(-1, false);
    m_speakerId = own ? target : QByteArray();
}

void Backend::applyVolume() {
    if (m_audioSource) {
        m_audioSource->setClicksMuted(m_muted);
        m_audioSource->setGain(QtAudio::convertVolume((m_speakerVolume >= 0 ? 100 : m_volume) / 100.0, QtAudio::LogarithmicVolumeScale,
                                                      QtAudio::LinearVolumeScale));
    }
}
void Backend::cycleSubdivision() { setSubdivision(m_config.subdivision % 6 + 1); }
void Backend::nudgeSubdivision(int delta) { setSubdivision(m_config.subdivision + delta); }
void Backend::nudgeVolume(int delta) { setVolume(volume() + delta); }
void Backend::nudgeVisualOffset(int delta) { setVisualOffset(m_visualOffset + delta); }

void Backend::setVisualOffset(int ms) {
    ms = std::clamp(ms, -200, 200);
    if (m_visualOffset == ms)
        return;
    m_visualOffset = ms;
    // Kept for the output playing now, or for any output when there is
    // none to tell.
    if (m_deviceId.isEmpty())
        m_defaultVisualOffset = ms;
    else
        m_visualOffsets.insert(m_deviceId, ms);
    emit visualOffsetChanged();
    m_saveTimer.start();
}

void Backend::setVolume(int percent) {
    if (m_speakerVolume >= 0) {
        // One turned up past 100% elsewhere may come down, but not go up.
        percent = std::clamp(percent, 0, std::max(100, m_speakerVolume));
        if (percent == m_speakerVolume)
            return;
        m_speakerVolume = percent;
        if (m_speaker)
            m_speaker->setVolume(percent);
        emit volumeChanged();
        emit volumeSet();
        return;
    }
    percent = std::clamp(percent, 0, 100);
    if (m_volume == percent)
        return;
    m_volume = percent;
    applyVolume();
    emit volumeChanged();
    emit volumeSet();
    m_saveTimer.start();
}

void Backend::setPracticeMinutes(int minutes) {
    minutes = std::clamp(minutes, 0, 180);
    if (m_practiceMinutes == minutes)
        return;
    m_practiceMinutes = minutes;
    emit practiceMinutesChanged();
    restartPractice();
    m_saveTimer.start();
}

void Backend::cyclePracticeMinutes() {
    static constexpr int lengths[] = {5, 10, 15, 20, 30, 45, 60};
    for (int minutes : lengths) {
        if (minutes > m_practiceMinutes) {
            setPracticeMinutes(minutes);
            return;
        }
    }
    setPracticeMinutes(0);
}

void Backend::nudgePracticeMinutes(int delta) { setPracticeMinutes(m_practiceMinutes + delta); }

void Backend::restartPractice() {
    const int before = practiceRemaining();
    m_practiceLeftMs = m_practiceMinutes * 60000LL;
    if (m_practiceClock.isValid())
        m_practiceClock.restart();
    if (practiceRemaining() != before)
        emit practiceRemainingChanged();
}

// Only time played counts: stopped, the practice waits.
void Backend::spendPractice(qint64 ms) {
    if (m_practiceMinutes == 0 || !m_playing || ms <= 0)
        return;
    const int before = practiceRemaining();
    m_practiceLeftMs -= ms;
    if (m_practiceLeftMs > 0) {
        if (practiceRemaining() != before)
            emit practiceRemainingChanged();
        return;
    }
    // Done: the clicks stop, the bell rings, and the next practice is ready.
    stop();
    if (m_audioSource)
        m_audioSource->ringBell();
    restartPractice();
    emit practiceFinished();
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

    // Saved over another preset, that one can be brought back. Into the slot
    // just deleted, undoing would lose the new one.
    if (const QVariantMap before = preset(slot); before.isEmpty()) {
        if (slot == m_undoSlot)
            m_undoSlot = -1;
    } else if (!presetIsCurrent(slot)) {
        m_undoSlot = slot;
        m_undoIsDelete = false;
        m_undoPreset = before;
    }
    QVariantMap saved = settingsMap();
    saved.insert(QStringLiteral("saved"), true);
    m_presets[static_cast<size_t>(slot)] = saved;
    storePreset(slot);
}

void Backend::deletePreset(int slot) {
    if (slot < 0 || slot >= presetSlots() || preset(slot).isEmpty())
        return;
    m_undoSlot = slot;
    m_undoIsDelete = true;
    m_undoPreset = preset(slot);
    m_presets[static_cast<size_t>(slot)].clear();
    storePreset(slot);
}

// Brings back the preset last deleted or saved over.
void Backend::undoPreset() {
    if (m_undoSlot < 0)
        return;
    const int slot = std::exchange(m_undoSlot, -1);
    m_presets[static_cast<size_t>(slot)] = m_undoPreset;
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

void Backend::cycleView() {
    const QStringList all = Views::names();
    if (all.isEmpty())
        return;
    m_view = all.value((all.indexOf(m_view) + 1) % all.size());
    emit viewChanged();
    m_saveTimer.start();
}

void Backend::setView(const QString &name) {
    if (name == m_view || !Views::names().contains(name))
        return;
    m_view = name;
    emit viewChanged();
    m_saveTimer.start();
}

void Backend::togglePlay() {
    if (m_playing) {
        stop();
        return;
    }

    m_playing = true;
    m_clock.start();
    m_practiceClock.start();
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
    m_playing = false;
    showPosition({});
    emit playingChanged();
}

// The beat, bar, tempo and ramp progress for a position.
void Backend::showPosition(const ClockPosition &p) {
    const int beats = p.beats;
    const int beatsIntoRamp = p.beatsIntoRamp;
    const double secondsIntoRamp = p.secondsIntoRamp;
    if (p.silentBar != m_silentBar) {
        m_silentBar = p.silentBar;
        emit silentBarChanged();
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
    const bool finished = m_playing && m_config.mode != Off && m_progress.remaining > 0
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
        const qint64 delay = std::clamp<qint64>(heardAfterMs() + m_visualOffset, 0, 1000);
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
    if (m_stopAtEnd) {
        m_stopAtEnd = false;
        stop();
    }
    if (m_playing)
        spendPractice(m_practiceClock.restart());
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
    if (!m_sink && !m_pipewire && !m_audioOff) {
        openAudio();
        followSpeaker();
    }
}

static QAudioDevice deviceFor(const QByteArray &id) {
    for (const QAudioDevice &device : QMediaDevices::audioOutputs())
        if (device.id() == id)
            return device;
    return {};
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

// Starts the clicks on the output picked, or the default. An existing generator is kept, so
// clicks that are playing carry on where they were.
void Backend::openAudio() {
    readOutputs();
    const Output wanted = wantedOutput();
    if (!wanted.id.isEmpty() && openPipeWire()) {
        useOutput(wanted.id, wanted.name);
        setAudioFailed(false);
        return;
    }
    const QAudioDevice device = deviceFor(wanted.id);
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
    useOutput(device.id(), device.description());

    m_sink = new QAudioSink(device, m_format, this);
    if (!m_audioSource) {
        m_audioSource = std::make_unique<ClickAudioGenerator>(m_format);
        m_audioSource->setConfig(m_config);
    }
    applyVolume();
    // The callback emits a continuous sample stream (silence between clicks),
    // and schedules each onset against the audio device's sample clock.
    if (!m_audioSource->start(m_sink)) {
        closeAudio();
        m_audioSource.reset();
        setAudioFailed(true);
        return;
    }
    setAudioFailed(false);
}

// Straight to PipeWire, in chunks of about 10 ms; false if it is not there.
bool Backend::openPipeWire() {
    constexpr int Rate = 48000, Channels = 2, Quantum = 512;
    QAudioFormat format;
    format.setSampleRate(Rate);
    format.setChannelCount(Channels);
    format.setSampleFormat(QAudioFormat::Float);
    if (m_audioSource && format != m_format)
        m_audioSource.reset();
    m_format = format;
    if (!m_audioSource) {
        m_audioSource = std::make_unique<ClickAudioGenerator>(m_format);
        m_audioSource->setConfig(m_config);
    }
    applyVolume();
    const int serial = ++m_outputSerial;
    const QByteArray target = wantedTarget();
    auto output = std::make_unique<PipeWireOutput>();
    ClickAudioGenerator *clicks = m_audioSource.get();
    if (!output->open(Rate, Channels, Quantum, [clicks](float *samples, int frames) { clicks->renderFloat(samples, frames); },
                      [this, serial](bool running) {
                          // Told on PipeWire's thread.
                          if (!running)
                              QMetaObject::invokeMethod(this, [this, serial] { onOutputLost(serial); }, Qt::QueuedConnection);
                      }, target.toStdString())) {
        m_audioSource.reset();
        return false;
    }
    m_pipewire = std::move(output);
    m_target = target;
    return true;
}

// The sound's server has gone. The clicks stop, the window says so, and the
// sound is tried again until it is back.
void Backend::onOutputLost(int serial) {
    if (serial != m_outputSerial || !m_pipewire)
        return;
    stop();
    closeAudio();
    m_audioSource.reset();
    followSpeaker();
    setAudioFailed(true);
    m_retry.start();
}

qint64 Backend::heardAfterMs() const {
    const double chunk = m_audioSource ? m_audioSource->chunkMs() : 0;
    // PipeWire says when a chunk's last sample is heard. Qt's output does
    // not: it holds one chunk while the server plays another, and whatever
    // the output adds is not known.
    const int told = m_pipewire ? m_pipewire->latencyMs() : 0;
    const double last = told > 0 ? told : 2 * chunk;
    // A beat falls anywhere in its chunk and is seen at the next tick, so
    // on average it is noticed half of each late.
    return qint64(std::max(0.0, last - chunk / 2 - m_timer.interval() / 2.0));
}

// The clicks play on this output now: its own sync comes back, and its
// name is said when it is a change from another.
void Backend::useOutput(const QByteArray &id, const QString &name) {
    m_deviceId = id;
    const int offset = m_visualOffsets.value(id, m_defaultVisualOffset);
    if (offset != m_visualOffset) {
        m_visualOffset = offset;
        emit visualOffsetChanged();
    }
    if (name != m_outputName) {
        const bool switched = !m_outputName.isEmpty();
        m_outputName = name;
        if (switched)
            emit outputChanged();
    }
}

void Backend::closeAudio() {
    if (m_pipewire) {
        m_pipewire.reset();
        m_deviceId.clear();
    }
    if (!m_sink)
        return;
    // The callback uses the generator, so it stops before anything else goes.
    m_sink->stop();
    m_sink->deleteLater();
    m_sink = nullptr;
    m_deviceId.clear();
}

QString Backend::shortOutputName(const QString &name) {
    const qsizetype open = name.lastIndexOf(QLatin1Char('['));
    if (open <= 0 || !name.endsWith(QLatin1Char(']')))
        return name;
    const QString inside = name.mid(open + 1, name.size() - open - 2).trimmed();
    return inside.isEmpty() ? name : inside;
}

QVariantList Backend::outputs() const {
    QVariantList list;
    const auto add = [&list](const Output &output, bool connected) {
        list.append(QVariantMap{{QStringLiteral("id"), QString::fromUtf8(output.id)},
                                {QStringLiteral("name"), output.name},
                                {QStringLiteral("connected"), connected}});
    };
    bool found = m_chosenId.isEmpty();
    for (const Output &output : m_outputs) {
        add(output, true);
        found = found || output.id == m_chosenId;
    }
    // One picked stays in the list while it is away.
    if (!found)
        add({m_chosenId, m_chosenName}, false);
    return list;
}

void Backend::chooseOutput(const QString &id) {
    const QByteArray chosen = id.toUtf8();
    if (chosen == m_chosenId)
        return;
    m_chosenId = chosen;
    m_chosenName.clear();
    for (const Output &output : std::as_const(m_outputs))
        if (output.id == chosen)
            m_chosenName = output.name;
    m_saveTimer.start();
    emit outputsChanged();
    switchOutput();
}

void Backend::setOutputs(const QList<Output> &outputs, const QByteArray &defaultId) {
    m_outputs = outputs;
    m_defaultId = defaultId;
    emit outputsChanged();
    switchOutput();
}

void Backend::readOutputs() {
    m_outputs.clear();
    for (const QAudioDevice &device : QMediaDevices::audioOutputs())
        m_outputs.append({device.id(), shortOutputName(device.description())});
    // Two of the same name are told apart by the whole of it.
    const QList<Output> named = m_outputs;
    for (Output &output : m_outputs)
        if (std::count_if(named.begin(), named.end(), [&](const Output &other) { return other.name == output.name; }) > 1)
            output.name = deviceFor(output.id).description();
    // Qt's order puts the default first, so the list would move about.
    std::sort(m_outputs.begin(), m_outputs.end(),
              [](const Output &a, const Output &b) { return a.name.localeAwareCompare(b.name) < 0; });
    m_defaultId = QMediaDevices::defaultAudioOutput().id();
    emit outputsChanged();
}

Backend::Output Backend::wantedOutput() const {
    Output fallback;
    for (const Output &output : m_outputs) {
        if (!m_chosenId.isEmpty() && output.id == m_chosenId)
            return output;
        if (output.id == m_defaultId)
            fallback = output;
    }
    return fallback;
}

QByteArray Backend::wantedTarget() const {
    return !m_chosenId.isEmpty() && wantedOutput().id == m_chosenId ? m_chosenId : QByteArray();
}

void Backend::switchOutput() {
    moveClicks();
    followSpeaker();
}

// The clicks move when the output they should go to changes. They carry on
// where they were if the new output takes the same samples; otherwise they
// start again.
void Backend::moveClicks() {
    const Output wanted = wantedOutput();
    if (m_audioOff) {
        if (!wanted.id.isEmpty())
            useOutput(wanted.id, wanted.name);
        return;
    }
    const bool sameTarget = !m_pipewire || m_target == wantedTarget();
    if ((m_sink || m_pipewire) && wanted.id == m_deviceId && sameTarget)
        return;
    // PipeWire moves a stream on the default by itself, and says the new delay.
    if (m_pipewire && sameTarget && !wanted.id.isEmpty()) {
        useOutput(wanted.id, wanted.name);
        return;
    }
    const bool hadPipeWire = m_pipewire != nullptr;
    const bool seamless = m_audioSource && !wanted.id.isEmpty()
                       && (hadPipeWire || (m_sink && deviceFor(wanted.id).preferredFormat() == m_format));
    const bool wasPlaying = m_playing;
    if (!seamless)
        stop();
    closeAudio();
    if (!seamless)
        m_audioSource.reset();
    openAudio();
    // PipeWire refused, and Qt's output has clicks of its own.
    if (seamless && hadPipeWire && !m_pipewire)
        stop();
    if (wasPlaying && !m_playing)
        togglePlay();
    m_rendered.clear();
}
