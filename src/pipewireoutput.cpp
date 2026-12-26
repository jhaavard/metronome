#include "pipewireoutput.h"

#include <pipewire/pipewire.h>
#include <spa/param/audio/format-utils.h>
#include <spa/param/latency-utils.h>

#include <algorithm>
#include <cstdio>

struct PipeWireOutput::Impl {
    PipeWireOutput *owner = nullptr;
    pw_thread_loop *loop = nullptr;
    pw_stream *stream = nullptr;
    spa_hook listener{};
    Render render;
    State state;
    // Closed by us, which is no failure.
    std::atomic<bool> closing{false};
    int rate = 48000;
    int channels = 2;

    static void onProcess(void *data) {
        auto *self = static_cast<Impl *>(data);
        pw_buffer *b = pw_stream_dequeue_buffer(self->stream);
        if (!b)
            return;
        spa_buffer *buf = b->buffer;
        auto *dst = static_cast<float *>(buf->datas[0].data);
        if (!dst)
            return;
        const int stride = static_cast<int>(sizeof(float)) * self->channels;
        int frames = static_cast<int>(buf->datas[0].maxsize) / stride;
        if (b->requested)
            frames = std::min(frames, static_cast<int>(b->requested));
        self->render(dst, frames);
        buf->datas[0].chunk->offset = 0;
        buf->datas[0].chunk->stride = stride;
        buf->datas[0].chunk->size = static_cast<uint32_t>(frames * stride);

        // What lies between this chunk and the ear: the graph's delay to
        // the output and the output's own, what is buffered, and the chunk.
        pw_time time{};
        if (pw_stream_get_time_n(self->stream, &time, sizeof time) == 0 && time.rate.denom > 0) {
            const double delay = static_cast<double>(time.delay) * time.rate.num / time.rate.denom;
            const double buffered = static_cast<double>(time.buffered) / self->rate;
            const double chunk = static_cast<double>(frames) / self->rate;
            const int ms = static_cast<int>((std::max(0.0, delay) + buffered + chunk) * 1000.0 + 0.5);
            self->owner->m_latencyMs.store(std::clamp(ms, 0, 400), std::memory_order_relaxed);
        }
        self->owner->m_chunkFrames.store(frames, std::memory_order_relaxed);
        pw_stream_queue_buffer(self->stream, b);
    }

    static void onStateChanged(void *data, pw_stream_state old, pw_stream_state now, const char *) {
        auto *self = static_cast<Impl *>(data);
        if (!self->state || self->closing.load())
            return;
        if (now == PW_STREAM_STATE_STREAMING)
            self->state(true);
        else if (now == PW_STREAM_STATE_ERROR || (now == PW_STREAM_STATE_UNCONNECTED && old != PW_STREAM_STATE_UNCONNECTED))
            self->state(false);
    }

    static constexpr pw_stream_events events = [] {
        pw_stream_events e{};
        e.version = PW_VERSION_STREAM_EVENTS;
        e.state_changed = onStateChanged;
        e.process = onProcess;
        return e;
    }();
};

PipeWireOutput::PipeWireOutput() = default;

PipeWireOutput::~PipeWireOutput() { close(); }

bool PipeWireOutput::open(int rate, int channels, int quantum, Render render, State state, const std::string &target) {
    close();
    static const bool initialised = [] {
        pw_init(nullptr, nullptr);
        return true;
    }();
    (void)initialised;

    auto impl = std::make_unique<Impl>();
    impl->owner = this;
    impl->render = std::move(render);
    impl->state = std::move(state);
    impl->rate = rate;
    impl->channels = channels;
    impl->loop = pw_thread_loop_new("tempo-audio", nullptr);
    if (!impl->loop)
        return false;

    char latency[32];
    std::snprintf(latency, sizeof latency, "%d/%d", quantum, rate);
    pw_properties *props = pw_properties_new(PW_KEY_MEDIA_TYPE, "Audio", PW_KEY_MEDIA_CATEGORY, "Playback", PW_KEY_MEDIA_ROLE,
                                             "Music", PW_KEY_APP_NAME, "Tempo", PW_KEY_NODE_NAME, "tempo",
                                             PW_KEY_NODE_LATENCY, latency,
                                             // The app says where it goes, not where it last was.
                                             "state.restore-target", "false", nullptr);
    if (!target.empty())
        pw_properties_set(props, PW_KEY_TARGET_OBJECT, target.c_str());
    pw_thread_loop_lock(impl->loop);
    impl->stream = pw_stream_new_simple(pw_thread_loop_get_loop(impl->loop), "tempo", props, &Impl::events, impl.get());
    bool ok = impl->stream != nullptr;
    if (ok) {
        uint8_t buffer[1024];
        spa_pod_builder builder = SPA_POD_BUILDER_INIT(buffer, sizeof buffer);
        spa_audio_info_raw info{};
        info.format = SPA_AUDIO_FORMAT_F32;
        info.rate = static_cast<uint32_t>(rate);
        info.channels = static_cast<uint32_t>(channels);
        if (channels == 2) {
            info.position[0] = SPA_AUDIO_CHANNEL_FL;
            info.position[1] = SPA_AUDIO_CHANNEL_FR;
        }
        const spa_pod *params[1] = {spa_format_audio_raw_build(&builder, SPA_PARAM_EnumFormat, &info)};
        ok = pw_stream_connect(impl->stream, PW_DIRECTION_OUTPUT, PW_ID_ANY,
                               static_cast<pw_stream_flags>(PW_STREAM_FLAG_AUTOCONNECT | PW_STREAM_FLAG_MAP_BUFFERS |
                                                            PW_STREAM_FLAG_RT_PROCESS),
                               params, 1) == 0;
    }
    pw_thread_loop_unlock(impl->loop);
    if (!ok || pw_thread_loop_start(impl->loop) != 0) {
        impl->closing.store(true);
        if (impl->stream)
            pw_stream_destroy(impl->stream);
        pw_thread_loop_destroy(impl->loop);
        return false;
    }
    m_impl = std::move(impl);
    return true;
}

void PipeWireOutput::close() {
    if (!m_impl)
        return;
    m_impl->closing.store(true);
    // The stream goes first, under the loop's lock, so the render
    // callback is done with its owner before anything else is.
    pw_thread_loop_lock(m_impl->loop);
    if (m_impl->stream)
        pw_stream_destroy(m_impl->stream);
    pw_thread_loop_unlock(m_impl->loop);
    pw_thread_loop_stop(m_impl->loop);
    pw_thread_loop_destroy(m_impl->loop);
    m_impl.reset();
    m_latencyMs.store(0);
    m_chunkFrames.store(0);
}
