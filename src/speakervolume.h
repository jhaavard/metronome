#pragma once

// The volume of one of the system's outputs, by its name: read, followed as
// anything else changes it, and set. It is what the volume keys set for the
// default output, and Tempo sets for one it plays on that is not the default.
// Through the PulseAudio protocol, which PipeWire speaks too, as Qt does.

#include <QByteArray>
#include <QObject>

struct pa_context;
struct pa_threaded_mainloop;

class SpeakerVolume : public QObject {
    Q_OBJECT

public:
    explicit SpeakerVolume(QObject *parent = nullptr);
    ~SpeakerVolume() override;

    // Follows this output, or none if it is empty. `changed` tells its volume
    // once it is known, and `lost` if the server cannot be reached.
    void follow(const QByteArray &output);
    // In percent, as the system shows it; the balance between the channels
    // is kept.
    void setVolume(int percent);
    void setMuted(bool muted);

signals:
    void changed(int percent, bool muted);
    void lost();

private:
    struct Impl;
    void connectToServer();
    void disconnectFromServer();

    Impl *m_impl;
    QByteArray m_output;
    // Counts what was asked for, so an answer from before it is ignored.
    int m_serial = 0;
};
