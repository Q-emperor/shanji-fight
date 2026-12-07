#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""一次性迁移：把 game_engine.gd 按「规则大块」拆到 scripts/core/rules/*.gd。

为什么是这种形状（不是继承、不是 include）：
  - GDScript 没有 partial class，也不允许 A↔B 循环 preload（实测运行时失败）；
  - 规则块之间互相递归调用（回合→出牌→伤害→濒死→回合），所以只能单向依赖：
    engine 在文件头 preload 各规则块；规则块只持有一个无类型的 `e`（engine 实例），
    用 e.<字段> / e.<方法>() 动态回调。engine 里每个函数留一行转发壳，
    这样 bot_ai / engine_host / 所有自检的调用点一个字都不用改。

跑法（只在重构那一次跑，跑完提交；重复跑会因为目标文件已存在而拒绝）：
    python tools/migrations/split_engine.py
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CORE = ROOT / "shanji_godot" / "scripts" / "core"
SRC = CORE / "game_engine.gd"
RULES = CORE / "rules"

# 规则块：文件名 -> (类名, engine 里的实例变量, 函数名列表)
SECTIONS = {
    "lobby.gd": ("LobbyRules", "_lobby", [
        "add_player", "start_game", "_assign_teams", "_seat_lords_first",
        "foes_of", "side_of", "is_last_of_side", "last_stand_now", "_build_role_list",
    ]),
    "deck.gd": ("DeckRules", "_deck", [
        "_shuffle", "_reshuffle", "_take_deck_card", "draw_cards", "_to_discard",
        "_after_armor_lost", "_discard_hand_card", "_consume_hand_card",
        "_discardable_count", "_discard_target_cards", "_check_lianying",
    ]),
    "turn_flow.gd": ("TurnRules", "_turn", [
        "_start_turn", "_judge_phase", "_judge_next", "_next_alive_after",
        "_draw_phase", "_enter_play", "_back_to_play", "_chain_finished",
        "_any_dying", "end_turn", "discard_to_limit", "_finish_turn", "_advance_turn",
    ]),
    "play_entry.gd": ("PlayRules", "_play", [
        "play_card", "_play_basic", "_can_use_as_attack", "trick_convert_tag",
        "_can_use_as_dodge", "_find_attack_card", "_has_attack_answer",
        "_has_dodge_answer", "_has_aoe_answer", "_settle_cause_card",
        "_open_dodge", "_open_duel", "_open_borrow", "_attack_limit_reached",
        "_armor_blocks_attack", "_bagua_repels", "attack_convert_skill",
        "_attack_max_targets", "_play_equipment", "_unequip",
    ]),
    "attack.gd": ("AttackRules", "_attack", [
        "_play_attack", "zhangba_ready", "use_zhangba", "respond_dodge",
        "_on_dodge_weapon_option", "_attack_dodged", "_qilin_ready",
        "_resolve_attack_hit", "_advance_attack", "_weapon_choice_pa",
        "_attack_chain_resume", "_weapon_continue", "respond_weapon_choice",
        "respond_axe_discard", "_axe_chosen", "_apply_weapon_choice",
        "_decline_pre_damage", "_take_horse",
    ]),
    "trick.gd": ("TrickRules", "_trick", [
        "_play_stratagem", "_open_nullify", "_alive_ids_without",
        "_holds_nullification", "_nullify_ask_order", "_close_nullify",
        "_prune_nullify_queue", "_open_pick_card", "_judge_area_has",
        "_open_harvest", "_grant_harvest", "_open_harvest_pick",
        "respond_harvest", "_finish_harvest", "respond_fanjian",
        "respond_nullify", "_aoe_advance", "respond_aoe", "respond_duel",
        "respond_pick_card", "respond_borrow_sword",
    ]),
    "damage.gd": ("DamageRules", "_damage", [
        "_detach_card", "respond_peach", "_rescue_dying", "_deal_damage",
        "_trigger_damage_skills", "_holds_peach", "_peach_ask_order",
        "_handle_dying", "_finish_death", "_check_win",
    ]),
    "skills.gd": ("SkillRules", "_skills", [
        "use_skill", "_use_zhiheng", "_use_rende", "_use_fanjian", "_use_kurou",
    ]),
    "state_io.gd": ("StateIORules", "_state_io", [
        "get_game_state", "_role_visible", "_visible_team_lords", "_serialize_pending",
    ]),
}

