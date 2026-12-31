#pragma once

#include <OpusBinding/HGVoice.h>
#include <atomic>
#include <algorithm>
#include <array>
#include <memory>
#include <cstdint>

// One control per private call. Notifications and mute changes run on control
// threads. The audio callback never waits for them or touches Foundation.
namespace holy {
struct Control {
    struct Snapshot {
        HGVoiceParams params{};
        uint64_t revision = 1;
        bool muted = false;
    };
    std::atomic_flag busy = ATOMIC_FLAG_INIT;
    Snapshot current;
    void set(HGVoiceParams params) {
        while (busy.test_and_set(std::memory_order_acquire)) {}
        current.params = params;
        ++current.revision;
        busy.clear(std::memory_order_release);
    }
    void mute(bool value) {
        while (busy.test_and_set(std::memory_order_acquire)) {}
        if (current.muted != value) {
            current.muted = value;
            ++current.revision;
        }
        busy.clear(std::memory_order_release);
    }
    bool read(Snapshot &out) {
        if (busy.test_and_set(std::memory_order_acquire)) return false;
        out = current;
        busy.clear(std::memory_order_release);
        return true;
    }
};

class Capture final {
    std::shared_ptr<Control> control;
    void *state = HGVoiceCreate(HGVoiceParams{});
    uint64_t revision = 0;
    std::array<int16_t, 480> input{}, wet{}, output{};
    static void convert(const int16_t *src, size_t n, int16_t *dst, size_t m) {
        if (n == m) {
            std::copy_n(src, n, dst);
            return;
        }
        for (size_t i = 0; i < m; ++i) {
            const size_t j = i * n / m;
            const int f = int(i * n % m);
            dst[i] = int16_t((int(src[j]) * (int(m) - f) + int(src[std::min(n - 1, j + 1)]) * f) / int(m));
        }
    }
public:
    explicit Capture(std::shared_ptr<Control> c) : control(std::move(c)) {}
    ~Capture() { HGVoiceDestroy(state); }
    Capture(const Capture &) = delete;
    Capture &operator=(const Capture &) = delete;

    // WebRTC gives the ADM 10 ms of mono PCM16 per callback. nullptr means
    // skip this unsupported frame, never substitute the original microphone.
    const void *process(const void *data, size_t frames, size_t bytes, size_t channels, uint32_t rate) {
        Control::Snapshot s;
        const bool ready = control->read(s);
        if (ready && !s.muted && s.params.depth == 0) {
            revision = 0;
            return data;
        }
        if (!data || !frames || frames > 480 || channels != 1 || bytes != 2 ||
            rate < 8000 || rate != frames * 100) {
            revision = 0;
            return nullptr;
        }
        if (!ready || s.muted || !state) {
            revision = 0;
            output.fill(0);
            return output.data();
        }
        if (revision != s.revision) {
            HGVoiceResetForCall(state, s.params);
            revision = s.revision;
        }
        convert(static_cast<const int16_t *>(data), frames, input.data(), 480);
        HGVoiceProcess(state, input.data(), 480, wet.data());
        convert(wet.data(), 480, output.data(), frames);
        return output.data();
    }
};
} // namespace holy
