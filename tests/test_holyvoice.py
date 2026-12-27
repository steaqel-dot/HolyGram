"""Run with python3 tests/test_holyvoice.py on macOS or Linux. No device or audio files needed."""
import os
from pathlib import Path
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parent.parent / "submodules"
catalog = (root / "AccountContext/Sources/HolyVoiceEffect.swift").read_text()
voices = re.findall(r'HolyPreset\(id: "(\w+)", title: .*?mix: HolyMix\((.+?)\)\)', catalog)
assert len(voices) == 26 and len(dict(voices)) == 26
assert catalog.count('id: "random"') == 1
cases = []
for name, args in voices:
    fields = ", ".join("." + field.replace(": ", " = ") for field in args.split(", "))
    cases.append("{" + fields + "},")
source = r"""
#include "HGVoice.h"
#include <assert.h>
#include <math.h>
#include <stdint.h>
#include <string.h>
#include <stdio.h>

static HGVoiceParams cases[] = {
CASES
{.speed=.7f, .pitch=-10, .robot=1, .echo=1, .room=1, .bass=1, .drive=1},
{.speed=1.4f, .pitch=10, .bass=-1}
};
enum { N = 30001 };
static int16_t input[N], whole[2*N], pieces[2*N];

int main(void) {
    for (int i=0; i<N; i++) input[i] = (int16_t)((i*3797u) & 65535);
    input[0] = INT16_MIN;
    input[1] = INT16_MAX;
    for (size_t i=0; i<sizeof(cases)/sizeof(*cases); i++) {
        for (int level=0; level<=2; level++) {
            HGVoiceParams p = cases[i];
            p.depth = level * .5f;
            void *a = HGVoiceCreate(p), *b = HGVoiceCreate(p);
            assert(a && b);
            size_t n = HGVoiceProcess(a, input, N, whole);
            assert(fabs(n - N / (1 + p.depth*(p.speed-1))) < 1.1);
            if (!level) assert(n == N && memcmp(input, whole, sizeof(input)) == 0);
            if (level) {
                int changed = n != N;
                for (size_t j=0; j<n; ++j) {
                    assert(whole[j] >= -31458 && whole[j] <= 31458);
                    if (j<N && input[j]!=whole[j]) changed=1;
                }
                assert(changed);
            }
            size_t m = 0;
            for (size_t j=0; j<N;) {
                size_t chunk = (j%511) + 1;
                if (chunk > N-j) chunk = N-j;
                size_t written = HGVoiceProcess(b, input+j, chunk, pieces+m);
                assert(written <= 2*chunk);
                m += written;
                j += chunk;
            }
            assert(m == n && !memcmp(whole, pieces, n*sizeof(*whole)));
            int16_t quiet[1024] = {0};
            void *silent = HGVoiceCreate(p);
            assert(silent);
            size_t q = HGVoiceProcess(silent, quiet, 1024, pieces);
            for (size_t j=0; j<q; j++) assert(!pieces[j]);
            HGVoiceDestroy(silent);
            HGVoiceDestroy(a);
            HGVoiceDestroy(b);
        }
    }
    puts("84 processing checks passed");
}
"""
with tempfile.TemporaryDirectory() as folder:
    test = Path(folder) / "check.c"
    test.write_text(source.replace("CASES", "\n".join(cases)))
    binary = Path(folder) / "check"
    opus = root / "OpusBinding"
    subprocess.run([os.getenv("CC", "cc"), "-std=c11", "-O1", "-Wall", "-Wextra", "-Werror",
                    "-fsanitize=address,undefined", "-I", str(opus / "PublicHeaders/OpusBinding"),
                    str(opus / "Sources/HGVoice.c"), str(test), "-lm", "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)