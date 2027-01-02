#include "speakervolume.h"

#include <pulse/pulseaudio.h>

#include <algorithm>
#include <cmath>

// Everything here but the loop itself is used only under the loop's lock,
// which its own thread holds while it calls back.
struct SpeakerVolume::Impl {
    SpeakerVolume *owner = nullptr;
    pa_threaded_mainloop *loop = nullptr;
    pa_context *context = nullptr;
    QByteArray output;
    int serial = 0;
    bool ready = false;
    // The channels as last read with any sound in them, which a new volume
    // keeps the balance of: at 0 they are all alike, and it would be lost.
    pa_cvolume channels{};

    struct Asked {
        Impl *impl;
        int serial;
    };

    static void done(pa_operation *operation) {
        if (operation)
            pa_operation_unref(operation);
    }

    void read() {
        if (!ready || output.isEmpty())
            return;
        auto *asked = new Asked{this, serial};
        pa_operation *operation = pa_context_get_sink_info_by_name(context, output.constData(), onInfo, asked);
        if (!operation)
            delete asked;
        done(operation);
    }

    static void onInfo(pa_context *, const pa_sink_info *info, int end, void *data) {
        auto *asked = static_cast<Asked *>(data);
        // Called once with the output, and once more to end the list.
        if (end) {
            delete asked;
            return;
        }
        Impl *impl = asked->impl;
        if (!info || asked->serial != impl->serial)
            return;
        if (pa_cvolume_max(&info->volume) > PA_VOLUME_MUTED || impl->channels.channels != info->volume.channels)
            impl->channels = info->volume;
        const int percent = static_cast<int>(std::lround(pa_cvolume_max(&info->volume) * 100.0 / PA_VOLUME_NORM));
        const bool muted = info->mute != 0;
        SpeakerVolume *owner = impl->owner;
        QMetaObject::invokeMethod(owner, [owner, percent, muted, serial = asked->serial] {
            if (serial == owner->m_serial)
                emit owner->changed(percent, muted);
        }, Qt::QueuedConnection);
    }

    static void onSet(pa_context *, int, void *data) { static_cast<Impl *>(data)->read(); }

    static void onEvent(pa_context *, pa_subscription_event_type_t, uint32_t, void *data) {
        static_cast<Impl *>(data)->read();
    }

    static void onState(pa_context *context, void *data) {
        auto *impl = static_cast<Impl *>(data);
        switch (pa_context_get_state(context)) {
        case PA_CONTEXT_READY:
            impl->ready = true;
            pa_context_set_subscribe_callback(context, onEvent, impl);
            done(pa_context_subscribe(context, PA_SUBSCRIPTION_MASK_SINK, nullptr, nullptr));
            impl->read();
            break;
        case PA_CONTEXT_FAILED:
        case PA_CONTEXT_TERMINATED: {
            impl->ready = false;
            SpeakerVolume *owner = impl->owner;
            QMetaObject::invokeMethod(owner, [owner] {
                // The next output followed tries the server again.
                owner->disconnectFromServer();
                owner->m_output.clear();
                emit owner->lost();
            }, Qt::QueuedConnection);
            break;
        }
        default:
            break;
        }
    }
};

SpeakerVolume::SpeakerVolume(QObject *parent) : QObject(parent), m_impl(new Impl) { m_impl->owner = this; }

SpeakerVolume::~SpeakerVolume() {
    disconnectFromServer();
    delete m_impl;
}

void SpeakerVolume::connectToServer() {
    m_impl->loop = pa_threaded_mainloop_new();
    if (!m_impl->loop)
        return;
    m_impl->context = pa_context_new(pa_threaded_mainloop_get_api(m_impl->loop), "Tempo");
    if (m_impl->context) {
        pa_context_set_state_callback(m_impl->context, Impl::onState, m_impl);
        // A failure is told through the state as well.
        pa_context_connect(m_impl->context, nullptr, PA_CONTEXT_NOAUTOSPAWN, nullptr);
    }
    pa_threaded_mainloop_start(m_impl->loop);
}

void SpeakerVolume::disconnectFromServer() {
    if (!m_impl->loop)
        return;
    pa_threaded_mainloop_stop(m_impl->loop);
    if (m_impl->context) {
        pa_context_set_state_callback(m_impl->context, nullptr, nullptr);
        pa_context_set_subscribe_callback(m_impl->context, nullptr, nullptr);
        pa_context_disconnect(m_impl->context);
        pa_context_unref(m_impl->context);
    }
    pa_threaded_mainloop_free(m_impl->loop);
    m_impl->loop = nullptr;
    m_impl->context = nullptr;
    m_impl->ready = false;
}

void SpeakerVolume::follow(const QByteArray &output) {
    if (output == m_output)
        return;
    m_output = output;
    ++m_serial;
    if (output.isEmpty()) {
        disconnectFromServer();
        m_impl->output.clear();
        return;
    }
    const bool connected = m_impl->loop;
    if (connected)
        pa_threaded_mainloop_lock(m_impl->loop);
    m_impl->output = output;
    m_impl->serial = m_serial;
    m_impl->channels = {};
    m_impl->read();
    if (connected)
        pa_threaded_mainloop_unlock(m_impl->loop);
    else
        connectToServer();
}

void SpeakerVolume::setVolume(int percent) {
    if (!m_impl->loop)
        return;
    pa_threaded_mainloop_lock(m_impl->loop);
    if (m_impl->ready && m_impl->channels.channels > 0) {
        m_impl->serial = ++m_serial;
        pa_cvolume scaled = m_impl->channels;
        pa_cvolume_scale(&scaled, static_cast<pa_volume_t>(std::lround(std::max(0, percent) * double(PA_VOLUME_NORM) / 100)));
        Impl::done(pa_context_set_sink_volume_by_name(m_impl->context, m_impl->output.constData(), &scaled,
                                                      Impl::onSet, m_impl));
    }
    pa_threaded_mainloop_unlock(m_impl->loop);
}

void SpeakerVolume::setMuted(bool muted) {
    if (!m_impl->loop)
        return;
    pa_threaded_mainloop_lock(m_impl->loop);
    if (m_impl->ready) {
        m_impl->serial = ++m_serial;
        Impl::done(pa_context_set_sink_mute_by_name(m_impl->context, m_impl->output.constData(), muted, Impl::onSet, m_impl));
    }
    pa_threaded_mainloop_unlock(m_impl->loop);
}
