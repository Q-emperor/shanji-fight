"""一次性迁移：把 game_table.gd 里「日志 -> 桌面特效」这一簇拆到 table_fx.gd。

做法是文本手术而不是手抄：
- 按注释/函数锚点切块，连注释一起搬走，不留孤儿说明；
- 搬走的代码里，凡是读写桌面成员（_player_rows、_fx、player_id 等）的，统一加 `t.` 前缀，
  字符串和注释里的同名内容不动；
- 原文件留转发壳，外部调用点一行都不用改。
跑完用 git diff 核对，再把本脚本留着当历史记录。
"""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
GT = ROOT / "shanji_godot" / "scripts" / "ui" / "game_table.gd"
FX = ROOT / "shanji_godot" / "scripts" / "ui" / "table_fx.gd"


def find_func(lines, name, start=0):
    for i in range(start, len(lines)):
        if lines[i].lstrip("static ").startswith("func %s(" % name):
            return i
    raise SystemExit("找不到函数 %s" % name)


def find_line(lines, prefix, start=0):
    for i in range(start, len(lines)):
        if lines[i].startswith(prefix):
            return i
    raise SystemExit("找不到行 %s" % prefix)


def comment_start(lines, i):
    """从 i 往上把紧邻的注释行也算进这一块。"""
    j = i - 1
    while j >= 0 and lines[j].lstrip().startswith("#"):
        j -= 1
    return j + 1


EXTERNAL = re.compile(r"(?<![\w.])(_player_rows|_seat_badges|_fx|_surface|_deck_pile|"
                      r"_discard_pile|_hand_box|player_id|online_mode)\b")
DISPLAY = re.compile(r"(?<![\w.])_display_name\(")


def rewrite(chunk: str) -> str:
    """只改代码段：双引号字符串和 # 注释原样保留。"""
    out = []
    for line in chunk.split("\n"):
        buf = []
        i = 0
        n = len(line)
        in_str = False
        while i < n:
            ch = line[i]
            if in_str:
                buf.append(ch)
                if ch == '"' and (i == 0 or line[i - 1] != "\\"):
                    in_str = False
                i += 1
                continue
            if ch == '"':
                in_str = True
                buf.append(ch)
                i += 1
                continue
            if ch == "#":
                buf.append(line[i:])
                break
            j = i
            while j < n and line[j] not in '"#':
                j += 1
            seg = line[i:j]
            seg = DISPLAY.sub("t._display_name(", seg)
            seg = EXTERNAL.sub(r"t.\1", seg)
            buf.append(seg)
            i = j
        out.append("".join(buf))
    return "\n".join(out)


