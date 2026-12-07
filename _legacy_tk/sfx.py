"""音效：运行时合成短促 WAV；出牌音与按键音按两档音量分开放。"""

import array
import io
import math
import os
import struct
import sys
import tempfile
import threading
import wave

RATE = 22050


def _get_base_dir():
    """获取资源基础目录，兼容开发环境和 PyInstaller 打包。"""
    if getattr(sys, 'frozen', False):
        return sys._MEIPASS
    return os.path.dirname(os.path.abspath(__file__))


_CACHE_DIR = os.path.join(_get_base_dir(), "assets", "sfx")

# 真实录音：文件已经躺在 assets/sfx 里，只负责播放，不参与合成。
# 这是本项目唯一的第三方素材（爱给网《男人man1》），出处与授权口径见根目录 素材出处.md。
EXTERNAL_SOUNDS = ("man",)

# 点按钮、点牌、操作被驳回时那一声固定短音；其余（出牌、命中、语音）算对局音。
UI_SOUNDS = ("click", "error")
GROUP_PLAY = "play"
GROUP_UI = "ui"

# winsound 没有音量接口，只能把按档位衰减出来的副本写到临时目录里再放。
_VOL_DIR = os.path.join(tempfile.gettempdir(), "shanji_sfx")

RECIPES = {
    # name: (duration, [(freq_start, freq_end, volume, waveform)])
    "click":   (0.05, [(1400, 900, 0.22, "square")]),
    "card":    (0.14, [(520, 1500, 0.20, "sine"), (260, 700, 0.10, "sine")]),
    "hit":     (0.22, [(180, 55, 0.42, "sine"), (900, 200, 0.16, "square")]),
    "dodge":   (0.18, [(900, 1800, 0.20, "sine")]),
    "heal":    (0.30, [(520, 1040, 0.22, "sine")]),
    "death":   (0.45, [(420, 70, 0.34, "sine")]),
    "turn":    (0.26, [(660, 990, 0.20, "sine"), (990, 660, 0.12, "sine")]),
    "skill":   (0.34, [(440, 880, 0.20, "triangle"), (1320, 1760, 0.10, "sine")]),
    "win":     (0.80, [(523, 523, 0.24, "sine"), (659, 659, 0.24, "sine"), (1046, 1046, 0.26, "sine")]),
    "lose":    (0.80, [(523, 392, 0.24, "sine"), (392, 262, 0.24, "sine")]),
    "error":   (0.16, [(300, 180, 0.24, "square")]),
}


def _waveform(kind: str, phase: float) -> float:
    p = phase % 1.0
    if kind == "square":
        return 1.0 if p < 0.5 else -1.0
    if kind == "triangle":
        return 4.0 * abs(p - 0.5) - 1.0
    return math.sin(2 * math.pi * p)


def _synth(name: str) -> bytes:
    recipe = RECIPES[name]
    duration, layers = recipe
    n = int(RATE * duration)
    samples = [0.0] * n
    for freq_a, freq_b, vol, shape in layers:
        phase = 0.0
        for i in range(n):
            t = i / n
            freq = freq_a + (freq_b - freq_a) * t
            phase += freq / RATE
            # 起音 8%，其余指数衰减
            env = min(1.0, t / 0.08) * math.exp(-3.2 * t)
            samples[i] += _waveform(shape, phase) * vol * env
    frames = bytearray()
    for v in samples:
        v = max(-1.0, min(1.0, v))
        frames += struct.pack("<h", int(v * 32767))
    return bytes(frames)


def _write_wav(name: str) -> str | None:
    os.makedirs(_CACHE_DIR, exist_ok=True)
    path = os.path.join(_CACHE_DIR, f"{name}.wav")
    if os.path.exists(path):
        return path
    if name not in RECIPES:
        # 真实录音缺文件就没得放，别拿合成配方去凑一个不像的声音。
        return None
    try:
        with wave.open(path, "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(_synth(name))
        return path
    except Exception:
        return None


def _attenuated(name: str, src: str, level: float) -> str:
    """把 WAV 按档位音量缩小一份放到临时目录，返回副本路径。

    winsound 只能整档播放，没有音量参数，所以衰减只能落在文件上。
    5% 一档，滑条拖一下不会重写一遍文件；出不了副本就照原样放，
    宁可在音量上差一点，也不要让界面没了声音。
    """
    pct = max(5, min(100, int(round(level * 20)) * 5))
    os.makedirs(_VOL_DIR, exist_ok=True)
    out = os.path.join(_VOL_DIR, f"{name}_{pct}.wav")
    if os.path.exists(out):
        return out
    try:
        with wave.open(src, "rb") as r:
            if r.getsampwidth() != 2:
                return src
            params, frames = r.getparams(), r.readframes(r.getnframes())
        samples = array.array("h", frames)
        for i, v in enumerate(samples):
            samples[i] = v * pct // 100
        with wave.open(out, "wb") as w:
            w.setparams(params)
            w.writeframes(samples.tobytes())
        return out
    except Exception:
        return src


class SoundPlayer:
    """播放合成音效；非 Windows 平台自动静默。"""

    def __init__(self):
        self.enabled = True
        ## 两档相对音量：满档就是原始 WAV，往下按 5% 一档出衰减副本。
        self.volumes = {GROUP_PLAY: 1.0, GROUP_UI: 1.0}
        self._winsound = None
        self._paths: dict[str, str] = {}
        self._lock = threading.Lock()
        try:
            import winsound
            self._winsound = winsound
        except ImportError:
            self._winsound = None

    @staticmethod
    def group_of(name: str) -> str:
        return GROUP_UI if name in UI_SOUNDS else GROUP_PLAY

    def set_volume(self, group: str, value: float) -> None:
        if group in self.volumes:
            self.volumes[group] = max(0.0, min(1.0, float(value)))

    def toggle(self) -> bool:
        self.enabled = not self.enabled
        return self.enabled

    def warm(self):
        """提前生成全部音效文件，避免首次播放卡顿。"""
        if not self._winsound:
            return
        for name in list(RECIPES) + list(EXTERNAL_SOUNDS):
            with self._lock:
                if name not in self._paths:
                    self._paths[name] = _write_wav(name) or ""

    def play(self, name: str):
        # 不在名单里的名字会被 _write_wav 解析成空串，这里不必再拦一遍。
        if not self.enabled or not self._winsound:
            return
        level = self.volumes[self.group_of(name)]
        if level <= 0.001:
            return
        with self._lock:
            path = self._paths.get(name)
            if path is None:
                path = _write_wav(name) or ""
                self._paths[name] = path
        if not path:
            return
        if level < 0.999:
            path = _attenuated(name, path, level)
        try:
            self._winsound.PlaySound(path, self._winsound.SND_FILENAME | self._winsound.SND_ASYNC)
        except Exception:
            pass
