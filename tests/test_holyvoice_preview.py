"""Source-level integration checks. These do not exercise AVFoundation.
On device, test both permission paths, 30 s stop, interruption, switching
effects and A/B, background discard, headset removal, and chat recording
after closing the editor. Verify a personal call on a second device.
"""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1] / "submodules"
peer = root / "TelegramUI/Components/PeerInfo/PeerInfoScreen"
panel = (peer / "Sources/HolyModController.swift").read_text()
preview = (peer / "Sources/HolyVoicePreview.swift").read_text()
header = (root / "OpusBinding/PublicHeaders/OpusBinding/HGVoice.h").read_text()
assert '"//submodules/OpusBinding"' in (peer / "BUILD").read_text()
fields = set(re.findall(r'\b\w+\b', header.split("typedef struct {")[1].split("}")[0])) - {"float"}
mapped = set(re.findall(r'^    p\.(\w+) = ', preview, re.M))
assert mapped == fields, (mapped, fields)
for key in fields - {"speed", "depth"}:
    assert f'p.{key} = m.{key}\n' in preview
assert "p.speed = call ? 1 : m.speed" in preview
assert "HGVoiceResetForCall(state, p)" in preview
assert "settings.recordingMix()" in preview
assert "HGVoiceDestroy(state)" in preview and "pcm.count * 2" in preview
assert "HolyCallVoiceList(clip: clip)" in panel
assert panel.count("audition.stop()") == 2
assert panel.count("audition.audition()") == 2
assert "didEnterBackgroundNotification" in preview and "removeTap(onBus: 0)" in preview
assert "rate * 30" in preview and "if t >= 30" in preview
assert not any(x in preview for x in ("UserDefaults", "URLSession", "FileManager", "AVAudioFile", "AVAudioRecorder"))
print("Preview source checks passed for",len(fields),"DSP parameters, shared clip and cleanup")
