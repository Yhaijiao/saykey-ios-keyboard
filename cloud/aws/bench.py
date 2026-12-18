"""Time recognition on the server: synthetic speech of ~5/15/30 s through the
loopback ASR. Prints seconds per clip; nothing is saved. Run on the server:
  sudo /srv/capswriter/venv-bridge/bin/python -B /srv/capswriter/app/cloud/aws/bench.py
"""
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import uuid

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'bridge'))
from voice import DesktopASR

TEXT = '今天下午三点我们在会议室讨论一下新产品的发布计划，请大家提前准备好材料。'


def clip(folder, repeats):
    wav, pcm = Path(folder) / 'b.wav', Path(folder) / 'b.f32'
    subprocess.run(['espeak-ng', '-v', 'cmn', '-s', '150', '-w', str(wav), TEXT * repeats], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', str(wav), '-ar', '16000', '-ac', '1', '-f', 'f32le', str(pcm)],
                   check=True)
    return pcm.read_bytes()


def main():
    asr = DesktopASR(6016)
    if not asr.available(): raise SystemExit('ASR not running')
    with tempfile.TemporaryDirectory() as folder:
        for repeats in (1, 3, 6):
            audio = clip(folder, repeats)
            seconds = len(audio) / 4 / 16000
            start = time.monotonic()
            text = asr.transcribe(audio, 'bench-' + uuid.uuid4().hex)
            took = time.monotonic() - start
            print(f'audio {seconds:5.1f} s -> recognized in {took:5.2f} s ({len(text)} chars)')


if __name__ == '__main__': main()
