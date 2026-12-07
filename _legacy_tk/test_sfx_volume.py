"""
山鸡杀 - 音效分档音量自检（headless：不出声、不上屏、不碰你自己的设置文件）

规矩：
1. 出牌音（含【肘】那一声 man）走「出牌音效」一档，点按钮/点牌/被驳回那一声走「按键音效」一档，
   动一档不许牵动另一档；某一档归零就一声不出，另一档照常。
2. Tk 这端 winsound 没有音量参数，衰减只能落成临时目录里的副本：5% 一档，同档复用不重写，
   副本出不来就照原样放（宁可在音量上差一点，也别让界面哑掉）。
3. 两档存得回来（settings.json）；文件缺失、内容损坏退回默认，越界的掐回 0~1。
4. 顶栏「音量」开面板：两条滑条各管一档，百分比跟着走，试听按当前档出声，改一档存一档。

运行：python -X utf8 test_sfx_volume.py
"""

import array
import os
import shutil
import sys
import tempfile
import wave

import tkinter as tk

import client as C
import sfx

FAILS: list[str] = []


def check(cond: bool, label: str) -> bool:
    print("PASS:" if cond else "FAIL:", label)
    if not cond:
        FAILS.append(label)
    return cond


class FakeWinsound:
    """接住 winsound：只记下要放哪个文件，绝不出声。"""

    SND_FILENAME = 1
    SND_ASYNC = 1

    def __init__(self):
        self.calls: list[str] = []

    def PlaySound(self, path, flags=0):
        self.calls.append(path)


class DeadMessageBox:
    def __init__(self):
        self.calls: list[tuple[str, str]] = []

    def _rec(self, *args):
        self.calls.append((str(args[0]), str(args[1])))

    showinfo = showwarning = showerror = _rec


