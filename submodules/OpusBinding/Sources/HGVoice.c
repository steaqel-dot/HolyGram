#include "HGVoice.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    HGVoiceParams p;
    float dry[4096], echo[8640], room[4096];
    float low, high, bass, last, held, previous, correction, frequency;
    double next, phase, second;
    uint32_t tick;
} Voice;

static void configure(Voice *v, HGVoiceParams p) {
    v->p = p;
    v->p.depth = fminf(1, fmaxf(0, p.depth));
    v->p.speed = 1 + v->p.depth * (fminf(1.4f, fmaxf(.7f, p.speed)) - 1);
    v->p.pitch = exp2f(p.pitch * v->p.depth / 12);
    v->p.cutoff = p.cutoff > 0 ? 1 - expf(-p.cutoff * .0001309f) : 1;
    v->p.highpass = 1 - expf(-p.highpass * .0001309f);
    v->correction = 1;
}

void *HGVoiceCreate(HGVoiceParams p) {
    Voice *v = calloc(1, sizeof(Voice));
    if (v) configure(v, p);
    return v;
}

void HGVoiceResetForCall(void *state, HGVoiceParams p) {
    if (!state) return;
    memset(state, 0, sizeof(Voice));
    p.speed = 1.f;
    configure((Voice *)state, p);
}
void HGVoiceDestroy(void *state) { free(state); }

// Two crossfaded 40 ms delay ramps change pitch independently of playback speed.
static float tap(Voice *v, double phase) {
    double distance = 2 + 1920 * phase;
    unsigned whole = (unsigned)distance;
    unsigned i = v->tick - whole;
    float a = v->dry[i & 4095], b = v->dry[(i - 1) & 4095];
    return a + (b - a) * (float)(distance - whole);
}
static float shift(Voice *v, double *phase, float ratio) {
    double t = *phase;
    float mix = 1 - fabsf(2 * (float)t - 1);
    *phase += (1.0 - ratio) / 1920.0;
    *phase -= floor(*phase);
    return mix * tap(v, t) + (1 - mix) * tap(v, t < .5 ? t + .5 : t - .5);
}

// Estimate voiced periods by normalized autocorrelation. Leave noise and silence alone.
static float tuning(Voice *v) {
    float best = .58f, period = 0;
    for (unsigned lag = 96; lag <= 680; lag += 4) {
        float ab = 0, aa = 0, bb = 0;
        for (unsigned j = 0; j < 1440; j += 8) {
            float a = v->dry[(v->tick - j) & 4095];
            float b = v->dry[(v->tick - j - lag) & 4095];
            ab += a*b; aa += a*a; bb += b*b;
        }
        float score = ab / sqrtf(aa*bb + .000001f) - .00012f * lag;
        if (score > best) { best = score; period = lag; }
    }
    if (!period) return 1;
    float note = 12 * log2f(48000 / (period * 440));
    return exp2f((3 * roundf(note / 3) - note) / 12);
}

static float filter(Voice *v, float x) {
    HGVoiceParams p = v->p;
    uint32_t k = v->tick;
    v->dry[k & 4095] = x;
    if (p.tune && k % 960 == 0) v->correction = tuning(v);
    float ratio = p.pitch * v->correction / p.speed;
    if (p.flutter) ratio *= 1 + p.flutter * sinf((k % 9600) * .00065449847f);
    float y = ratio == 1 && !p.tune && !p.flutter ? x : shift(v, &v->phase, ratio);
    if (p.chorus) y = (1 - p.chorus)*y + p.chorus*shift(v, &v->second, .81f*ratio);
    if (p.breath) {
        float air = (y - v->last) * 4;
        v->last = y;
        y += p.breath * (air - y);
    }
    v->bass += .024f * (y - v->bass);
    y += p.bass * v->bass;
    v->low += p.cutoff * (y - v->low);
    v->high += p.highpass * (v->low - v->high);
    y = v->low - v->high;
    if (p.robot) y *= 1 + p.robot * (sinf((k % 48000) * .010864675f) - 1);
    if (p.drive) y = tanhf(y * (1 + 9*p.drive)) / (1 + p.drive);
    if (p.crush) {
        if (!(k % 10)) v->held = roundf(y * 48) / 48;
        y += p.crush * (v->held - y);
    }
    if (p.glitch) {
        // Repeat one 20 ms fragment three times, fading the splice edges.
        unsigned t = k % 14400;
        if (t >= 960 && t < 3840) {
            unsigned edge = t % 960;
            float wet = fminf(1, fminf(edge, 959 - edge) / 48) * p.glitch;
            y += wet * (v->dry[(k - t + edge) & 4095] - y);
        }
    }
    if (p.room) {
        float r = .52f*v->room[(k-1741)&4095] + .48f*v->room[(k-3089)&4095];
        v->room[k&4095] = y + .62f*r;
        y = (1 - .4f*p.room)*y + .6f*p.room*r;
    }
    if (p.echo) {
        float z = v->echo[k % 8640];
        v->echo[k % 8640] = y + .35f*z;
        y = (1 - .4f*p.echo)*y + .65f*p.echo*z;
    }
    v->tick++;
    return x + p.depth*(y-x);
}

size_t HGVoiceProcess(void *state, const int16_t *input, size_t count, int16_t *output) {
    Voice *v = state;
    size_t written = 0;
    for (size_t i = 0; i < count; i++) {
        float x = input[i] / 32768.f;
        if (!v->p.depth) { output[written++] = input[i]; continue; }
        float y = filter(v, x);
        while (v->next < 1) {
            float z = v->p.speed == 1 ? y : v->previous + (y-v->previous)*(float)v->next;
            // Soft knee above -3 dBFS. Keep the zero-depth bypass bit exact.
            float peak = fabsf(z);
            if (peak > .70f) {
                float excess = peak - .70f;
                z = copysignf(.70f + .26f * excess / (.26f + excess), z);
            }
            output[written++] = (int16_t)lrintf(fmaxf(-32768, fminf(32767, 32768*z)));
            v->next += v->p.speed;
        }
        v->next -= 1;
        v->previous = y;
    }
    return written;
}