ENUMS = {"GamePhase", "TurnPhase", "Role"}
FIELDS = {
    "players", "seat_order", "deck", "discard_pile", "current_player_id",
    "turn_number", "phase", "turn_phase", "pending_action", "game_log",
    "role_distribution", "brawl_mode", "team_mode", "team_open", "teams",
    "team_lords", "lord_player_id", "winner_team", "winner_id",
    "_casting_card", "_rng",
}
CONSTS = {
    "ROLE_NAMES", "TEAM_NAMES", "EQUIP_SLOTS", "MAX_PLAYERS",
    "BRAWL_MAX_PLAYERS", "TEAM_PLAYERS", "SUIT_CN", "ZHANGBA", "CHASE_SWORD",
    "ROCK_AXE", "ICE_SWORD", "QILIN_BOW", "FIRE_FAN", "HALBERD", "CAST_SKILLS",
}

FUNC_RE = re.compile(r"^(static )?func (\w+)\(")
DECL_RE = re.compile(r"^(static func |func |class |const |# ----------)")


def skip_string(text: str, i: int) -> int:
    """从引号处返回字符串结束后的下标（处理 \\ 转义与三引号）。"""
    q = text[i]
    if text.startswith(q * 3, i):
        j = text.find(q * 3, i + 3)
        return len(text) if j < 0 else j + 3
    j = i + 1
    while j < len(text):
        if text[j] == "\\":
            j += 2
            continue
        if text[j] == q:
            return j + 1
        j += 1
    return len(text)


def rewrite(text: str, methods: set, params: set) -> str:
    """把一段规则函数体改写成通过 e 访问引擎的形态。"""
    out = []
    i, n = 0, len(text)
    prev = ""          # 上一个非空白字符
    while i < n:
        c = text[i]
        if c in ('"', "'"):
            j = skip_string(text, i)
            out.append(text[i:j])
            i = j
            prev = c
            continue
        if c == "#":
            j = text.find("\n", i)
            j = n if j < 0 else j
            out.append(text[i:j])
            i = j
            continue
        if c.isalpha() or c == "_":
            m = re.match(r"[A-Za-z_][A-Za-z0-9_]*", text[i:])
            name = m.group(0)
            j = i + len(name)
            k = j
            while k < n and text[k] in " \t":
                k += 1
            call = k < n and text[k] == "("
            if prev == ".":
                out.append(name)
            elif name == "self":
                out.append("e")
            elif name in ENUMS and k < n and text[k] == ".":
                out.append("e." + name)
            elif call and name in methods:
                out.append("e." + name)
            elif not call and name in params:
                out.append(name)
            elif not call and name in FIELDS:
                out.append("e." + name)
            elif not call and name in CONSTS:
                out.append("e." + name)
            else:
                out.append(name)
            i = j
            prev = name[-1]
            continue
        out.append(c)
        if not c.isspace():
            prev = c
        i += 1
    return "".join(out)


def param_names(sig: str) -> list:
    """从 func 签名里取参数名（含跨行），忽略类型与默认值。"""
    start = sig.find("(")
    depth, end = 0, -1
    for idx in range(start, len(sig)):
        ch = sig[idx]
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
            if depth == 0:
                end = idx
                break
    inner = sig[start + 1:end]
    parts, depth, cur = [], 0, ""
    for ch in inner:
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        if ch == "," and depth == 0:
            parts.append(cur)
            cur = ""
        else:
            cur += ch
    if cur.strip():
        parts.append(cur)
    names = []
    for p in parts:
        head = p.strip().split("=")[0].split(":")[0].strip()
        if head:
            names.append(head)
    return names


