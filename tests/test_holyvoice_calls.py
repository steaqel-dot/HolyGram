"""Run python3 tests/test_holyvoice_calls.py. No calls, devices or mic needed."""
from pathlib import Path
import os, re, subprocess, tempfile
root = Path(__file__).resolve().parents[1] / "submodules"
opus = root / "OpusBinding"
catalog = (root / "AccountContext/Sources/HolyVoiceEffect.swift").read_text()
presets = re.findall(r'HolyPreset\(id: "(\w+)", title: .*?mix: HolyMix\((.+?)\)\)', catalog)
assert len(presets) == 26
setup = []
for name, fields in presets:
    assignments = ' '.join('p.' + field.replace(': ', ' = ') + ';' for field in fields.split(', '))
    setup.append('{ HGVoiceParams p{}; p.depth = 1; ' + assignments + ' run(p); }')
source = r"""
#include "HolyCallAudio.h"
#include <cmath>
#include <cassert>
#include <cstdio>
#include <thread>
#include <cstring>
using namespace holy;
int main() {
    auto control = std::make_shared<Control>();
    Capture processor(control);
    Capture other(std::make_shared<Control>());
    int16_t input[480], snapshot[480], silence[480]{};
    auto run = [&](HGVoiceParams p) {
        for (unsigned rate : {8000u,16000u,24000u,32000u,44100u,48000u}) {
            int n = rate / 100;
            control->set(p);
            size_t changed = 0, nonzero = 0;
            for (int i=0; i<65; ++i) {
                for (int k=0; k<n; ++k) input[k]=int16_t(12000 * sin((i*n+k)*6.2831853*227/rate));
                memcpy(snapshot,input,2*n);
                auto out = static_cast<const int16_t *>(processor.process(input,n,2,1,rate));
                assert(out && out != input && !memcmp(input,snapshot,2*n));
                assert(other.process(input,n,2,1,rate)==input);
                for (int k=0; k<n; ++k) {
                    changed += abs(input[k]-out[k])>50;
                    nonzero += out[k]!=0;
                }
            }
            assert(changed>n*3u && nonzero>n*3u);
            assert(!processor.process(input,n,2,2,rate));
            assert(!processor.process(input,481,2,1,rate));
            processor.process(input,n,2,1,rate);
            control->mute(true);
            assert(!memcmp(silence,processor.process(input,n,2,1,rate),n*2));
            control->mute(false);
            for(int i=0;i<24;i++) assert(!memcmp(silence,processor.process(silence,n,2,1,rate),n*2));
            control->set({});
            assert(processor.process(input,n,2,1,rate)==input);
        }
    };
    CASES
    HGVoiceParams p{};
    p.depth=1; p.pitch=-8; p.speed=0.7f;
    control->set(p);
    std::thread writer([&]{
        for(int i=0;i<3000;++i){p.pitch=-8+i%16;control->set(p);control->mute(i%3==0);}
    });
    for(int i=0;i<3000;++i) {
        auto out=processor.process(input,480,2,1,48000);
        assert(out && out!=input);
    }
    writer.join();
    puts("OK: 26 presets x 6 rates, bypass, isolated calls, mute/reset, concurrent updates");
}
""".replace('CASES', '\n'.join(setup))
with tempfile.TemporaryDirectory() as tmp:
    path=Path(tmp)
    (path/'check.cpp').write_text(source)
    flags=['-O1','-fsanitize=address,undefined','-fno-sanitize-recover=all','-fno-omit-frame-pointer']
    subprocess.run([os.getenv("CC","cc"),'-std=c11',*flags,'-I'+str(opus/'PublicHeaders/OpusBinding'),'-c',str(opus/'Sources/HGVoice.c'),'-o',str(path/'voice.o')],check=True)
    subprocess.run([os.getenv("CXX","c++"),'-std=c++20','-pthread',*flags,'-I'+str(opus/'PublicHeaders'),'-I'+str(root/'TgVoipWebrtc/Sources'),str(path/'check.cpp'),str(path/'voice.o'),'-o',str(path/'test')],check=True)
    subprocess.run([str(path/'test')],check=True)
