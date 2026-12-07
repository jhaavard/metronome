#include "backend.h"

#include <QIODevice>
#include <QMediaDevices>
#include <QtMath>
#include <algorithm>
#include <cmath>

Backend::Backend(QObject *parent) : QObject(parent) {
    m_timer.setTimerType(Qt::PreciseTimer);
    m_timer.setSingleShot(true);
    connect(&m_timer, &QTimer::timeout, this, &Backend::onBeat);

    // Offscreen / CI runs have no usable audio device; skip clicks there.
    m_audioDisabled = qEnvironmentVariableIsSet("QT_QPA_PLATFORM")
        && qEnvironmentVariable("QT_QPA_PLATFORM") == QLatin1String("offscreen");
}

QString Backend::rampModeName() const {
    switch (m_rampMode) {
    case Continuous:
        return QStringLiteral("continuous");
    case Step:
        return QStringLiteral("step");
    default:
        return QStringLiteral("off");
    }
}

int Backend::clampBpm(int bpm) {
    return std::clamp(bpm, 30, 300);
}

void Backend::setBpm(double bpm) {
    bpm = std::clamp(bpm, 30.0, 300.0);
    if (qFuzzyCompare(m_bpm, bpm))
        return;
    m_bpm = bpm;
    emit bpmChanged();
}

void Backend::setStartBpm(int bpm) {
    bpm = clampBpm(bpm);
    if (m_startBpm == bpm)
        return;
    m_startBpm = bpm;
    emit startBpmChanged();
    if (!m_playing || m_rampMode == Off)
        refreshBpmFromRamp();
}

void Backend::setEndBpm(int bpm) {
    bpm = clampBpm(bpm);
    if (m_endBpm == bpm)
        return;
    m_endBpm = bpm;
    emit endBpmChanged();
}

void Backend::setBeatsPerBar(int beats) {
    beats = std::clamp(beats, 1, 12);
    if (m_beatsPerBar == beats)
        return;
    m_beatsPerBar = beats;
    emit beatsPerBarChanged();
    if (m_beat > m_beatsPerBar) {
        m_beat = m_beatsPerBar;
        emit beatChanged();
    }
}

void Backend::setRampBars(int bars) {
    bars = std::clamp(bars, 1, 256);
    if (m_rampBars == bars)
        return;
    m_rampBars = bars;
    emit rampBarsChanged();
}

void Backend::setStepBpm(int step) {
    step = std::clamp(step, 1, 30);
    if (m_stepBpm == step)
        return;
    m_stepBpm = step;
    emit stepBpmChanged();
}

void Backend::setBarsPerStep(int bars) {
    bars = std::clamp(bars, 1, 64);
    if (m_barsPerStep == bars)
        return;
    m_barsPerStep = bars;
    emit barsPerStepChanged();
}

double Backend::bpmAtBeat(int beatIndex) const {
    beatIndex = std::max(0, beatIndex);
    if (m_rampMode == Off)
        return m_startBpm;

    if (m_rampMode == Continuous) {
        const int totalBeats = std::max(1, m_rampBars * m_beatsPerBar);
        const double progress = std::min(1.0, static_cast<double>(beatIndex) / totalBeats);
        return m_startBpm + (m_endBpm - m_startBpm) * progress;
    }

    // Step: after every barsPerStep completed bars, move stepBpm toward end.
    const int completedBars = beatIndex / m_beatsPerBar;
    const int steps = completedBars / m_barsPerStep;
    const int direction = m_endBpm >= m_startBpm ? 1 : -1;
    const int candidate = m_startBpm + direction * steps * m_stepBpm;
    if (direction > 0)
        return std::min(candidate, m_endBpm);
    return std::max(candidate, m_endBpm);
}

void Backend::refreshBpmFromRamp() {
    setBpm(bpmAtBeat(m_beatIndex));
}

void Backend::nudgeStartBpm(int delta) {
    setStartBpm(m_startBpm + delta);
}

void Backend::nudgeEndBpm(int delta) {
    setEndBpm(m_endBpm + delta);
}

void Backend::nudgeBeatsPerBar(int delta) {
    setBeatsPerBar(m_beatsPerBar + delta);
}