def sig_end_at(lines, start):
    depth, j = 0, start
    while j < len(lines):
        line = lines[j]
        i = 0
        while i < len(line):
            ch = line[i]
            if ch in ('"', "'"):
                i = skip_string(line, i)
                continue
            if ch == "#":
                break
            if ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
            i += 1
        if depth <= 0 and line.rstrip().endswith(":"):
            return j
        j += 1
    raise RuntimeError("签名没找到结尾：" + lines[start])


def main() -> int:
    if (RULES / "lobby.gd").exists():
        print("目标已存在：scripts/core/rules/，看起来已经拆过了；不重复执行。")
        return 1
    lines = SRC.read_text(encoding="utf-8").split("\n")
    all_funcs = {}
    for idx, line in enumerate(lines):
        m = FUNC_RE.match(line)
        if m:
            all_funcs[m.group(2)] = idx
    methods = set(all_funcs)

    # 校验映射：每个被搬走的函数都存在，且没有漏搬的（core 名单之外全要搬）
    moved = {name for _, _, funcs in SECTIONS.values() for name in funcs}
    missing = moved - methods
    if missing:
        raise SystemExit("映射里有不存在的函数：%s" % sorted(missing))
    core = methods - moved
    print("规则块函数 %d 个，引擎保留 %d 个：%s" % (len(moved), len(core), sorted(core)))

    RULES.mkdir(parents=True, exist_ok=True)

    # 1) 先抽 PlayerState 成独立脚本
    ps_start = next(i for i, l in enumerate(lines) if l.startswith("class PlayerState extends RefCounted:"))
    ps_end = next(i for i, l in enumerate(lines) if l.startswith("static func card_tag"))
    while ps_end > ps_start and (not lines[ps_end - 1].strip() or lines[ps_end - 1].startswith("#")):
        ps_end -= 1
    body = []
    for l in lines[ps_start + 1:ps_end]:
        body.append(l[1:] if l.startswith("\t") else l)
    ps_text = "\n".join(body).rstrip() + "\n"
    ps_text = ps_text.replace("var p: PlayerState = all_players.get(str(pid))",
                              "var p = all_players.get(str(pid))")
    ps_text = ps_text.replace("var target: PlayerState = all_players.get(target_id)",
                              "var target = all_players.get(target_id)")
    (CORE / "player_state.gd").write_text(
        "## 单个玩家的状态（从 game_engine.gd 的内部类抽出，行为不变）。\n"
        "## engine 里用 `const PlayerState := preload(...)` 保 `GameEngine.PlayerState` 兼容。\n"
        "extends RefCounted\n\n" + ps_text,
        encoding="utf-8")

    # 2) 每个规则块：抽函数（含紧贴的注释），改写，写文件
    section_texts = {}
    for fname, (cls, _var, funcs) in SECTIONS.items():
        chunks = []
        for name in funcs:
            start = all_funcs[name]
            doc = start
            while doc - 1 >= 0 and lines[doc - 1].startswith("#"):
                doc -= 1
            end = sig_end_at(lines, start)
            j = end + 1
            while j < len(lines) and DECL_RE.match(lines[j]) is None:
                j += 1
            body_end = j - 1
            while body_end > end and not lines[body_end].strip():
                body_end -= 1
            while body_end > end and lines[body_end].startswith("#"):
                body_end -= 1
            while body_end > end and not lines[body_end].strip():
                body_end -= 1
            text = "\n".join(lines[doc:body_end + 1])
            sig = "\n".join(lines[start:end + 1])
            pnames = param_names(sig)
            locals_ = set(pnames)
            for l in lines[end + 1:body_end + 1]:
                m = re.match(r"\s*var (\w+)", l)
                if m:
                    locals_.add(m.group(1))
                m = re.match(r"\s*for (\w+) in ", l)
                if m:
                    locals_.add(m.group(1))
            body_text = "\n".join(lines[end + 1:body_end + 1])
            rewritten = sig + "\n" + rewrite(body_text, methods, locals_)
            chunks.append(("\n".join(lines[doc:start]) + "\n" if doc < start else "") + rewritten)
        header = (
            "## 规则块：%s（由 game_engine.gd 转发调用，行为与原引擎逐字节一致）。\n"
            "##\n"
            "## 这里只通过 `e`（GameEngine 实例）读写状态，不 preload 引擎，避免循环依赖。\n"
            "## 改函数签名时记得同步 game_engine.gd 里的转发壳。\n"
            "extends RefCounted\n\n"
            "const PlayerState := preload(\"res://scripts/core/player_state.gd\")\n\n"
            "var e   # GameEngine 实例，故意不写类型（类型会形成循环 preload）\n\n\n"
            "func _init(engine) -> void:\n\te = engine\n\n\n" % cls
        )
        section_texts[fname] = header + "\n\n\n".join(chunks).rstrip() + "\n"

    # 3) 引擎：自底向上把函数换成转发壳；顺手删掉内部类
    replacements = []
    for fname, (cls, var, funcs) in SECTIONS.items():
        for name in funcs:
            start = all_funcs[name]
            doc = start
            while doc - 1 >= 0 and lines[doc - 1].startswith("#"):
                doc -= 1
            end = sig_end_at(lines, start)
            j = end + 1
            while j < len(lines) and DECL_RE.match(lines[j]) is None:
                j += 1
            body_end = j - 1
            while body_end > end and not lines[body_end].strip():
                body_end -= 1
            while body_end > end and lines[body_end].startswith("#"):
                body_end -= 1
            while body_end > end and not lines[body_end].strip():
                body_end -= 1
            sig = lines[start:end + 1]
            pnames = param_names("\n".join(sig))
            ret = re.search(r"->\s*([^:]+):\s*$", " ".join(x.strip() for x in sig))
            if not ret:
                raise SystemExit("签名里没读到返回类型：" + lines[start])
            ret_type = ret.group(1).strip()
            call = "%s.%s(%s)" % (var, name, ", ".join(pnames))
            fw = ["## 规则实现见 rules/%s" % fname if name == funcs[0] else None,
                  ]
            fw = [x for x in fw if x is not None]
            fw += sig
            fw.append("\t" + ("return " if ret_type != "void" else "") + call)
            replacements.append((doc, body_end, fw))

    replacements.sort(key=lambda x: x[0], reverse=True)
    for doc, body_end, fw in replacements:
        lines[doc:body_end + 1] = fw

    # 删内部类，插 const 别名与规则块声明
    ps_start = next(i for i, l in enumerate(lines) if l.startswith("class PlayerState extends RefCounted:"))
    ps_end = next(i for i, l in enumerate(lines) if l.startswith("static func card_tag"))
    while ps_end > ps_start and (not lines[ps_end - 1].strip() or lines[ps_end - 1].startswith("#")):
        ps_end -= 1
    del lines[ps_start:ps_end]

    preloads = ["const PlayerState := preload(\"res://scripts/core/player_state.gd\")", ""]
    preloads.append("## 规则块（每个大块一个文件）：本类只留状态、公开入口和转发壳。")
    for fname, (cls, var, _f) in SECTIONS.items():
        preloads.append("const %s := preload(\"res://scripts/core/rules/%s\")" % (cls, fname))
    preloads.append("")
    for fname, (cls, var, _f) in SECTIONS.items():
        preloads.append("var %s: %s" % (var, cls))
    ext = next(i for i, l in enumerate(lines) if l.startswith("extends "))
    lines[ext + 1:ext + 1] = [""] + preloads

    # _init 里构造规则块
    init_at = next(i for i, l in enumerate(lines) if l.startswith("func _init()"))
    lines[init_at + 2:init_at + 2] = ["\t%s = %s.new(self)" % (var, cls)
                                       for _f, (cls, var, _x) in SECTIONS.items()]

    new_src = "\n".join(lines)
    # 收拾连续空行
    new_src = re.sub(r"\n{4,}", "\n\n\n", new_src).rstrip() + "\n"
    SRC.write_text(new_src, encoding="utf-8")

    for fname, text in section_texts.items():
        (RULES / fname).write_text(text, encoding="utf-8")

    print("完成：player_state.gd + %d 个规则块；引擎 %d 行 -> %d 行"
          % (len(SECTIONS), len(lines), len(new_src.split("\n"))))
    return 0


if __name__ == "__main__":
    sys.exit(main())