def main():
    text = GT.read_text(encoding="utf-8")
    lines = text.split("\n")

    i_rx_cmt = find_line(lines, "# 日志行解析：桌面特效全部由引擎日志派生")
    i_rx0 = find_line(lines, "var _rx_damage: RegEx", i_rx_cmt)
    i_rx1 = find_line(lines, "var _rx_shuffle: RegEx", i_rx0)

    i_comp = comment_start(lines, find_func(lines, "_compile_regexes"))
    i_setup_cmt = find_line(lines, "## 单人模式开局", i_comp)

    i_attack = comment_start(lines, find_func(lines, "is_attack_play_line"))
    i_fx_hdr = find_line(lines, "# 桌面特效：全部由引擎日志派生", i_attack)
    i_color = find_func(lines, "_colorize_log", i_fx_hdr)

    assert i_rx_cmt < i_comp < i_attack < i_fx_hdr < i_color

    blocks = [
        lines[i_rx_cmt:i_rx1 + 1],
        lines[i_comp:i_setup_cmt],
        lines[i_attack:i_fx_hdr],
        lines[i_fx_hdr:i_color],
    ]

    fx_src = (
        "## 桌面特效导演（从 game_table.gd 抽出，行为不变）。\n"
        "## 只通过 `t` 读写桌面成员；这一簇里唯一进规则的地方是照着引擎日志派生特效，\n"
        "## 所以拆出去以后单机/联机都不受影响。\n"
        "extends RefCounted\n"
        "class_name TableFx\n"
        "\n"
        "## game_table.gd 的实例。故意不写类型，避免与 game_table 形成循环依赖。\n"
        "var t\n"
        "\n"
        + rewrite("\n".join(blocks[0])) + "\n"
        + "\n\nfunc _init(table) -> void:\n\tt = table\n\t_compile_regexes()\n\n"
        + rewrite("\n".join(blocks[1])) + "\n"
        + "\n\n" + rewrite("\n".join(blocks[2])) + "\n"
        + "\n\n" + rewrite("\n".join(blocks[3])) + "\n"
    )

    fx_src = fx_src.replace("var tw := t._fx.create_tween()",
                            "var tw: Tween = t._fx.create_tween()")

    if FX.exists():
        raise SystemExit("table_fx.gd 已存在，拒绝覆盖：%s" % FX)

    # 从后往前删，行号才不漂。
    for lo, hi in sorted(
            [(i_rx_cmt, i_rx1 + 1), (i_comp, i_setup_cmt), (i_attack, i_fx_hdr), (i_fx_hdr, i_color)],
            reverse=True):
        del lines[lo:hi]

    body = "\n".join(lines)
    body = body.replace("func _ready() -> void:\n\t_compile_regexes()",
                        "func _ready() -> void:\n\t_fx_dir = FxDir.new(self)", 1)
    body = body.replace(
        'const DevTools := preload("res://scripts/ui/table_dev_tools.gd")',
        'const DevTools := preload("res://scripts/ui/table_dev_tools.gd")\n'
        'const FxDir := preload("res://scripts/ui/table_fx.gd")\n\n'
        "## 日志 -> 特效的导演（table_fx.gd）。这里只留转发壳，外部调用点不用改。\n"
        "var _fx_dir", 1)

    fwd = (
        "# ---------------------------------------------------------------------------\n"
        "# 桌面特效：实现在 table_fx.gd（TableFx）。\n"
        "# 转发壳保证 _update_log、焦点框、飞牌动画这些旧调用点一行不用改。\n"
        "# ---------------------------------------------------------------------------\n"
        "\n"
        "static func is_attack_play_line(line: String) -> bool:\n"
        "\treturn FxDir.is_attack_play_line(line)\n"
        "\n"
        "\n"
        "func _play_attack_voices(lines: Array) -> void:\n"
        "\t_fx_dir._play_attack_voices(lines)\n"
        "\n"
        "\n"
        "func _play_fx(lines: Array, state: Dictionary) -> void:\n"
        "\t_fx_dir._play_fx(lines, state)\n"
        "\n"
        "\n"
        "## 测试与开发工具直接按名字 call 这个两个：留壳，别让 call 找不到。\n"
        "func _fx_events(lines: Array, state: Dictionary) -> Array:\n"
        "\treturn _fx_dir._fx_events(lines, state)\n"
        "\n"
        "\n"
        "func _fx_damage(pid: String, amount: int) -> void:\n"
        "\t_fx_dir._fx_damage(pid, amount)\n"
        "\n"
        "\n"
        "func _fx_local(p: Vector2) -> Vector2:\n"
        "\treturn _fx_dir._fx_local(p)\n"
        "\n"
        "\n"
        "func _seat_anchor(pid: String) -> Control:\n"
        "\treturn _fx_dir._seat_anchor(pid)\n"
        "\n"
        "\n"
    )
    idx = body.index("func _colorize_log(")
    body = body[:idx] + fwd + body[idx:]

    FX.write_bytes(fx_src.encode("utf-8"))
    GT.write_bytes(body.encode("utf-8"))
    print("table_fx.gd 行数:", fx_src.count("\n"))
    print("game_table.gd 行数:", body.count("\n"))


if __name__ == "__main__":
    main()