void Backend::nudgeRampBars(int delta) {
    setRampBars(m_rampBars + delta);
}

void Backend::nudgeStepBpm(int delta) {
    setStepBpm(m_stepBpm + delta);
}

void Backend::nudgeBarsPerStep(int delta) {
    setBarsPerStep(m_barsPerStep + delta);
}

void Backend::cycleRampMode() {
    m_rampMode = (m_rampMode + 1) % 3;
    emit rampModeChanged();
    if (!m_playing)
        refreshBpmFromRamp();
}

void Backend::togglePlay() {
    if (m_playing) {
        stop();
        return;
    }

    m_playing = true;
    m_beatIndex = 0;
    m_beat = 1;
    m_bar = 1;
    refreshBpmFromRamp();
    emit beatChanged();
    emit barChanged();
    emit playingChanged();

    ensureAudio();
    playClick(true);
    ++m_pulse;
    emit pulseChanged();

    m_clock.start();
    m_nextBeatUs = static_cast<qint64>(std::llround(60'000'000.0 / m_bpm));
    scheduleNext();
}

void Backend::stop() {
    if (!m_playing)
        return;
    m_timer.stop();
    m_playing = false;
    m_beatIndex = 0;
    m_beat = 1;
    m_bar = 1;
    refreshBpmFromRamp();
    emit beatChanged();
    emit barChanged();
    emit playingChanged();
}

void Backend::scheduleNext() {
    const qint64 delayUs = std::max<qint64>(0, m_nextBeatUs - m_clock.nsecsElapsed() / 1000);
    m_timer.start(static_cast<int>((delayUs + 500) / 1000));
}

void Backend::onBeat() {
    if (!m_playing)
        return;

    ++m_beatIndex;
    ++m_beat;
    if (m_beat > m_beatsPerBar) {
        m_beat = 1;
        ++m_bar;
        emit barChanged();
    }
    emit beatChanged();

    refreshBpmFromRamp();
    playClick(m_beat == 1);
    ++m_pulse;
    emit pulseChanged();

    m_nextBeatUs += static_cast<qint64>(std::llround(60'000'000.0 / m_bpm));
    scheduleNext();
}

void Backend::ensureAudio() {
    if (m_audioReady || m_audioDisabled)
        return;

    m_format.setSampleRate(44100);
    m_format.setChannelCount(1);
    m_format.setSampleFormat(QAudioFormat::Int16);

    const QAudioDevice device = QMediaDevices::defaultAudioOutput();
    if (device.isNull() || !device.isFormatSupported(m_format)) {
        m_audioDisabled = true;
        return;
    }

    m_accentClick = makeClick(true);
    m_normalClick = makeClick(false);
    m_sink = new QAudioSink(device, m_format, this);
    m_sink->setVolume(0.85);
    m_audioReady = true;
}

QByteArray Backend::makeClick(bool accent) const {
    const int sampleRate = 44100;
    const double duration = accent ? 0.035 : 0.025;
    const double freq = accent ? 1760.0 : 880.0;
    const int samples = static_cast<int>(sampleRate * duration);
    QByteArray data;
    data.resize(samples * static_cast<int>(sizeof(qint16)));
    auto *out = reinterpret_cast<qint16 *>(data.data());
    const double amplitude = accent ? 0.55 : 0.35;
    for (int i = 0; i < samples; ++i) {
        const double t = static_cast<double>(i) / sampleRate;
        const double env = std::exp(-t * (accent ? 55.0 : 70.0));
        const double sample = amplitude * env * std::sin(2.0 * M_PI * freq * t);
        out[i] = static_cast<qint16>(std::clamp(sample, -1.0, 1.0) * 32767.0);
    }
    return data;
}

void Backend::playClick(bool accent) {
    if (!m_audioReady || !m_sink)
        return;

    m_sink->stop();
    if (m_clickBuffer.isOpen())
        m_clickBuffer.close();
    m_clickBuffer.setData(accent ? m_accentClick : m_normalClick);
    if (!m_clickBuffer.open(QIODevice::ReadOnly))
        return;
    m_clickBuffer.seek(0);
    m_sink->start(&m_clickBuffer);
}