def write_wav(path: str, amplitude: int = 12000, frames: int = 64, sampwidth: int = 2) -> str:
    if sampwidth == 2:
        data = array.array("h", [amplitude if i % 2 == 0 else -amplitude
                                 for i in range(frames)]).tobytes()
    else:
        data = bytes([255, 0] * (frames // 2))
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(sampwidth)
        w.setframerate(sfx.RATE)
        w.writeframes(data)
    return path


def wav_peak(path: str) -> int:
    with wave.open(path, "rb") as r:
        samples = array.array("h", r.readframes(r.getnframes()))
    return max(abs(v) for v in samples) if samples else 0


# ---------------------------------------------------------------- 分组

def test_groups():
    play = ["man", "card", "hit", "dodge", "heal", "death", "turn", "skill", "win", "lose"]
    wrong = [n for n in play if sfx.SoundPlayer.group_of(n) != sfx.GROUP_PLAY]
    check(not wrong, "出牌、命中、语音这些对局音都算「出牌音效」一档（漏了：%s）" % "、".join(wrong))
    wrong = [n for n in ("click", "error") if sfx.SoundPlayer.group_of(n) != sfx.GROUP_UI]
    check(not wrong, "点按钮、被驳回这两声算「按键音效」一档")
    check("man" in sfx.EXTERNAL_SOUNDS, "man 仍是真实录音，没被合成配方顶掉")


# ---------------------------------------------------------------- 两档互不牵动

def test_two_levels(tmp: str):
    raw = {"man": write_wav(os.path.join(tmp, "man.wav")),
           "click": write_wav(os.path.join(tmp, "click.wav"))}
    p = sfx.SoundPlayer()
    p._winsound = FakeWinsound()
    p._paths = dict(raw)

    p.play("man")
    p.play("click")
    check(p._winsound.calls == [raw["man"], raw["click"]],
          "两档都满格时放的就是原文件：%s" % [os.path.basename(x) for x in p._winsound.calls])

    p.set_volume(sfx.GROUP_UI, 0.3)
    p._winsound.calls.clear()
    p.play("man")
    p.play("click")
    check(p._winsound.calls[0] == raw["man"], "只调按键档，出牌音照原样放")
    check(os.path.basename(p._winsound.calls[1]) == "click_30.wav",
          "按键档 30%% 放的是衰减副本：%s" % os.path.basename(p._winsound.calls[1]))

    p.set_volume(sfx.GROUP_PLAY, 0.0)
    p._winsound.calls.clear()
    p.play("man")
    check(p._winsound.calls == [], "出牌档归零后一声不出")
    p.play("click")
    check(p._winsound.calls == [os.path.join(sfx._VOL_DIR, "click_30.wav")],
          "出牌档静音不影响按键档")

    p.enabled = False
    p._winsound.calls.clear()
    p.set_volume(sfx.GROUP_UI, 0.8)
    p.play("click")
    check(p._winsound.calls == [], "顶栏把音效整个关掉时两档都不出声")

    p.enabled = True
    p.set_volume(sfx.GROUP_PLAY, 9.0)
    p.set_volume(sfx.GROUP_UI, -3.0)
    check(p.volumes[sfx.GROUP_PLAY] == 1.0 and p.volumes[sfx.GROUP_UI] == 0.0,
          "越界的档位掐回 0~1：%s" % p.volumes)


# ---------------------------------------------------------------- 衰减副本

def test_attenuate(tmp: str):
    src = write_wav(os.path.join(tmp, "hit_src.wav"), amplitude=12000)
    for level, expect in ((0.0, "5"), (0.02, "5"), (0.12, "10"), (0.13, "15"),
                          (0.3, "30"), (0.99, "100"), (1.0, "100")):
        got = os.path.basename(sfx._attenuated("hit", src, level))
        check(got == "hit_%s.wav" % expect,
              "档位 %g 落在 %s%% 这一格（得到 %s）" % (level, expect, got))

    copy = os.path.join(sfx._VOL_DIR, "hit_30.wav")
    check(wav_peak(copy) == 12000 * 30 // 100, "副本振幅按档位缩小：%d" % wav_peak(copy))
    check(os.path.getsize(copy) == os.path.getsize(src), "副本还是同采样率同长度的 PCM")

    with open(copy, "wb") as f:
        f.write(b"KEEP-EXISTING")
    again = sfx._attenuated("hit", src, 0.3)
    check(again == copy and open(copy, "rb").read() == b"KEEP-EXISTING",
          "同档第二次直接复用，不重写一遍")

    odd = write_wav(os.path.join(tmp, "odd.wav"), sampwidth=1)
    check(sfx._attenuated("odd", odd, 0.3) == odd, "非 16bit 的源文件照原样放，不硬改")


# ---------------------------------------------------------------- 落盘与读回

def test_settings(tmp: str):
    path = os.path.join(tmp, "cfg", "settings.json")
    C.SETTINGS_PATH = path

    C.save_sound_volumes({sfx.GROUP_PLAY: 0.42, sfx.GROUP_UI: 0.1})
    check(os.path.exists(path), "音量写得下去：%s" % path)
    back = C.load_sound_volumes()
    check(back == {sfx.GROUP_PLAY: 0.42, sfx.GROUP_UI: 0.1}, "存进去的两档原样读回来：%s" % back)

    with open(path, "w", encoding="utf-8") as f:
        f.write("{ 这不是 JSON")
    check(C.load_sound_volumes() == C.SOUND_DEFAULTS, "文件坏了退回默认，不弹窗不报错")

    os.remove(path)
    check(C.load_sound_volumes() == C.SOUND_DEFAULTS, "文件没写过也退回默认")

    with open(path, "w", encoding="utf-8") as f:
        f.write('{"play": 9, "ui": "-0.5", "别的键": "随手塞的"}')
    check(C.load_sound_volumes() == {sfx.GROUP_PLAY: 1.0, sfx.GROUP_UI: 0.0},
          "越界与杂项都收拾干净：%s" % C.load_sound_volumes())

    with open(path, "w", encoding="utf-8") as f:
        f.write("[]")
    check(C.load_sound_volumes() == C.SOUND_DEFAULTS, "顶层不是对象也不炸")

    C.save_sound_volumes({sfx.GROUP_PLAY: 1 / 3, sfx.GROUP_UI: 0.0})
    check(C.load_sound_volumes()[sfx.GROUP_PLAY] == 0.333, "存的时候按三位小数收口")


# ---------------------------------------------------------------- Tk 面板

def seat(pid: str, name: str) -> dict:
    return {"player_id": pid, "name": name, "hero": {"name": "刘备", "kingdom": "蜀"},
            "hp": 4, "max_hp": 4, "hand_count": 3, "equipment": {}, "judge_area": [],
            "is_alive": True, "is_dying": False, "role": "主公", "team": -1,
            "ai_controlled": False}


def state_packet(players: list[dict]) -> dict:
    return {"phase": "playing", "turn_phase": "出牌阶段", "turn_number": 3,
            "current_player_id": players[0]["player_id"], "players": players,
            "deck_count": 20, "discard_count": 5, "game_log": ["第3回合开始"],
            "brawl_mode": False, "team_mode": False, "team_open": False,
            "team_lords": {}, "pending_action": None, "stats": {},
            "ai_controlled": [], "spectators": 1, "roles_secret": False}


def find(widget, cls, pred=lambda w: True):
    out = []

    def walk(w):
        for child in w.winfo_children():
            if isinstance(child, cls) and pred(child):
                out.append(child)
            walk(child)

    walk(widget)
    return out


def test_dialog(tmp: str):
    ## 开机前先有一颗「上次调过的」值在文件里，客户端建出来就该接着用它。
    C.SETTINGS_PATH = os.path.join(tmp, "cfg", "settings.json")
    C.save_sound_volumes({sfx.GROUP_PLAY: 0.62, sfx.GROUP_UI: 0.2})

    C.messagebox = DeadMessageBox()
    c = C.GameClient()
    c.root.withdraw()
    c.sound._winsound = FakeWinsound()      # 真 winsound 会在测试里放出声音
    c.sound.enabled = True
    check(c.sound.volumes == {sfx.GROUP_PLAY: 0.62, sfx.GROUP_UI: 0.2},
          "开机读回上次那两档：%s" % c.sound.volumes)

    c._dispatch_message({"type": "room_joined", "player_id": "spec_1", "room_name": "音量房",
                         "host_id": "p0", "is_host": False, "announcement": "", "token": "",
                         "spectating": True, "hero_choices": [], "rerolls_left": 0,
                         "takeover": []})
    c._dispatch_message({"type": "game_state", "data": state_packet([seat("p0", "甲")])})
    c.root.update_idletasks()

    btns = {str(b.cget("text")) for b in find(c.root, tk.Button)}
    check("音量" in btns, "顶栏上有「音量」入口（现在这些：%s）"
          % "、".join(sorted(t for t in btns if "音" in t)))

    before = set(c.root.winfo_children())
    find(c.root, tk.Button, lambda b: str(b.cget("text")) == "音量")[0].invoke()
    c.root.update_idletasks()
    dialogs = [w for w in c.root.winfo_children()
               if isinstance(w, tk.Toplevel) and w not in before]
    check(len(dialogs) == 1, "点音量开出一个面板：%d 个" % len(dialogs))
    dialog = dialogs[0]

    labels = [str(l.cget("text")) for l in find(dialog, tk.Label)]
    check("出牌音效" in labels and "按键音效" in labels, "两档各有一行标题")
    scales = find(dialog, tk.Scale)
    check(len(scales) == 2, "面板里两条滑条：%d 条" % len(scales))
    check(all(int(float(s.cget("from"))) == 0 and int(float(s.cget("to"))) == 100
              for s in scales), "滑条都是 0~100 一整格")
    check([int(s.get()) for s in scales] == [62, 20],
          "滑条停在当前档位上：%s" % [s.get() for s in scales])
    check("62%" in labels and "20%" in labels, "百分比先写对了：%s"
          % [t for t in labels if t.endswith("%")])

    ## 拖动：只动第一档，第二档纹丝不动。
    c.sound._winsound.calls.clear()
    scales[0].set(80)
    c.root.update_idletasks()
    check(c.sound.volumes == {sfx.GROUP_PLAY: 0.8, sfx.GROUP_UI: 0.2},
          "拖出牌档不牵动按键档：%s" % c.sound.volumes)
    check("80%" in [str(l.cget("text")) for l in find(dialog, tk.Label)],
          "百分比跟着滑条走")

    previews = find(dialog, tk.Button, lambda b: str(b.cget("text")) == "试听")
    check(len(previews) == 2, "两档各带一个试听按钮：%d 个" % len(previews))
    previews[1].invoke()
    check(os.path.basename(c.sound._winsound.calls[-1]) == "click_20.wav",
          "试听放的是按键档当前那一格：%s" % c.sound._winsound.calls[-1])
    c.sound._winsound.calls.clear()
    previews[0].invoke()
    check(os.path.basename(c.sound._winsound.calls[-1]) == "man_80.wav",
          "试听跟着出牌档走：%s" % c.sound._winsound.calls[-1])

    ## 拖动当下就该落盘：程序被掐了也不该把刚调的音量抹回默认。
    check(C.load_sound_volumes() == {sfx.GROUP_PLAY: 0.8, sfx.GROUP_UI: 0.2},
          "拖一格就写进设置文件：%s" % C.load_sound_volumes())

    scales[1].set(0)
    dialog.destroy()
    c.root.update_idletasks()
    check(C.load_sound_volumes() == {sfx.GROUP_PLAY: 0.8, sfx.GROUP_UI: 0.0},
          "按键档归零当场生效也当场存住：%s" % C.load_sound_volumes())
    check(c.sound.volumes[sfx.GROUP_UI] == 0.0, "面板关了，档位还留着")

    ## 关掉的那一档再开面板，滑条该停在 0，而不是跳回默认。
    find(c.root, tk.Button, lambda b: str(b.cget("text")) == "音量")[0].invoke()
    c.root.update_idletasks()
    again = [w for w in c.root.winfo_children()
             if isinstance(w, tk.Toplevel) and w is not dialog]
    vals = [int(s.get()) for s in find(again[-1], tk.Scale)]
    check(vals == [80, 0], "重开面板停在刚才的位置：%s" % vals)
    again[-1].destroy()
    c.root.destroy()


def main():
    tmp = tempfile.mkdtemp(prefix="shanji_sfx_test")
    real_vol, real_cfg = sfx._VOL_DIR, C.SETTINGS_PATH
    sfx._VOL_DIR = os.path.join(tmp, "vol")
    try:
        test_groups()
        test_two_levels(tmp)
        test_attenuate(tmp)
        test_settings(tmp)
        test_dialog(tmp)
    finally:
        sfx._VOL_DIR, C.SETTINGS_PATH = real_vol, real_cfg
        shutil.rmtree(tmp, ignore_errors=True)

    print("-" * 46)
    if FAILS:
        print("有 %d 条没过：" % len(FAILS))
        for f in FAILS:
            print("  -", f)
        raise SystemExit(1)
    print("两档音量各走各的，存得住也放得响。")


if __name__ == "__main__":
    main()
