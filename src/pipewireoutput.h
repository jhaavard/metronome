#pragma once

// Sound straight to PipeWire, which unlike Qt's own output says how long
// after it is made a sound is heard, the output's own delay included (a
// Bluetooth speaker's is far longer than a screen's), so the beats on
// screen can land with it. Without a target the stream follows the default
// output by itself.
// Shared with Sight Read.

#include <atomic>
#include <functional>
#include <memory>
#include <string>

class PipeWireOutput {
public:
    // Fills `frames` frames of interleaved 32-bit float samples; called on
    // PipeWire's realtime thread, so it must not block or allocate.
    using Render = std::function<void(float *samples, int frames)>;

    // Told on PipeWire's own thread: true once sound runs, false when the
    // stream fails or its server goes, after which it never runs again.
    using State = std::function<void(bool running)>;

    PipeWireOutput();
    ~PipeWireOutput();

    // Starts a stream at `rate` with `channels`, asking for chunks of
    // `quantum` frames, to the output (its node's name) `target`, or to the
    // default if that is empty. False if PipeWire isn't there or won't take it.
    bool open(int rate, int channels, int quantum, Render render, State state = {}, const std::string &target = {});
    void close();

    // How long after a chunk is made its last sample is heard, as PipeWire
    // reports it: what is queued ahead of it, the output's own delay, and
    // the chunk itself. 0 until a chunk has been made.
    int latencyMs() const { return m_latencyMs.load(std::memory_order_relaxed); }
    // The size of the chunks it is asked for, in frames.
    int chunkFrames() const { return m_chunkFrames.load(std::memory_order_relaxed); }

private:
    struct Impl;
    std::unique_ptr<Impl> m_impl;
    std::atomic<int> m_latencyMs{0};
    std::atomic<int> m_chunkFrames{0};
};
