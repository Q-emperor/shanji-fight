"""
山鸡杀 - 游戏客户端
主界面 + 联机模式 + 单人模式
"""

import asyncio
import json
import os
import random
import re
import sys
import threading
import tkinter as tk
from tkinter import ttk, scrolledtext, messagebox
import websockets

from PIL import Image, ImageTk

import cardart
import sfx

from game import (GameEngine, GamePhase, TurnPhase, HEROES, EQUIP_DESC, CARD_DESC,
                  CardType, BasicCardKind, EquipKind, StratagemKind)


## 每人可以几次「换一批三张牌面重新挑」（与 server.py 的 HERO_REROLLS_MAX 一致）
HERO_REROLLS_MAX = 2

## 出牌时限的常用档（与 Godot 房间页同一组数；能不能收由服务器把关 5~600 秒）
PROMPT_CHOICES = [15, 30, 45, 60, 90, 120]

## 判定区里的延时锦囊各配一个颜色，座位上扫一眼就知道是谁被挂了什么。
JUDGE_COLORS = {"音乐": "#ce93d8", "直升机": "#ffee58"}

## Tk 客户端唯一的持久化：两档音效音量。存不下去（只读目录、盘满）就当没这回事，
## 大不了下次开机回到默认，不该因此弹一个窗挡在牌局前面。
SETTINGS_PATH = os.path.join(
    os.environ.get("LOCALAPPDATA") or os.path.expanduser("~"), "山鸡杀", "settings.json")
SOUND_DEFAULTS = {sfx.GROUP_PLAY: 1.0, sfx.GROUP_UI: 1.0}


def load_sound_volumes() -> dict:
    """读回两档音效音量；文件缺失、内容损坏都退回默认。"""
    try:
        with open(SETTINGS_PATH, encoding="utf-8") as f:
            raw = json.load(f)
    except Exception:
        raw = {}
    out = {}
    for group, default in SOUND_DEFAULTS.items():
        try:
            out[group] = max(0.0, min(1.0, float(raw.get(group, default))))
        except (AttributeError, TypeError, ValueError):
            out[group] = default
    return out


def save_sound_volumes(volumes: dict) -> None:
    try:
        os.makedirs(os.path.dirname(SETTINGS_PATH), exist_ok=True)
        with open(SETTINGS_PATH, "w", encoding="utf-8") as f:
            json.dump({g: round(float(v), 3) for g, v in volumes.items()}, f, ensure_ascii=False)
    except Exception:
        pass

## 这一行日志算不算「有人真把一张【肘】打了出去」：只认紧挨着【肘】的
## 使用 / 打出 / 当 三个动词，于是「拒绝出【肘】」「未出【肘】」
## 「【仁王盾】挡住了黑色的【肘】」「此【肘】视为火【肘】」这些结果行都不会误响；
## 装备说明里那句「你使用【肘】无视目标的防具」用「效果：」挡掉。
## 单机、联机两条路的日志都由引擎写，两个引擎的措辞都在这条规则覆盖内。
ATTACK_PLAY_RE = re.compile(r"(?:使用|打出)了?【肘】|当【肘】")


def is_attack_play_line(line: str) -> bool:
    if "【肘】" not in line or "效果：" in line:
        return False
    return ATTACK_PLAY_RE.search(line) is not None


def guanxing_top_order(order, selected):
    """观星置顶队列跟着点击顺序走：还选中的保持原位，新挑的排到末尾，取消的退回牌堆底。
    selected 是 Listbox 的 curselection（恒定升序），所以不能直接拿它当顺序用。"""
    kept = [i for i in order if i in selected]
    return kept + [i for i in selected if i not in kept]


def _get_base_dir():
    """获取资源基础目录，兼容开发环境和 PyInstaller 打包。"""
    if getattr(sys, 'frozen', False):
        return sys._MEIPASS
    return os.path.dirname(os.path.abspath(__file__))


class SinglePlayerGame:
    def __init__(self, client, player_name, player_hero, bot_count):
        self.client = client
        self.engine = GameEngine()
        self.player_name = player_name
        self.player_id = "local_player"

        self.engine.add_player(self.player_id, player_name)
        hero_names = list(HEROES.keys())
        for i in range(bot_count):
            bot_id = f"bot_{i}"
            bot_name = f"机器人{i + 1}"
            self.engine.add_player(bot_id, bot_name)

        total = 1 + bot_count
        brawl = total <= 3
        self.engine.start_game(brawl_mode=brawl,
                               hero_choices={self.player_id: player_hero})

    def get_state(self):
        return self.engine.get_game_state(for_player_id=self.player_id)

    def get_full_state(self):
        return self.engine.get_game_state()

    def play_card(self, card_id, targets):
        result = self.engine.play_card(self.player_id, card_id, targets)
        self._settle()
        return result

    def use_zhangba(self, card_ids, targets):
        result = self.engine.use_zhangba(self.player_id, card_ids, targets)
        self._settle()
        return result

    def respond_dodge(self, card_id):
        result = self.engine.respond_dodge(self.player_id, card_id)
        self._settle()
        return result

    def respond_borrow_sword(self, card_id):
        result = self.engine.respond_borrow_sword(self.player_id, card_id)
        self._settle()
        return result

    def respond_weapon_choice(self, accept):
        result = self.engine.respond_weapon_choice(self.player_id, accept)
        self._settle()
        return result

    def respond_nullify(self, play, card_id=None):
        result = self.engine.respond_nullify(self.player_id, play, card_id)
        self._settle()
        return result

    def respond_aoe(self, card_id=None):
        result = self.engine.respond_aoe(self.player_id, card_id)
        self._settle()
        return result

    def respond_peach(self, play, card_id=None):
        result = self.engine.respond_peach(self.player_id, play, card_id)
        self._settle()
        return result

    def respond_duel(self, card_id=None):
        result = self.engine.respond_duel(self.player_id, card_id)
        self._settle()
        return result

    def respond_fanjian(self, suit):
        result = self.engine.respond_fanjian(self.player_id, suit)
        self._settle()
        return result

    def respond_guanxing(self, top_ids, bottom_ids):
        result = self.engine.respond_guanxing(self.player_id, top_ids, bottom_ids)
        self._settle()
        return result

    def respond_pick_card(self, card_id=None):
        result = self.engine.respond_pick_card(self.player_id, card_id)
        self._settle()
        return result

    def use_skill(self, skill_name, params):
        result = self.engine.use_skill(self.player_id, skill_name, params)
        self._settle()
        return result

    def end_turn(self):
        result = self.engine.end_turn(self.player_id)
        self._settle()
        return result

    def discard(self, card_ids):
        result = self.engine.discard_to_limit(self.player_id, card_ids)
        self._settle()
        return result

    @staticmethod
    def _pending_signature(pa):
        return (pa.get("type"), pa.get("player"), pa.get("target"),
                pa.get("current"), pa.get("other"), pa.get("effective"),
                tuple(pa.get("ask_queue") or []), tuple(pa.get("queue") or []))

    def _auto_respond_bot_dodge(self):
        for i in range(60):
            pa = self.engine.pending_action
            if not pa or self.engine.phase != GamePhase.PLAYING:
                break
            pa_type = pa.get("type", "")
            before = self._pending_signature(pa)
            if pa_type == "await_dodge":
                pid = pa.get("target", "")
                if not pid.startswith("bot_"):
                    break
                self._bot_respond_dodge(pid)
            elif pa_type == "await_borrow_sword":
                pid = pa.get("player", "")
                if not pid.startswith("bot_"):
                    break
                self._bot_respond_borrow_sword(pid)
            elif pa_type == "await_weapon_choice":
                pid = pa.get("player", "")
                if not pid.startswith("bot_"):
                    break
                self._bot_respond_weapon_choice(pid)
            elif pa_type == "await_nullify":
                queue = pa.get("ask_queue") or []
                pid = queue[0] if queue else ""
                if not pid.startswith("bot_"):
                    break
                self._bot_respond_nullify(pid)
            elif pa_type == "await_peach":
                queue = pa.get("ask_queue") or []
                pid = queue[0] if queue else ""
                if not pid.startswith("bot_"):
                    break
                self._bot_respond_peach(pid)
            elif pa_type == "await_aoe":
                queue = pa.get("queue") or []
                pid = queue[0] if queue else ""
                if not pid.startswith("bot_"):
                    break
                self._bot_respond_aoe(pid)
            elif pa_type == "await_duel":
                pid = pa.get("current", "")
                if not pid.startswith("bot_"):
                    break
                self._bot_respond_duel(pid)
            elif pa_type == "await_fanjian":
                pid = pa.get("target", "")
                if not pid.startswith("bot_"):
                    break
                self._bot_respond_fanjian(pid)
            elif pa_type == "await_guanxing":
                pid = pa.get("player", "")
                if not pid.startswith("bot_"):
                    break
                self._bot_respond_guanxing(pid)
            elif pa_type == "await_pick_card":
                pid = pa.get("player", "")
                if not pid.startswith("bot_"):
                    break
                self._bot_respond_pick_card(pid)
            else:
                break
            # 每10次迭代让出控制权，防止UI卡顿
            if i % 10 == 9:
                self.root.update_idletasks()
            new_pa = self.engine.pending_action
            if new_pa is pa and self._pending_signature(new_pa) == before:
                break

    def _bot_respond_nullify(self, bot_id):
        pa = self.engine.pending_action
        player = self.engine.players.get(bot_id)
        card = None
        if player and player.is_alive:
            card = next((c for c in player.hand_cards
                         if c.kind == StratagemKind.NULLIFICATION), None)
        play = False
        if card is not None:
            if pa.get("effective", True):
                play = self._trick_hurts(bot_id, pa) and random.random() < 0.6
            else:
                play = pa.get("user") == bot_id and random.random() < 0.5
        self.engine.respond_nullify(bot_id, play, card.card_id if play and card else None)

    def _trick_hurts(self, bot_id, pa):
        stage = pa.get("stage")
        if stage == "aoe":
            return True
        if stage in ("duel", "pick"):
            return pa.get("target") == bot_id
        if stage == "borrow":
            return pa.get("weapon_holder") == bot_id or pa.get("victim") == bot_id
        return False

    def _auto_aoe_card(self, player, trick_name):
        if not player or not player.is_alive:
            return None
        want = BasicCardKind.ATTACK if trick_name == "跑操" else BasicCardKind.DODGE
        for c in player.hand_cards:
            if c.kind == want:
                return c.card_id
        if trick_name == "跑操" and player.hero.name == "关羽":
            for c in player.hand_cards:
                if c.suit.color == "red" and c.kind != BasicCardKind.PEACH:
                    return c.card_id
        if trick_name == "月考" and player.hero.name == "赵云":
            for c in player.hand_cards:
                if c.kind == BasicCardKind.ATTACK:
                    return c.card_id
        return None

    def _bot_respond_aoe(self, bot_id):
        pa = self.engine.pending_action
        player = self.engine.players.get(bot_id)
        card_id = self._auto_aoe_card(player, pa.get("trick_name", ""))
        if card_id is not None and player.hp > 2 and random.random() < 0.15:
            card_id = None
        self.engine.respond_aoe(bot_id, card_id)

    def _bot_respond_peach(self, bot_id):
        pa = self.engine.pending_action or {}
        player = self.engine.players.get(bot_id)
        card = next((c for c in player.hand_cards if c.kind == BasicCardKind.PEACH), None) \
            if player and player.is_alive else None
        dying = self.engine.players.get(pa.get("dying", ""))
        play = card is not None and self._bot_should_save(bot_id, dying)
        self.engine.respond_peach(bot_id, play, card.card_id if play else None)

    def _bot_should_save(self, bot_id, dying) -> bool:
        """求大台北：救自己无条件；身份局只救同阵营；大乱斗不救陌生人。"""
        if not dying or not dying.is_alive:
            return False
        if dying.player_id == bot_id:
            return True
        if self.engine.brawl_mode:
            return False
        return self._bot_is_ally(self.engine, bot_id, dying.player_id)

    def _bot_respond_duel(self, bot_id):
        player = self.engine.players.get(bot_id)
        card_id = None
        if player and player.is_alive:
            atk = next((c for c in player.hand_cards
                        if c.kind == BasicCardKind.ATTACK), None)
            if atk is None and player.hero.name == "关羽":
                atk = next((c for c in player.hand_cards
                            if c.suit.color == "red"
                            and c.kind != BasicCardKind.PEACH), None)
            if atk is not None and (player.hp <= 2 or random.random() < 0.8):
                card_id = atk.card_id
        self.engine.respond_duel(bot_id, card_id)

    def _bot_respond_fanjian(self, bot_id):
        self.engine.respond_fanjian(bot_id, random.choice(["黑桃", "红桃", "梅花", "方块"]))

    def _bot_respond_guanxing(self, bot_id):
        cards = (self.engine.pending_action or {}).get("cards") or []
        value = {"大台北": 3, "肘": 2, "闪": 2, "无懈可击": 2, "底盘": 2, "垫脚": 1}
        order = sorted(cards, key=lambda c: -value.get(c.name, 0))
        self.engine.respond_guanxing(bot_id, [c.card_id for c in order[:2]],
                                     [c.card_id for c in order[2:]])

    def _bot_respond_pick_card(self, bot_id):
        options = (self.engine.pending_action or {}).get("options") or []
        if not options:
            return
        visible = [o for o in options if not o.get("hidden")]

        def score(opt):
            name = opt.get("name", "")
            if any(w in name for w in ("剑", "刀", "矛", "斧", "弓", "戟", "扇")):
                return 0
            if any(a in name for a in ("甲", "盾", "阵", "狮子")):
                return 1
            if "马" in name:
                return 2
            return 3
        visible.sort(key=score)
        self.engine.respond_pick_card(bot_id,
                                      visible[0]["card_id"] if visible else options[0]["card_id"])

    def _bot_respond_dodge(self, bot_id):
        player = self.engine.players.get(bot_id)
        if not player or not player.is_alive:
            self.engine.respond_dodge(bot_id, None)
            return
        for card in list(player.hand_cards):
            if card.kind.value == "闪":
                self.engine.respond_dodge(bot_id, card.card_id)
                return
            if player.hero.name == "赵云" and card.kind.value == "肘":
                self.engine.respond_dodge(bot_id, card.card_id)
                return
        self.engine.respond_dodge(bot_id, None)

    def _bot_respond_borrow_sword(self, bot_id):
        player = self.engine.players.get(bot_id)
        if not player or not player.is_alive:
            self.engine.respond_borrow_sword(bot_id, None)
            return
        for card in list(player.hand_cards):
            if card.kind.value == "肘":
                self.engine.respond_borrow_sword(bot_id, card.card_id)
                return
        self.engine.respond_borrow_sword(bot_id, None)

    def _bot_respond_weapon_choice(self, bot_id):
        pa = self.engine.pending_action
        player = self.engine.players.get(bot_id)
        accept = bool(player and player.is_alive)
        if accept and pa.get("weapon") == "贯石斧":
            target = self.engine.players.get(pa.get("target", ""))
            accept = len(player.hand_cards) >= 3 or (target and target.hp <= 1)
        self.engine.respond_weapon_choice(bot_id, accept)

    def _handle_bot_turns(self):
        for i in range(30):
            if self.engine.phase != GamePhase.PLAYING:
                break
            if self.engine._blocking_pending():
                break
            current = self.engine.current_player
            if not current or not current.player_id.startswith("bot_"):
                break
            if not current.is_alive:
                self.engine.pending_action = None
                self.engine.end_turn(current.player_id)
                continue
            self._bot_act(current.player_id)
            # 每5次迭代让出控制权，防止UI卡顿
            if i % 5 == 4:
                self.root.update_idletasks()

    def _settle(self):
        """推进所有机器人响应与机器人回合，直到轮到真人。"""
        self._auto_respond_bot_dodge()
        self._handle_bot_turns()
        self._auto_respond_bot_dodge()

    @staticmethod
    def _bot_is_ally(eng, bot_id, pid):
        a = eng.players.get(bot_id)
        b = eng.players.get(pid)
        if not a or not b or not a.role or not b.role:
            return False
        if a.role.value == "反贼":
            return b.role.value == "反贼"
        if a.role.value in ("忠臣", "主公"):
            return b.role.value in ("忠臣", "主公")
        return False

    def _bot_pick_victim(self, bot_id):
        eng = self.engine
        player = eng.players.get(bot_id)
        if not player:
            return None
        alive = [pid for pid in eng._alive_ids() if pid != bot_id]
        if not alive:
            return None
        lord_id = next((pid for pid in eng.seat_order
                        if eng.players[pid].is_alive and eng.players[pid].role
                        and eng.players[pid].role.value == "主公"), None)
        role_val = player.role.value if player.role else ""
        pool = alive
        if role_val == "反贼" and lord_id in alive:
            pool = [lord_id]
        elif role_val in ("忠臣", "主公") and lord_id:
            pool = [pid for pid in alive if pid != lord_id] or alive
        elif role_val == "内奸":
            pool = sorted(alive, key=lambda pid: -eng.players[pid].hp)[:1]
        pool = sorted(pool, key=lambda pid: eng.players[pid].hp)
        return pool[0] if pool else None

    def _bot_stratagem_play(self, bot_id, player):
        """返回 (card, targets) 或 None：机器人锦囊使用优先级。"""
        eng = self.engine
        others = [pid for pid in eng._alive_ids() if pid != bot_id]
        if not others:
            return None

        def find(kind):
            return next((c for c in player.hand_cards if c.kind == kind), None)

        card = find(StratagemKind.DRAW2)
        if card:
            return card, []

        card = find(StratagemKind.PEACH_GARDEN)
        if card:
            hurt = [pid for pid in eng._alive_ids()
                    if eng.players[pid].hp < eng.players[pid].max_hp]
            allies = [pid for pid in hurt
                      if pid == bot_id or self._bot_is_ally(eng, bot_id, pid)]
            if len(allies) > len(hurt) - len(allies):
                return card, []

        if len(others) >= 2:
            for kind in (StratagemKind.BARBARIAN, StratagemKind.ARCHERY):
                card = find(kind)
                if card:
                    return card, []

        victim = self._bot_pick_victim(bot_id)
        if not victim:
            return None
        target = eng.players.get(victim)
        if not target or not target.is_alive:
            return None

        card = find(StratagemKind.DUEL)
        if card and target.hand_cards:
            return card, [victim]

        card = find(StratagemKind.BORROW_SWORD)
        if card:
            holder = None
            for pid in others:
                p = eng.players.get(pid)
                if not p or not p.is_alive or not p.equipment.weapon or pid == victim:
                    continue
                if p.distance_to(target, eng.seat_order, eng.players) <= p.effective_attack_range():
                    holder = pid
                    break
            if holder:
                return card, [holder, victim]

        if not (target.hand_cards or target.equipment.all_cards()):
            return None

        card = find(StratagemKind.DISCARD)
        if card:
            return card, [victim]

        card = find(StratagemKind.STEAL)
        if card and player.distance_to(target, eng.seat_order, eng.players) <= 1:
            return card, [victim]

        return None

    def _bot_attack_target(self, bot_id, player, atk_card):
        eng = self.engine
        is_fire = player.equipment.has_weapon("朱雀羽扇")
        ignore_armor = player.equipment.has_weapon("青釭剑")
        candidates = []
        for pid in eng.seat_order:
            t = eng.players.get(pid)
            if not t or not t.is_alive or pid == bot_id:
                continue
            if t.hero.name == "诸葛亮" and not t.hand_cards:
                continue
            if eng._armor_blocks_attack(t, atk_card, ignore_armor, is_fire):
                continue
            if player.distance_to(t, eng.seat_order, eng.players) > player.effective_attack_range():
                continue
            candidates.append(pid)
        if not candidates:
            return None
        preferred = self._bot_pick_victim(bot_id)
        if preferred in candidates:
            return preferred
        candidates.sort(key=lambda pid: eng.players[pid].hp)
        return candidates[0]

    def _bot_act(self, bot_id):
        player = self.engine.players.get(bot_id)
        if not player or not player.is_alive:
            self.engine.pending_action = None
            self.engine.end_turn(bot_id)
            return

        phase = self.engine.turn_phase
        if phase == TurnPhase.PLAY:
            for card in list(player.hand_cards):
                if card.card_type == CardType.EQUIPMENT:
                    self.engine.play_card(bot_id, card.card_id, [])

            while player.hp < player.max_hp:
                peach = next((c for c in player.hand_cards
                              if c.kind == BasicCardKind.PEACH), None)
                if not peach:
                    break
                self.engine.play_card(bot_id, peach.card_id, [])

            for _ in range(4):
                if self.engine._blocking_pending() or not player.is_alive:
                    return
                pick = self._bot_stratagem_play(bot_id, player)
                if not pick:
                    break
                card, targets = pick
                result = self.engine.play_card(bot_id, card.card_id, targets)
                if not result.get("success"):
                    break
                self._auto_respond_bot_dodge()
                if self.engine._blocking_pending() or not player.is_alive:
                    return

            for _ in range(5):
                atk = next((c for c in player.hand_cards
                            if c.kind == BasicCardKind.ATTACK), None)
                if not atk:
                    break
                target = self._bot_attack_target(bot_id, player, atk)
                if not target:
                    break
                result = self.engine.play_card(bot_id, atk.card_id, [target])
                if not result.get("success"):
                    break
                self._auto_respond_bot_dodge()
                if self.engine._blocking_pending() or not player.is_alive:
                    return
                if player.attack_used >= 1:
                    break

            if self.engine._blocking_pending():
                return

            hand = list(player.hand_cards)
            limit = player.hand_limit()
            if len(hand) > limit:
                self.engine.discard_to_limit(bot_id, [c.card_id for c in hand[limit:]])
            self.engine.end_turn(bot_id)
        elif phase == TurnPhase.DISCARD:
            hand = list(player.hand_cards)
            limit = player.hand_limit()
            if len(hand) > limit:
                to_discard = [c.card_id for c in hand[limit:]]
                self.engine.discard_to_limit(bot_id, to_discard)
            self.engine.end_turn(bot_id)
        else:
            self.engine.pending_action = None
            self.engine.end_turn(bot_id)


class GameClient:
    def __init__(self):
        self.root = tk.Tk()
        self.root.title("山鸡杀")
        self.root.geometry("1280x800")
        self.root.configure(bg="#1a1a2e")
        self.root.protocol("WM_DELETE_WINDOW", self._on_close)

        self.ws = None
        self.loop = None
        self.player_id = None
        self.is_host = False
        self.host_id = None
        self.is_ready = False
        # 观战席：牌局已经开始才进来的人，有连接但没椅子
        self.spectating = False
        self.game_state = None
        self.my_state = None
        self.selected_cards = set()
        self.selected_target = None
        self.connected = False
        self.server_uri = None
        self.player_name = "玩家"
        self.current_room_name = ""
        self.room_announcement = ""
        self._busy = False
        self._loading_overlay = None
        self._loading_after_id = None
        self.room_token = None
        # 服务器发给本座位的三张武将牌面（选将三选一，见 _apply_hero_offers）
        self._ol_offers: list[str] = []
        # 这一局还能重抽几次，服务器在牌面报文里带回来
        self._ol_rerolls = HERO_REROLLS_MAX
        # 房间里各座位已选的武将：服务器只广播，不在 game_state 里带
        self._lobby_heroes: dict[str, str] = {}
        # 房间列表每一行对位的座位号，踢人时按选中的那一行找人
        self._lobby_rows: list[str] = []
        # 这一间房的出牌时限（秒），房主可随时改；0 表示还没听服务器说过
        self.prompt_seconds = 0
        self._intentional_close = False
        self._reconnect_tries = 0
        self._reconnecting = False
        self._offline_players = set()

        self.single_player = None
        self._prev_hp = {}
        self._prev_alive = {}
        self._pulse_after_id = None
        self._flash_widgets = []
        self.sound = sfx.SoundPlayer()
        self.sound.volumes.update(load_sound_volumes())
        threading.Thread(target=self.sound.warm, daemon=True).start()
        self._card_photo_cache = {}
        self._card_photos = []
        self._table_photo = None
        self._banner_after = None
        self._last_turn_pid = None
        self._last_log_len = 0
        self._victory_shown = False

        self.CARD_NEEDS_TARGET = {
            "肘": 1, "垫脚": 1, "小测": 1, "融侨楼废墟": 1, "借刀杀人": 2,
        }
        self.CARD_NO_TARGET = {
            "大台北", "闪", "跑操", "月考", "底盘", "桃园结义", "无懈可击",
        }

        self.style = {
            "bg": "#1a1a2e",
            "card_bg": "#2d2d44",
            "card_selected": "#4a4a6a",
            "text": "#e0e0e0",
            "accent": "#e94560",
            "accent2": "#0f3460",
            "gold": "#f0c040",
            "green": "#4caf50",
            "red": "#f44336",
            "blue": "#2196f3",
            "shu": "#4caf50",
            "wei": "#2196f3",
            "wu": "#f44336",
            "qun": "#9e9e9e",
        }

        self.container = tk.Frame(self.root, bg=self.style["bg"])
        self.container.pack(fill=tk.BOTH, expand=True)

        self._show_main_menu()

    def _ui(self, name):
        """取界面控件。切换页面会销毁上一批控件，光 hasattr 挡不住死窗体——
        往已销毁的 Text/Listbox 上写东西抛的是 TclError，会把整条消息处理打断。
        还活着才给，否则 None。"""
        widget = getattr(self, name, None)
        if widget is None:
            return None
        try:
            return widget if widget.winfo_exists() else None
        except tk.TclError:
            return None

    def _switch_page(self, name):
        self._hide_loading()
        for w in self.container.winfo_children():
            w.destroy()
        page = tk.Frame(self.container, bg=self.style["bg"])
        page.pack(fill=tk.BOTH, expand=True)
        return page

    def _show_loading(self, text="加载中"):
        self._hide_loading()
        self._busy = True
        overlay = tk.Frame(self.container, bg="#000000")
        overlay.place(relx=0, rely=0, relwidth=1, relheight=1)
        self._loading_overlay = overlay

        inner = tk.Frame(overlay, bg="#0d0d1a")
        inner.place(relx=0.5, rely=0.5, anchor=tk.CENTER, width=360, height=160)

        tk.Label(inner, text=text, font=("Microsoft YaHei", 18, "bold"),
                 fg=self.style["gold"], bg="#0d0d1a").pack(pady=(30, 10))

        self._loading_dots_label = tk.Label(inner, text="● ● ●",
                                             font=("Microsoft YaHei", 16),
                                             fg=self.style["accent"], bg="#0d0d1a")
        self._loading_dots_label.pack(pady=5)
        self._loading_dots_state = 0
        self._loading_text = text
        self._animate_loading_dots()

    def _animate_loading_dots(self):
        if not self._loading_overlay or not self._loading_overlay.winfo_exists():
            return
        patterns = ["● ● ●", "○ ● ●", "● ○ ●", "● ● ○"]
        self._loading_dots_state = (self._loading_dots_state + 1) % len(patterns)
        if hasattr(self, '_loading_dots_label') and self._loading_dots_label.winfo_exists():
            self._loading_dots_label.configure(text=patterns[self._loading_dots_state])
        self._loading_after_id = self.root.after(400, self._animate_loading_dots)

    def _hide_loading(self):
        if self._loading_after_id:
            self.root.after_cancel(self._loading_after_id)
            self._loading_after_id = None
        if self._loading_overlay and self._loading_overlay.winfo_exists():
            self._loading_overlay.destroy()
        self._loading_overlay = None
        self._busy = False

    def _debounce_action(self):
        self._busy = True
        self.root.after(400, lambda: setattr(self, '_busy', False))

    def _animate_card_hover(self, widget, entering):
        try:
            if not widget.winfo_exists():
                return
            if entering:
                widget.configure(relief=tk.RAISED, bd=3,
                                 bg=self.style["card_selected"] if widget.cget("bg") != self.style["card_selected"] else widget.cget("bg"))
                widget._orig_y = widget.winfo_y()
                widget.place(y=widget._orig_y - 8)
            else:
                widget.configure(relief=tk.RAISED, bd=2 if widget.cget("bg") == self.style["card_selected"] else 1)
                if hasattr(widget, '_orig_y'):
                    widget.place(y=widget._orig_y)
        except tk.TclError:
            pass

    def _flash_damage(self, widget):
        if not widget or not widget.winfo_exists():
            return
        self.sound.play("hit")
        original_bg = self.style["card_bg"]
        colors = ["#ff0000", "#cc0000", "#990000", "#cc0000", original_bg]
        self._do_flash(widget, colors, 0, original_bg)

    def _flash_heal(self, widget):
        if not widget or not widget.winfo_exists():
            return
        self.sound.play("heal")
        original_bg = self.style["card_bg"]
        colors = ["#00cc00", "#009900", "#006600", "#009900", original_bg]
        self._do_flash(widget, colors, 0, original_bg)

    def _flash_target(self, widget):
        if not widget or not widget.winfo_exists():
            return
        original_bg = self.style["card_bg"]
        colors = ["#ff9800", "#ffb74d", "#ff9800", "#f57c00", original_bg]
        self._do_flash(widget, colors, 0, original_bg)

    def _show_damage_number(self, player_id, amount, is_heal=False):
        """显示伤害/治疗飘字动画"""
        if not hasattr(self, '_player_frames') or player_id not in self._player_frames:
            return
        frame = self._player_frames[player_id]
        if not frame.winfo_exists():
            return

        x = frame.winfo_rootx() - self.root.winfo_rootx() + frame.winfo_width() // 2
        y = frame.winfo_rooty() - self.root.winfo_rooty()

        color = "#00ff00" if is_heal else "#ff0000"
        text = f"+{amount}" if is_heal else f"-{amount}"

        label = tk.Label(self.root, text=text, font=("Microsoft YaHei", 24, "bold"),
                        fg=color, bg=self.style["bg"])
        label.place(x=x, y=y)

        def animate(step):
            if step > 20 or not label.winfo_exists():
                label.destroy()
                return
            offset = step * 3
            alpha = 1.0 - (step / 20.0)
            label.place(x=x, y=y - offset)
            try:
                label.configure(fg=color)
            except:
                pass
            label.after(50, lambda: animate(step + 1))

        animate(0)

    def _shake_widget(self, widget, intensity=5, duration=300):
        """震动动画"""
        if not widget or not widget.winfo_exists():
            return

        original_x = widget.winfo_x()
        original_y = widget.winfo_y()
        start_time = widget.winfo_id()  # 用 id 作为时间标记

        def shake(step):
            if not widget.winfo_exists():
                return
            elapsed = step * 30
            if elapsed > duration:
                widget.place(x=original_x, y=original_y)
                return

            import random
            offset_x = random.randint(-intensity, intensity)
            offset_y = random.randint(-intensity, intensity)
            widget.place(x=original_x + offset_x, y=original_y + offset_y)
            widget.after(30, lambda: shake(step + 1))

        shake(0)

    def _card_fly_animation(self, from_widget, to_widget, card_name="", duration=600):
        """卡牌飞行轨迹动画"""
        if not from_widget or not to_widget:
            return
        if not from_widget.winfo_exists() or not to_widget.winfo_exists():
            return

        from_x = from_widget.winfo_rootx() - self.root.winfo_rootx() + from_widget.winfo_width() // 2
        from_y = from_widget.winfo_rooty() - self.root.winfo_rooty() + from_widget.winfo_height() // 2
        to_x = to_widget.winfo_rootx() - self.root.winfo_rootx() + to_widget.winfo_width() // 2
        to_y = to_widget.winfo_rooty() - self.root.winfo_rooty() + to_widget.winfo_height() // 2

        card_label = tk.Label(self.root, text=card_name or "牌",
                             font=("Microsoft YaHei", 16, "bold"),
                             fg="#ffd700", bg="#2d2d2d",
                             relief=tk.RAISED, bd=2)
        card_label.place(x=from_x, y=from_y)

        steps = 20
        step_duration = duration // steps

        def animate(step):
            if step > steps or not card_label.winfo_exists():
                card_label.destroy()
                return

            progress = step / steps
            current_x = int(from_x + (to_x - from_x) * progress)
            current_y = int(from_y + (to_y - from_y) * progress)

            scale = 1.0 - (progress * 0.3)
            card_label.place(x=current_x, y=current_y)

            card_label.after(step_duration, lambda: animate(step + 1))

        animate(0)

    def _show_skill_effect(self, effect_name, color="#ffd700"):
        """显示技能特效文字"""
        self.sound.play("skill")
        label = tk.Label(self.root, text=effect_name,
                        font=("Microsoft YaHei", 32, "bold"),
                        fg=color, bg=self.style["bg"])
        label.place(relx=0.5, rely=0.4, anchor=tk.CENTER)

        def animate(step):
            if step > 30 or not label.winfo_exists():
                label.destroy()
                return
            scale = 1.0 + (step * 0.05)
            alpha = max(0, 1.0 - (step / 30.0))
            label.configure(font=("Microsoft YaHei", int(32 * scale), "bold"))
            label.after(50, lambda: animate(step + 1))

        animate(0)

    def _do_flash(self, widget, colors, idx, final_bg):
        if idx >= len(colors) or not widget.winfo_exists():
            return
        try:
            for child in widget.winfo_children():
                try:
                    child.configure(bg=colors[idx])
                except tk.TclError:
                    pass
            widget.after(100, lambda: self._do_flash(widget, colors, idx + 1, final_bg))
        except tk.TclError:
            pass

    def _start_turn_pulse(self):
        self._stop_turn_pulse()
        self._pulse_on = True
        self._pulse_step()

    def _stop_turn_pulse(self):
        if self._pulse_after_id:
            self.root.after_cancel(self._pulse_after_id)
            self._pulse_after_id = None

    def _pulse_step(self):
        if not hasattr(self, '_pulse_widgets'):
            return
        self._pulse_on = not self._pulse_on
        color = self.style["gold"] if self._pulse_on else self.style["accent2"]
        for w in self._pulse_widgets:
            try:
                if w.winfo_exists():
                    w.configure(bg=color)
            except tk.TclError:
                pass
        self._pulse_after_id = self.root.after(600, self._pulse_step)

    def _animate_button_hover(self, btn, entering):
        try:
            if not btn.winfo_exists():
                return
            if entering:
                btn._orig_bg = btn.cget("bg")
                btn.configure(bg="#ffd700", fg="#000000")
            else:
                if hasattr(btn, '_orig_bg'):
                    btn.configure(bg=btn._orig_bg, fg="#ffffff")
        except tk.TclError:
            pass

    def _bind_hover_animation(self, widget):
        widget.bind("<Enter>", lambda e: self._animate_button_hover(widget, True))
        widget.bind("<Leave>", lambda e: self._animate_button_hover(widget, False))

    def _show_main_menu(self):
        self._hide_loading()
        for w in self.container.winfo_children():
            w.destroy()

        # Create canvas first
        geo = self.root.geometry().split('+')[0].split('x')
        cw, ch = int(geo[0]), int(geo[1])
        self._menu_canvas = tk.Canvas(self.container, width=cw, height=ch, highlightthickness=0)
        self._menu_canvas.pack(fill=tk.BOTH, expand=True)

        # Dark semi-transparent panel for title (left side, upper area)
        title_panel = tk.Frame(self._menu_canvas, bg='#1a1a1a', width=340, height=140,
                              highlightthickness=0)
        title_panel.place(x=20, y=20)
        title_panel.pack_propagate(False)

        self._title_label = tk.Label(title_panel, text="山 鸡 杀",
                                     font=("Microsoft YaHei", 40, "bold"),
                                     fg="#ffd700", bg="#1a1a1a")
        self._title_label.pack(expand=True)

        self._title_pulse_colors = ["#ffd700", "#ffed4e", "#fff0a0", "#ffed4e"]
        self._title_pulse_idx = 0
        self._animate_title()

        # Dark semi-transparent panel for buttons (left side, lower area)
        btn_panel = tk.Frame(self._menu_canvas, bg='#1a1a1a', width=340, height=220,
                            highlightthickness=0)
        btn_panel.place(x=20, y=180)
        btn_panel.pack_propagate(False)

        btn_style = {
            "font": ("Microsoft YaHei", 18, "bold"),
            "relief": tk.FLAT, "padx": 20, "pady": 12, "cursor": "hand2",
        }

        btn1 = tk.Button(btn_panel, text="单人模式", bg="#2d5a2d", fg="#ffffff",
                  command=self._show_single_player_setup, **btn_style)
        btn1.pack(fill=tk.X, padx=20, pady=15)
        self._bind_hover_animation(btn1)

        btn2 = tk.Button(btn_panel, text="联机模式", bg="#1a3a5a", fg="#ffffff",
                  command=self._show_online_menu, **btn_style)
        btn2.pack(fill=tk.X, padx=20, pady=15)
        self._bind_hover_animation(btn2)

        # Delay background image loading until window is rendered
        self.root.after(100, self._load_menu_background)

    def _load_menu_background(self):
        """Load background image after window is rendered"""
        if not hasattr(self, '_menu_canvas') or not self._menu_canvas.winfo_exists():
            return

        self._bg_photo = None
        base_dir = _get_base_dir()
        bg_paths = [
            os.path.join(base_dir, 'menu_bg.jpg'),
            os.path.join(os.getcwd(), 'menu_bg.jpg'),
            'menu_bg.jpg',
        ]

        for bg_path in bg_paths:
            try:
                if os.path.exists(bg_path):
                    bg_image = Image.open(bg_path)
                    geo = self.root.geometry().split('+')[0].split('x')
                    w, h = int(geo[0]), int(geo[1])
                    bg_image = bg_image.resize((w, h), Image.LANCZOS)
                    self._bg_photo = ImageTk.PhotoImage(bg_image)

                    # Move canvas to back and add image
                    img_id = self._menu_canvas.create_image(0, 0, anchor=tk.NW, image=self._bg_photo)
                    self._menu_canvas.tag_lower(img_id)
                    print(f"背景图片加载成功: {bg_path}")
                    return
            except Exception as e:
                print(f"图片加载失败 ({bg_path}): {e}")
                continue

        print("警告: 背景图片未加载")

    def _animate_title(self):
        if not hasattr(self, '_title_label') or not self._title_label.winfo_exists():
            return
        self._title_pulse_idx = (self._title_pulse_idx + 1) % len(self._title_pulse_colors)
        color = self._title_pulse_colors[self._title_pulse_idx]
        try:
            self._title_label.configure(fg=color)
        except tk.TclError:
            return
        self.root.after(800, self._animate_title)

    def _show_single_player_setup(self):
        page = self._switch_page("sp_setup")

        tk.Label(page, text="单人模式", font=("Microsoft YaHei", 28, "bold"),
                 fg=self.style["gold"], bg=self.style["bg"]).pack(pady=(40, 30))

        form = tk.Frame(page, bg=self.style["bg"])
        form.pack(pady=10)

        tk.Label(form, text="昵称:", font=("Microsoft YaHei", 13),
                 fg=self.style["text"], bg=self.style["bg"]).grid(row=0, column=0, padx=15, pady=12, sticky=tk.E)
        self.sp_name_entry = tk.Entry(form, font=("Microsoft YaHei", 14), width=18,
                                      bg=self.style["card_bg"], fg=self.style["text"],
                                      insertbackground=self.style["text"], relief=tk.FLAT)
        self.sp_name_entry.grid(row=0, column=1, padx=10, pady=12)
        self.sp_name_entry.insert(0, "玩家")

        tk.Label(form, text="武将:", font=("Microsoft YaHei", 13),
                 fg=self.style["text"], bg=self.style["bg"]).grid(row=1, column=0, padx=15, pady=12, sticky=tk.E)

        hero_frame = tk.Frame(form, bg=self.style["bg"])
        hero_frame.grid(row=1, column=1, padx=10, pady=12)

        self.sp_hero_var = tk.StringVar()
        hero_names = list(HEROES.keys())
        hero_display = [f"{n} ({HEROES[n].kingdom})" for n in hero_names]
        self.sp_hero_combo = ttk.Combobox(hero_frame, textvariable=self.sp_hero_var,
                                          values=hero_display, state="readonly", width=16,
                                          font=("Microsoft YaHei", 12))
        self.sp_hero_combo.pack()
        if hero_names:
            self.sp_hero_combo.current(0)
        self._sp_hero_names = hero_names

        self.sp_skill_frame = tk.Frame(form, bg=self.style["card_bg"],
                                       highlightbackground=self.style["accent2"],
                                       highlightthickness=1)
        self.sp_skill_frame.grid(row=1, column=2, padx=(20, 10), pady=12, sticky=tk.NW)
        self._update_skill_display()
        self.sp_hero_combo.bind("<<ComboboxSelected>>", lambda e: self._update_skill_display())

        tk.Label(form, text="人机数量:", font=("Microsoft YaHei", 13),
                 fg=self.style["text"], bg=self.style["bg"]).grid(row=2, column=0, padx=15, pady=12, sticky=tk.E)
        bot_frame = tk.Frame(form, bg=self.style["bg"])
        bot_frame.grid(row=2, column=1, padx=10, pady=12)

        self.sp_bot_var = tk.IntVar(value=3)
        for i in range(1, 8):
            tk.Radiobutton(bot_frame, text=str(i), variable=self.sp_bot_var, value=i,
                           font=("Microsoft YaHei", 12), bg=self.style["bg"],
                           fg=self.style["text"], selectcolor=self.style["card_bg"],
                           activebackground=self.style["bg"]).pack(side=tk.LEFT, padx=5)

        start_btn = tk.Button(page, text="开始游戏", font=("Microsoft YaHei", 16, "bold"),
                  bg=self.style["green"], fg="white", relief=tk.FLAT,
                  padx=40, pady=12, cursor="hand2",
                  command=self._start_single_player)
        start_btn.pack(pady=30)
        self._bind_hover_animation(start_btn)

        back_btn = tk.Button(page, text="返回", font=("Microsoft YaHei", 12),
                  bg="#555", fg="white", relief=tk.FLAT,
                  padx=20, pady=8, cursor="hand2",
                  command=self._show_main_menu)
        back_btn.pack(pady=5)
        self._bind_hover_animation(back_btn)

    def _update_skill_display(self):
        if not hasattr(self, 'sp_skill_frame') or not self.sp_skill_frame.winfo_exists():
            return
        for w in self.sp_skill_frame.winfo_children():
            w.destroy()

        idx = self.sp_hero_combo.current()
        if idx < 0:
            idx = 0
        if idx >= len(self._sp_hero_names):
            return

        hero_name = self._sp_hero_names[idx]
        hero = HEROES[hero_name]

        kingdom_colors = {"蜀": self.style["shu"], "魏": self.style["wei"],
                          "吴": self.style["wu"], "群": self.style["qun"]}
        kcolor = kingdom_colors.get(hero.kingdom, self.style["text"])

        header = tk.Frame(self.sp_skill_frame, bg=self.style["card_bg"])
        header.pack(fill=tk.X, padx=10, pady=(8, 4))
        tk.Label(header, text=hero.name, font=("Microsoft YaHei", 14, "bold"),
                 fg=self.style["gold"], bg=self.style["card_bg"]).pack(side=tk.LEFT)
        tk.Label(header, text=f"  {hero.kingdom}", font=("Microsoft YaHei", 11),
                 fg=kcolor, bg=self.style["card_bg"]).pack(side=tk.LEFT, padx=(5, 0))
        tk.Label(header, text=f"  ♥ {hero.hp}/{hero.max_hp}", font=("Microsoft YaHei", 11),
                 fg=self.style["red"], bg=self.style["card_bg"]).pack(side=tk.LEFT, padx=(5, 0))

        gender_text = "♂" if hero.gender == "男" else "♀"
        tk.Label(header, text=f"  {gender_text}", font=("Microsoft YaHei", 11),
                 fg=self.style["blue"], bg=self.style["card_bg"]).pack(side=tk.LEFT, padx=(5, 0))

        sep = tk.Frame(self.sp_skill_frame, height=1, bg=self.style["accent2"])
        sep.pack(fill=tk.X, padx=8, pady=4)

        for skill in hero.skills:
            sf = tk.Frame(self.sp_skill_frame, bg=self.style["card_bg"])
            sf.pack(fill=tk.X, padx=10, pady=3)
            tk.Label(sf, text=f"【{skill.name}】", font=("Microsoft YaHei", 11, "bold"),
                     fg=self.style["accent"], bg=self.style["card_bg"],
                     anchor=tk.NW).pack(side=tk.LEFT, padx=(0, 6))
            desc_label = tk.Label(sf, text=skill.description, font=("Microsoft YaHei", 10),
                                  fg=self.style["text"], bg=self.style["card_bg"],
                                  anchor=tk.NW, justify=tk.LEFT, wraplength=260)
            desc_label.pack(side=tk.LEFT, fill=tk.X, expand=True)

        if not hero.skills:
            tk.Label(self.sp_skill_frame, text="(无技能)", font=("Microsoft YaHei", 10),
                     fg="#888", bg=self.style["card_bg"]).pack(padx=10, pady=5)

        tk.Frame(self.sp_skill_frame, height=6, bg=self.style["card_bg"]).pack()

    def _start_single_player(self):
        if self._busy:
            return
        self._show_loading("正在开局")
        self.root.update_idletasks()

        name = self.sp_name_entry.get().strip()
        if not name:
            name = "玩家"
        idx = self.sp_hero_combo.current()
        if idx < 0:
            idx = 0
        hero_name = self._sp_hero_names[idx]
        bot_count = self.sp_bot_var.get()

        self.player_name = name
        self.player_id = "local_player"
        self.single_player = SinglePlayerGame(self, name, hero_name, bot_count)

        self._show_game_ui(online=False)
        self._hide_loading()

    def _show_online_menu(self):
        page = self._switch_page("online")

        tk.Label(page, text="联机模式", font=("Microsoft YaHei", 28, "bold"),
                 fg=self.style["gold"], bg=self.style["bg"]).pack(pady=(40, 30))

        form = tk.Frame(page, bg=self.style["bg"])
        form.pack(pady=10)

        tk.Label(form, text="昵称:", font=("Microsoft YaHei", 13),
                 fg=self.style["text"], bg=self.style["bg"]).grid(row=0, column=0, padx=15, pady=12, sticky=tk.E)
        self.ol_name_entry = tk.Entry(form, font=("Microsoft YaHei", 14), width=18,
                                      bg=self.style["card_bg"], fg=self.style["text"],
                                      insertbackground=self.style["text"], relief=tk.FLAT)
        self.ol_name_entry.grid(row=0, column=1, padx=10, pady=12)
        self.ol_name_entry.insert(0, "玩家")

        tk.Label(form, text="服务器:", font=("Microsoft YaHei", 13),
                 fg=self.style["text"], bg=self.style["bg"]).grid(row=1, column=0, padx=15, pady=12, sticky=tk.E)
        self.ol_server_entry = tk.Entry(form, font=("Microsoft YaHei", 14), width=18,
                                        bg=self.style["card_bg"], fg=self.style["text"],
                                        insertbackground=self.style["text"], relief=tk.FLAT)
        self.ol_server_entry.grid(row=1, column=1, padx=10, pady=12)
        self.ol_server_entry.insert(0, "localhost:8765")

        tk.Label(form, text="房间名:", font=("Microsoft YaHei", 13),
                 fg=self.style["text"], bg=self.style["bg"]).grid(row=2, column=0, padx=15, pady=12, sticky=tk.E)
        self.ol_room_entry = tk.Entry(form, font=("Microsoft YaHei", 14), width=18,
                                      bg=self.style["card_bg"], fg=self.style["text"],
                                      insertbackground=self.style["text"], relief=tk.FLAT)
        self.ol_room_entry.grid(row=2, column=1, padx=10, pady=12)

        btn_frame = tk.Frame(page, bg=self.style["bg"])
        btn_frame.pack(pady=20)

        create_btn = tk.Button(btn_frame, text="创建房间", font=("Microsoft YaHei", 14, "bold"),
                  bg=self.style["accent"], fg="white", relief=tk.FLAT,
                  padx=30, pady=10, cursor="hand2",
                  command=self._create_room)
        create_btn.pack(pady=8)
        self._bind_hover_animation(create_btn)

        join_btn = tk.Button(btn_frame, text="加入房间", font=("Microsoft YaHei", 14, "bold"),
                  bg=self.style["accent2"], fg="white", relief=tk.FLAT,
                  padx=30, pady=10, cursor="hand2",
                  command=self._join_room)
        join_btn.pack(pady=8)
        self._bind_hover_animation(join_btn)

        back_btn = tk.Button(page, text="返回", font=("Microsoft YaHei", 12),
                  bg="#555", fg="white", relief=tk.FLAT,
                  padx=20, pady=8, cursor="hand2",
                  command=self._show_main_menu)
        back_btn.pack(pady=10)
        self._bind_hover_animation(back_btn)

        if hasattr(self, '_cmd_server_addr'):
            self.ol_server_entry.delete(0, tk.END)
            self.ol_server_entry.insert(0, self._cmd_server_addr)

    def _create_room(self):
        name = self.ol_name_entry.get().strip()
        server = self.ol_server_entry.get().strip()
        room_name = self.ol_room_entry.get().strip()
        if not name:
            messagebox.showwarning("提示", "请输入昵称")
            return
        if not server:
            messagebox.showwarning("提示", "请输入服务器地址")
            return
        if not room_name:
            messagebox.showwarning("提示", "请输入房间名")
            return
        self.player_name = name
        self._connect_and_send({
            "type": "create_room",
            "name": room_name,
            "player_name": name,
        }, server)

    def _join_room(self):
        name = self.ol_name_entry.get().strip()
        server = self.ol_server_entry.get().strip()
        room_name = self.ol_room_entry.get().strip()
        if not name:
            messagebox.showwarning("提示", "请输入昵称")
            return
        if not server:
            messagebox.showwarning("提示", "请输入服务器地址")
            return
        if not room_name:
            messagebox.showwarning("提示", "请输入房间名")
            return
        self.player_name = name
        self._connect_and_send({
            "type": "join_room",
            "room_name": room_name,
            "player_name": name,
        }, server)

    def _connect_and_send(self, first_msg, server):
        if self._busy:
            return
        self._intentional_close = False
        self._reconnect_tries = 0
        self._reconnecting = False
        self._show_loading("正在连接服务器")
        self.root.update_idletasks()

        def run_loop():
            self.loop = asyncio.new_event_loop()
            asyncio.set_event_loop(self.loop)
            self.loop.run_until_complete(self._ws_connect(first_msg, server))

        t = threading.Thread(target=run_loop, daemon=True)
        t.start()
        self.root.after(200, lambda: self._wait_for_room())

    async def _ws_connect(self, first_msg, server):
        try:
            uri = f"ws://{server}"
            self.server_uri = uri
            self.ws = await websockets.connect(uri)
            await self.ws.send(json.dumps(first_msg))
            self.connected = True
            recv_task = asyncio.create_task(self._receive_loop())
            await recv_task
        except Exception as e:
            print(f"连接错误: {e}")
            self.connected = False
            self.root.after(0, lambda: (self._hide_loading(), messagebox.showerror("错误", f"连接失败: {e}")))

    async def _receive_loop(self):
        try:
            async for raw in self.ws:
                message = json.loads(raw)
                self.root.after(0, lambda m=message: self._handle_online_message(m))
        except websockets.exceptions.ConnectionClosed:
            self.root.after(0, self._on_disconnect)

    def _wait_for_room(self):
        if self.connected:
            return
        if self.ws is None and not self._busy:
            self._hide_loading()
            return
        self.root.after(500, lambda: self._wait_for_room())

    def _handle_online_message(self, msg):
        try:
            self._dispatch_message(msg)
        except Exception as e:
            print(f"消息处理错误: {e}")

    def _dispatch_message(self, msg):
        msg_type = msg.get("type", "")

        if msg_type == "room_created":
            self.player_id = msg["player_id"]
            self.is_host = True
            self.host_id = msg.get("host_id", self.player_id)
            self.current_room_name = msg.get("room_name", "")
            self.room_announcement = msg.get("announcement", "")
            self.room_token = msg.get("token")
            self.prompt_seconds = int(msg.get("prompt_seconds") or self.prompt_seconds)
            self._ol_offers = msg.get("hero_choices") or []
            self._sync_rerolls(msg)
            self._lobby_heroes.clear()
            self.is_ready = False
            self._hide_loading()
            self._show_lobby()

        elif msg_type == "room_joined":
            self.player_id = msg["player_id"]
            self.is_host = msg.get("is_host", False)
            self.host_id = msg.get("host_id")
            self.current_room_name = msg.get("room_name", "")
            self.room_announcement = msg.get("announcement", "")
            self.room_token = msg.get("token")
            self.spectating = bool(msg.get("spectating"))
            self.prompt_seconds = int(msg.get("prompt_seconds") or self.prompt_seconds)
            self._ol_offers = msg.get("hero_choices") or []
            self._sync_rerolls(msg)
            self._lobby_heroes.clear()
            self.is_ready = False
            self._hide_loading()
            if self.spectating:
                ## 这一局已经开桌，服务器给的是观战席：直接上牌桌看明牌，
                ## 不进准备间——那里没有他的椅子。
                self._show_game_ui(online=True)
            else:
                self._show_lobby()

        elif msg_type == "hero_choices":
            ## 回大厅重新开局会再发一轮牌面：旧选择服务器已经作废，座位表跟着清。
            ## 重抽回来的也是这一条，顺带把剩下的次数落到按钮上。
            self._lobby_heroes.pop(self.player_id, None)
            self._sync_rerolls(msg)
            self._apply_hero_offers(msg.get("choices"))

        elif msg_type == "player_joined":
            if msg.get("hero_name"):
                ## 机器人入场就带着它挑好的武将
                self._lobby_heroes[msg["player_id"]] = msg["hero_name"]
            if self.game_state is None:
                self.game_state = {"players": []}
            players = self.game_state.setdefault("players", [])
            if not any(p["player_id"] == msg["player_id"] for p in players):
                players.append({
                    "player_id": msg["player_id"],
                    "name": msg.get("name", ""),
                    "is_ready": msg.get("is_bot", False),
                })
            self.game_state["player_count"] = msg.get("count", len(players))
            if self._ui('lobby_player_list'):
                self._refresh_lobby_players(msg)
            box = self._ui('lobby_chat')
            if box:
                name = msg.get("name", "???")
                is_bot = msg.get("is_bot", False)
                label = "机器人" if is_bot else "玩家"
                box.insert(tk.END, f"[系统] {label} {name} 加入了房间\n")
                box.see(tk.END)
            if msg.get("host"):
                self.host_id = msg["host"]

        elif msg_type == "player_left":
            self._lobby_heroes.pop(msg.get("player_id", ""), None)
            if self.game_state:
                players = self.game_state.get("players", [])
                self.game_state["players"] = [
                    p for p in players if p["player_id"] != msg.get("player_id")
                ]
            if self._ui('lobby_player_list'):
                self._refresh_lobby_players(msg)
            box = self._ui('lobby_chat')
            if box:
                box.insert(tk.END, f"[系统] {msg.get('name', '???')} 离开了房间\n")
                box.see(tk.END)
            if msg.get("host"):
                self.host_id = msg["host"]
                self.is_host = (self.player_id == self.host_id)
                btn = self._ui('start_btn')
                if btn:
                    if self.is_host:
                        btn.configure(state=tk.NORMAL, bg=self.style["green"])
                    else:
                        btn.configure(state=tk.DISABLED, bg="#555")
                self._rebuild_lobby_buttons()

        elif msg_type == "player_ready_changed":
            pid = msg.get("player_id", "")
            is_ready = msg.get("is_ready", False)
            if self.game_state:
                for p in self.game_state.get("players", []):
                    if p["player_id"] == pid:
                        p["is_ready"] = is_ready
                        break
            if hasattr(self, 'lobby_player_list'):
                count = len(self.game_state.get("players", [])) if self.game_state else 0
                self._refresh_lobby_players({"count": count})

        elif msg_type == "hero_selected":
            ## 服务器确认收下本人的选择（牌面外的名字走 error）
            self._lobby_heroes[msg.get("player_id", self.player_id)] = msg.get("hero_name", "")
            if hasattr(self, 'lobby_player_list'):
                count = len(self.game_state.get("players", [])) if self.game_state else 0
                self._refresh_lobby_players({"count": count})

        elif msg_type == "player_hero_changed":
            self._lobby_heroes[msg.get("player_id", "")] = msg.get("hero_name", "")
            if hasattr(self, 'lobby_player_list'):
                self._refresh_lobby_players({"count": len(self.game_state.get("players", [])) if self.game_state else 0})

        elif msg_type == "announcement_updated":
            self.room_announcement = msg.get("text", "")
            if hasattr(self, 'announcement_label'):
                text = self.room_announcement if self.room_announcement else "(无公告)"
                self.announcement_label.configure(text=f"公告: {text}")

        elif msg_type == "kicked":
            self._intentional_close = True
            messagebox.showinfo("提示", msg.get("message", "你被踢出了房间"))
            self._leave_room()

        elif msg_type == "reconnected":
            self.player_id = msg.get("player_id", self.player_id)
            self.current_room_name = msg.get("room_name", self.current_room_name)
            self.host_id = msg.get("host_id", self.host_id)
            self.is_host = msg.get("is_host", False)
            self.room_token = msg.get("token", self.room_token)
            self.prompt_seconds = int(msg.get("prompt_seconds") or self.prompt_seconds)
            self._reconnecting = False
            self._reconnect_tries = 0
            self._busy = False
            ## 断线时可能正好在选将，牌面要跟着补回来；已经在局里就别去动下拉框。
            self._ol_offers = msg.get("hero_choices") or self._ol_offers
            self._sync_rerolls(msg)
            if self.game_state is None:
                self._apply_hero_offers(self._ol_offers)
            self._show_inline_msg("已重新连接到服务器", "#69f0ae")

        elif msg_type == "player_disconnected":
            pid = msg.get("player_id", "")
            name = msg.get("name", "???")
            self._offline_players.add(pid)
            self._offline_players.discard(self.player_id)
            if pid != self.player_id:
                ## 这句是服务器写好的：中途退出改成 AI 代打之后，已经不是
                ## 「保留 60 秒等人回来」了，客户端别再自己编一遍。
                self._show_inline_msg(msg.get("text") or f"{name} 中途退出，座位交给 AI 代打",
                                      "#ffab40")
                if self._ui('players_inner'):
                    self._update_game_display()

        elif msg_type == "player_reconnected":
            pid = msg.get("player_id", "")
            name = msg.get("name", "???")
            self._offline_players.discard(pid)
            if pid != self.player_id:
                self._show_inline_msg(f"{name} 已重新连接", "#69f0ae")
                if self._ui('players_inner'):
                    self._update_game_display()

        elif msg_type == "player_timeout_act":
            name = msg.get("name", "???")
            self._show_inline_msg(f"{name} 长时间未操作，系统已代为出牌", "#ffab40")

        elif msg_type == "prompt_timeout_changed":
            ## 房主改了这间房的出牌时限：桌面那圈倒计时读的就是服务器下发的秒数，
            ## 这里只把准备间的口径跟着换掉，并让日志说清是谁改的（省得大家以为是卡了）。
            self.prompt_seconds = int(msg.get("seconds") or 0)
            pid = msg.get("player_id", "")
            ## 改动是房主按的，但广播会发给全房：谁在屏幕上都要知道数字为什么自己跳了。
            who = "你" if pid == self.player_id else \
                (self._player_name(self.game_state, pid) or "房主")
            self._show_inline_msg("%s把出牌时限改成了 %d 秒" % (who, self.prompt_seconds),
                                  "#ffab40")
            if self._ui('btn_frame'):
                self._rebuild_lobby_buttons()

        elif msg_type == "return_to_lobby":
            if self.spectating:
                ## 观战席不跟着下一局走：这一局看完就该下场。座位在结算时已经清空，
                ## 硬把他留在准备间，只能对着一排按不动的按钮。
                self._leave_room()
                messagebox.showinfo("观战结束", "这一局打完了，已退出观战。")
                return
            self._show_loading("返回大厅")
            self.root.update_idletasks()
            self.game_state = None
            self.my_state = None
            self.is_ready = False
            ## 上一局的武将不作数了；机器人会跟着广播重新报一遍
            self._lobby_heroes.clear()
            self._hide_loading()
            self._show_lobby()

        elif msg_type == "took_over":
            ## 从观战席坐到那把 AI 代打的椅子上：编号、凭证、武将一起换过来。
            self.spectating = False
            self.player_id = msg.get("player_id", self.player_id)
            self.room_token = msg.get("token") or self.room_token
            self.is_host = bool(msg.get("is_host"))
            self.host_id = msg.get("host_id") or self.host_id
            self.prompt_seconds = int(msg.get("prompt_seconds") or self.prompt_seconds)
            self.my_state = None
            self.selected_cards.clear()
            self.selected_target = None
            ## 这个座位刚才是「离线」的，现在坐回来的是本人。
            self._offline_players.discard(self.player_id)
            self._show_game_ui(online=True)
            hero = msg.get("hero_name") or ""
            self._show_inline_msg(("接管成功，你现在是 %s" % hero) if hero
                                  else "接管成功，轮到你时自己出牌", "#69f0ae")

        elif msg_type == "game_started":
            self._show_loading("游戏开始")
            self.root.update_idletasks()
            self._show_game_ui(online=True)
            self._hide_loading()

        elif msg_type == "game_state":
            self._busy = False
            prev_phase = self.game_state.get("phase") if self.game_state else None
            self.game_state = msg["data"]
            if hasattr(self, 'lobby_player_list') and self.lobby_player_list.winfo_exists():
                self._refresh_lobby_players({"count": len(self.game_state.get("players", []))})
            self._update_game_display()
            if self.game_state.get("phase") == "finished" and prev_phase != "finished":
                self._show_victory_overlay(self.game_state)

        elif msg_type == "your_state":
            self.my_state = msg["data"]
            self._update_game_display()

        elif msg_type == "chat":
            line = f"{msg['name']}: {msg['text']}\n"
            box = self._ui('lobby_chat')
            if box:
                box.insert(tk.END, line)
                box.see(tk.END)
            ## 上了牌桌就往桌面聊天栏写。观战席没有逐人包，
            ## 但公屏是跟着全房广播走的，他一样得看得见别人说了什么。
            panel = self._ui('chat_log')
            if panel and (self.my_state or self.spectating):
                panel.insert(tk.END, line)
                panel.see(tk.END)

        elif msg_type == "action_result":
            self._busy = False
            data = msg.get("data", {})
            if data.get("message"):
                if data.get("success"):
                    self._show_inline_msg(data["message"], "#69f0ae")
                    self._fly_played_card()
                else:
                    self._show_inline_msg(data["message"], "#ff5252")
                    self.sound.play("error")
                    self._pending_fly = ""

        elif msg_type == "room_closed":
            reason = msg.get("reason", "房间已关闭")
            self.ws = None
            self.connected = False
            self._reset_connection_state()
            self.current_room_name = None
            self.selected_cards.clear()
            self.selected_target = None
            self._hide_loading()
            messagebox.showinfo("房间关闭", reason)
            self._show_main_menu()

        elif msg_type == "error":
            self._hide_loading()
            messagebox.showwarning("错误", msg.get("message", ""))

    def _refresh_lobby_players(self, msg):
        if not hasattr(self, 'lobby_player_list'):
            return
        self.lobby_player_list.delete(0, tk.END)
        ## 顺手记下每一行对应的是哪把椅子：踢人时要按选中的那一行找人。
        ## 只靠 game_state 现算，列表画完到点按钮之间状态包换了一版就会踢错人。
        self._lobby_rows = []
        if self.game_state and self.game_state.get("players"):
            for p in self.game_state["players"]:
                self._lobby_rows.append(p["player_id"])
                prefix = "★ " if p["player_id"] == self.player_id else ""
                host_mark = " [房主]" if p["player_id"] == self.host_id else ""
                bot_mark = " [机器人]" if p["player_id"].startswith("bot_") else ""
                ready_mark = " [已准备]" if p.get("is_ready", False) else " [未准备]"
                if p["player_id"].startswith("bot_"):
                    ready_mark = ""
                hero = self._lobby_heroes.get(p["player_id"], "")
                hero_mark = f" · {hero}" if hero else " · 未选将"
                self.lobby_player_list.insert(
                    tk.END, f"{prefix}{p['name']}{host_mark}{bot_mark}{hero_mark}{ready_mark}")
        count = len(self.game_state.get("players", [])) if self.game_state else msg.get("count", 0)
        if hasattr(self, 'lobby_count_label'):
            self.lobby_count_label.configure(text=f"人数: {count}")

    def _show_lobby(self):
        page = self._switch_page("lobby")

        header = tk.Frame(page, bg=self.style["accent2"], height=50)
        header.pack(fill=tk.X)
        header.pack_propagate(False)

        tk.Label(header, text=f"房间: {self.current_room_name}",
                 font=("Microsoft YaHei", 16, "bold"),
                 fg=self.style["gold"], bg=self.style["accent2"]).pack(side=tk.LEFT, padx=20)

        self.lobby_count_label = tk.Label(header, text="人数: -",
                                          font=("Microsoft YaHei", 12),
                                          fg=self.style["text"], bg=self.style["accent2"])
        self.lobby_count_label.pack(side=tk.RIGHT, padx=20)

        ann_frame = tk.Frame(page, bg=self.style["card_bg"], height=40)
        ann_frame.pack(fill=tk.X, padx=15, pady=(10, 0))
        ann_frame.pack_propagate(False)
        self.ann_frame = ann_frame

        ann_text = self.room_announcement if self.room_announcement else "(无公告)"
        self.announcement_label = tk.Label(ann_frame, text=f"公告: {ann_text}",
                                           font=("Microsoft YaHei", 11),
                                           fg=self.style["text"], bg=self.style["card_bg"],
                                           anchor=tk.W, padx=10)
        self.announcement_label.pack(side=tk.LEFT, fill=tk.X, expand=True)

        if self.is_host:
            edit_btn = tk.Button(ann_frame, text="编辑公告", font=("Microsoft YaHei", 9),
                      bg=self.style["accent2"], fg="white", relief=tk.FLAT, padx=8,
                      command=self._edit_announcement)
            edit_btn.pack(side=tk.RIGHT, padx=5, pady=5)
            self._bind_hover_animation(edit_btn)

        hero_bar = tk.Frame(page, bg=self.style["card_bg"], height=50)
        hero_bar.pack(fill=tk.X, padx=15, pady=(8, 0))
        hero_bar.pack_propagate(False)
        self.hero_bar = hero_bar

        tk.Label(hero_bar, text="选将:", font=("Microsoft YaHei", 12, "bold"),
                 fg=self.style["gold"], bg=self.style["card_bg"]).pack(side=tk.LEFT, padx=(10, 5))

        self._ol_hero_names: list[str] = []
        self.ol_hero_var = tk.StringVar()
        self.ol_hero_combo = ttk.Combobox(hero_bar, textvariable=self.ol_hero_var,
                                          values=[], state="readonly", width=14,
                                          font=("Microsoft YaHei", 11))
        self.ol_hero_combo.pack(side=tk.LEFT, padx=5, pady=8)
        self.ol_hero_combo.bind("<<ComboboxSelected>>", self._on_ol_hero_selected)

        self.ol_reroll_btn = tk.Button(hero_bar, text="重抽武将", font=("Microsoft YaHei", 9),
                                       bg=self.style["accent2"], fg="white", relief=tk.FLAT,
                                       padx=8, command=self._on_ol_reroll)
        self.ol_reroll_btn.pack(side=tk.LEFT, padx=5, pady=8)
        self._bind_hover_animation(self.ol_reroll_btn)
        self._refresh_reroll_btn()

        self.ol_skill_label = tk.Label(hero_bar, text="", font=("Microsoft YaHei", 10),
                                       fg=self.style["text"], bg=self.style["card_bg"],
                                       anchor=tk.W, wraplength=500)
        self.ol_skill_label.pack(side=tk.LEFT, fill=tk.X, expand=True, padx=(10, 5))
        ## 牌面是进房时服务器私发的三张，这里直接套用；还没收到就空着等 hero_choices。
        self._apply_hero_offers(self._ol_offers)

        body = tk.Frame(page, bg=self.style["bg"])
        body.pack(fill=tk.BOTH, expand=True, padx=15, pady=10)

        left = tk.Frame(body, bg=self.style["card_bg"], width=280)
        left.pack(side=tk.LEFT, fill=tk.Y, padx=(0, 10))
        left.pack_propagate(False)

        tk.Label(left, text="玩家列表", font=("Microsoft YaHei", 13, "bold"),
                 fg=self.style["gold"], bg=self.style["card_bg"]).pack(pady=8)

        self.lobby_player_list = tk.Listbox(left, font=("Microsoft YaHei", 11),
                                            bg=self.style["card_bg"], fg=self.style["text"],
                                            selectbackground=self.style["accent"],
                                            relief=tk.FLAT, borderwidth=0,
                                            selectmode=tk.BROWSE, exportselection=False)
        self.lobby_player_list.pack(fill=tk.BOTH, expand=True, padx=8, pady=5)

        if self.is_host:
            kick_frame = tk.Frame(left, bg=self.style["card_bg"])
            kick_frame.pack(fill=tk.X, padx=8, pady=(0, 5))
            kick_btn = tk.Button(kick_frame, text="踢出选中玩家", font=("Microsoft YaHei", 10),
                      bg=self.style["red"], fg="white", relief=tk.FLAT, pady=4,
                      command=self._kick_selected_player)
            kick_btn.pack(fill=tk.X)
            self._bind_hover_animation(kick_btn)

        btn_frame = tk.Frame(left, bg=self.style["card_bg"])
        btn_frame.pack(fill=tk.X, padx=8, pady=8)
        self.btn_frame = btn_frame

        ready_text = "取消准备" if self.is_ready else "准备就绪"
        ready_bg = self.style["gold"] if self.is_ready else self.style["green"]
        self.ready_btn = tk.Button(
            btn_frame, text=ready_text, font=("Microsoft YaHei", 12, "bold"),
            bg=ready_bg, fg="white", relief=tk.FLAT, pady=8,
            command=self._toggle_ready
        )
        self.ready_btn.pack(fill=tk.X)
        self._bind_hover_animation(self.ready_btn)

        self.start_btn = tk.Button(
            btn_frame, text="开始游戏 (全员准备)", font=("Microsoft YaHei", 12, "bold"),
            bg=self.style["green"] if self.is_host else "#555",
            fg="white", relief=tk.FLAT, pady=8,
            state=tk.NORMAL if self.is_host else tk.DISABLED,
            command=self._online_start_game
        )
        self.start_btn.pack(fill=tk.X, pady=(5, 0))

        if self.is_host:
            add_bot_btn = tk.Button(btn_frame, text="添加机器人", font=("Microsoft YaHei", 11),
                      bg=self.style["accent2"], fg="white", relief=tk.FLAT, pady=6,
                      command=self._online_add_bot)
            add_bot_btn.pack(fill=tk.X, pady=(5, 0))
            self._bind_hover_animation(add_bot_btn)

            remove_bot_btn = tk.Button(btn_frame, text="移除机器人", font=("Microsoft YaHei", 11),
                      bg="#555", fg="white", relief=tk.FLAT, pady=6,
                      command=self._online_remove_bot)
            remove_bot_btn.pack(fill=tk.X, pady=(5, 0))
            self._bind_hover_animation(remove_bot_btn)

        self._pack_prompt_row(btn_frame)

        leave_btn = tk.Button(btn_frame, text="离开房间", font=("Microsoft YaHei", 11),
                  bg=self.style["red"], fg="white", relief=tk.FLAT, pady=6,
                  command=self._leave_room)
        leave_btn.pack(fill=tk.X, pady=(10, 0))
        self._bind_hover_animation(leave_btn)

        right = tk.Frame(body, bg=self.style["bg"])
        right.pack(side=tk.RIGHT, fill=tk.BOTH, expand=True)

        self.lobby_chat = scrolledtext.ScrolledText(
            right, font=("Microsoft YaHei", 11), bg=self.style["card_bg"],
            fg=self.style["text"], relief=tk.FLAT, wrap=tk.WORD,
            insertbackground=self.style["text"]
        )
        self.lobby_chat.pack(fill=tk.BOTH, expand=True, pady=(0, 5))
        self.lobby_chat.insert(tk.END, "[系统] 欢迎来到山鸡杀！等待其他玩家加入...\n")
        if self.is_host:
            self.lobby_chat.insert(tk.END, "[系统] 你是房主，可以编辑公告、踢人。所有人准备后可开始游戏。\n")
        else:
            self.lobby_chat.insert(tk.END, "[系统] 请点击「准备就绪」等待房主开始游戏。\n")

        chat_input = tk.Frame(right, bg=self.style["bg"])
        chat_input.pack(fill=tk.X)

        self.lobby_chat_entry = tk.Entry(chat_input, font=("Microsoft YaHei", 12),
                                         bg=self.style["card_bg"], fg=self.style["text"],
                                         insertbackground=self.style["text"], relief=tk.FLAT)
        self.lobby_chat_entry.pack(side=tk.LEFT, fill=tk.X, expand=True, ipady=5, padx=(0, 5))
        self.lobby_chat_entry.bind("<Return>", lambda e: self._online_send_chat())

        send_btn = tk.Button(chat_input, text="发送", font=("Microsoft YaHei", 11),
                  bg=self.style["accent2"], fg="white", relief=tk.FLAT,
                  padx=15, command=self._online_send_chat)
        send_btn.pack(side=tk.RIGHT)
        self._bind_hover_animation(send_btn)

        if self.game_state:
            self._refresh_lobby_players({"count": len(self.game_state.get("players", []))})

    def _rebuild_lobby_buttons(self):
        if hasattr(self, 'ann_frame') and self.ann_frame.winfo_exists():
            for w in self.ann_frame.winfo_children():
                w.destroy()
            ann_text = self.room_announcement if self.room_announcement else "(无公告)"
            self.announcement_label = tk.Label(
                self.ann_frame, text=f"公告: {ann_text}",
                font=("Microsoft YaHei", 11),
                fg=self.style["text"], bg=self.style["card_bg"],
                anchor=tk.W, padx=10
            )
            self.announcement_label.pack(side=tk.LEFT, fill=tk.X, expand=True)
            if self.is_host:
                edit_btn = tk.Button(self.ann_frame, text="编辑公告", font=("Microsoft YaHei", 9),
                          bg=self.style["accent2"], fg="white", relief=tk.FLAT, padx=8,
                          command=self._edit_announcement)
                edit_btn.pack(side=tk.RIGHT, padx=5, pady=5)
                self._bind_hover_animation(edit_btn)

        if not hasattr(self, 'btn_frame') or not self.btn_frame.winfo_exists():
            return
        for w in self.btn_frame.winfo_children():
            w.destroy()

        if self.is_host:
            kick_frame = tk.Frame(self.btn_frame, bg=self.style["card_bg"])
            kick_frame.pack(fill=tk.X, padx=8, pady=(5, 0))
            tk.Button(kick_frame, text="踢出选中玩家", font=("Microsoft YaHei", 10),
                      bg=self.style["red"], fg="white", relief=tk.FLAT, pady=4,
                      command=self._kick_selected_player).pack(fill=tk.X)

        ready_text = "取消准备" if self.is_ready else "准备就绪"
        ready_bg = self.style["gold"] if self.is_ready else self.style["green"]
        self.ready_btn = tk.Button(
            self.btn_frame, text=ready_text, font=("Microsoft YaHei", 12, "bold"),
            bg=ready_bg, fg="white", relief=tk.FLAT, pady=8,
            command=self._toggle_ready
        )
        self.ready_btn.pack(fill=tk.X)

        self.start_btn = tk.Button(
            self.btn_frame, text="开始游戏 (全员准备)", font=("Microsoft YaHei", 12, "bold"),
            bg=self.style["green"] if self.is_host else "#555",
            fg="white", relief=tk.FLAT, pady=8,
            state=tk.NORMAL if self.is_host else tk.DISABLED,
            command=self._online_start_game
        )
        self.start_btn.pack(fill=tk.X, pady=(5, 0))

        if self.is_host:
            add_bot_btn = tk.Button(self.btn_frame, text="添加机器人", font=("Microsoft YaHei", 11),
                      bg=self.style["accent2"], fg="white", relief=tk.FLAT, pady=6,
                      command=self._online_add_bot)
            add_bot_btn.pack(fill=tk.X, pady=(5, 0))
            self._bind_hover_animation(add_bot_btn)

            remove_bot_btn = tk.Button(self.btn_frame, text="移除机器人", font=("Microsoft YaHei", 11),
                      bg="#555", fg="white", relief=tk.FLAT, pady=6,
                      command=self._online_remove_bot)
            remove_bot_btn.pack(fill=tk.X, pady=(5, 0))
            self._bind_hover_animation(remove_bot_btn)

        ## 出牌时限那一行和「离开房间」一起放在最后，房间页两条建法都走同一个 helper，
        ## 免得一处摆了一处没摆，房主换个进房路径就找不到那颗下拉。
        self._pack_prompt_row(self.btn_frame)

        leave_btn = tk.Button(self.btn_frame, text="离开房间", font=("Microsoft YaHei", 11),
                  bg=self.style["red"], fg="white", relief=tk.FLAT, pady=6,
                  command=self._leave_room)
        leave_btn.pack(fill=tk.X, pady=(10, 0))
        self._bind_hover_animation(leave_btn)

    ## 出牌时限那一行：谁都能看见现在几秒（自己会被催多久），
    ## 旁边那颗下拉只挂给房主——改的是这间房的规矩，不是服务器的。
    def _pack_prompt_row(self, parent):
        frame = tk.Frame(parent, bg=self.style["card_bg"])
        frame.pack(fill=tk.X, padx=8, pady=(6, 0))
        self.prompt_note_label = tk.Label(frame, text=self._prompt_note(),
                                          font=("Microsoft YaHei", 10),
                                          fg=self.style["text"], bg=self.style["card_bg"],
                                          anchor=tk.W)
        self.prompt_note_label.pack(side=tk.LEFT, fill=tk.X, expand=True)
        if not self.is_host:
            return
        self.prompt_var = tk.StringVar(value=self._prompt_item_text(self._prompt_seconds()))
        menu = tk.OptionMenu(frame, self.prompt_var,
                             *[self._prompt_item_text(s) for s in self._prompt_values()],
                             command=self._on_prompt_picked)
        menu.configure(font=("Microsoft YaHei", 9), bg=self.style["accent2"],
                       fg="white", relief=tk.FLAT, width=7)
        menu.pack(side=tk.RIGHT, padx=5)
        self.prompt_menu = menu
        self._bind_hover_animation(menu)

    def _toggle_ready(self):
        if self._busy:
            return
        if self.ws:
            self._debounce_action()
            self.is_ready = not self.is_ready
            asyncio.run_coroutine_threadsafe(
                self.ws.send(json.dumps({"type": "set_ready"})),
                self.loop
            )
            ready_text = "取消准备" if self.is_ready else "准备就绪"
            ready_bg = self.style["gold"] if self.is_ready else self.style["green"]
            if hasattr(self, 'ready_btn'):
                self.ready_btn.configure(text=ready_text, bg=ready_bg)

    # ---------- 出牌时限（房主改这一间房的托管时长） ----------

    def _prompt_seconds(self) -> int:
        return int(self.prompt_seconds or 0)

    def _prompt_item_text(self, seconds: int) -> str:
        return "%d 秒" % int(seconds)

    ## 服务器给的数不在常用档里（比如启动参数把默认定成 20 秒）也要选得回去，
    ## 所以把当前值并进档位表，而不是假装它不存在。
    def _prompt_values(self) -> list:
        vals = list(PROMPT_CHOICES)
        cur = self._prompt_seconds()
        if cur > 0 and cur not in vals:
            vals.append(cur)
            vals.sort()
        return vals

    def _prompt_note(self) -> str:
        secs = self._prompt_seconds()
        if secs <= 0:
            return "出牌时限：等待服务器下发"
        return "出牌时限 %d 秒 · 到点没出手服务器替你收尾" % secs

    ## 选完只把请求发出去，框里仍显示服务器确认过的那个数：
    ## 被驳回（不是房主、超出 5~600）时界面不会停在一个根本没生效的档位上。
    def _on_prompt_picked(self, text):
        try:
            secs = int(str(text).replace("秒", "").strip())
        except (TypeError, ValueError):
            return
        if secs != self._prompt_seconds():
            self._send_action({"type": "set_prompt_timeout", "seconds": secs})
        var = getattr(self, "prompt_var", None)
        if var is not None:
            var.set(self._prompt_item_text(self._prompt_seconds()))

    def _kick_selected_player(self):
        if not hasattr(self, 'lobby_player_list'):
            return
        sel = self.lobby_player_list.curselection()
        if not sel:
            messagebox.showinfo("提示", "请先在列表中选中要踢出的玩家")
            return
        rows = getattr(self, '_lobby_rows', [])
        if sel[0] >= len(rows):
            ## 以前这里是闷着返回的：点了按钮什么也不发生，只当功能坏了。
            self._show_inline_msg("这一行没对上房间里的座位，等状态刷新后再试")
            return
        target_id = rows[sel[0]]
        if target_id == self.player_id:
            messagebox.showinfo("提示", "不能踢出自己，要走就用「离开房间」")
            return
        if target_id.startswith("bot_"):
            if self.ws:
                asyncio.run_coroutine_threadsafe(
                    self.ws.send(json.dumps({"type": "remove_bot", "bot_id": target_id})),
                    self.loop
                )
            return
        target_name = self._player_name(self.game_state, target_id) or target_id
        if messagebox.askyesno("确认", f"确定要踢出玩家「{target_name}」吗？"):
            if self.ws:
                asyncio.run_coroutine_threadsafe(
                    self.ws.send(json.dumps({"type": "kick_player", "target_id": target_id})),
                    self.loop
                )

    def _edit_announcement(self):
        dialog = self._make_dialog("编辑房间公告", "400x200")

        tk.Label(dialog, text="房间公告 (最多200字):", font=("Microsoft YaHei", 11, "bold"),
                 fg=self.style["gold"], bg=self.style["bg"]).pack(pady=10)

        entry = tk.Entry(dialog, font=("Microsoft YaHei", 12),
                         bg=self.style["card_bg"], fg=self.style["text"],
                         insertbackground=self.style["text"], relief=tk.FLAT)
        entry.pack(fill=tk.X, padx=20, pady=5, ipady=5)
        entry.insert(0, self.room_announcement)

        def on_confirm():
            text = entry.get().strip()[:200]
            if self.ws:
                asyncio.run_coroutine_threadsafe(
                    self.ws.send(json.dumps({"type": "set_announcement", "text": text})),
                    self.loop
                )
            dialog.destroy()

        confirm_btn = tk.Button(dialog, text="确认", font=("Microsoft YaHei", 11),
                  bg=self.style["accent"], fg="white", relief=tk.FLAT,
                  command=on_confirm)
        confirm_btn.pack(pady=10)
        self._bind_hover_animation(confirm_btn)

    def _apply_hero_offers(self, choices):
        """套用服务器私发的三张武将牌面，默认选中第一张并上报。

        选将改成三选一之后，客户端不能再自己列整份武将表；默认选第一张是为了
        让玩家什么都不动也有个武将，想换就点下拉框里的另外两张。
        """
        names = [n for n in (choices or []) if n in HEROES]
        self._ol_offers = names
        if not names or not hasattr(self, 'ol_hero_combo'):
            return
        if not self.ol_hero_combo.winfo_exists():
            return
        self._ol_hero_names = names
        self.ol_hero_combo["values"] = [f"{n} ({HEROES[n].kingdom})" for n in names]
        self.ol_hero_combo.current(0)
        self._refresh_reroll_btn()
        self._on_ol_hero_selected()

    def _sync_rerolls(self, msg):
        ## 服务器说这批牌面之后还剩几次重抽；老服务器不带这个数字，按满额显示。
        self._ol_rerolls = max(0, min(HERO_REROLLS_MAX,
                                      int(msg.get("rerolls_left", HERO_REROLLS_MAX))))
        self._refresh_reroll_btn()

    def _refresh_reroll_btn(self):
        if not hasattr(self, 'ol_reroll_btn') or not self.ol_reroll_btn.winfo_exists():
            return
        if self._ol_rerolls <= 0:
            self.ol_reroll_btn.configure(text="重抽次数已用完", state=tk.DISABLED, bg="#555")
            return
        self.ol_reroll_btn.configure(text=f"重抽武将（剩 {self._ol_rerolls} 次）",
                                     state=tk.NORMAL, bg=self.style["accent2"])

    def _on_ol_reroll(self):
        """换一批三张牌面。次数不在这里扣：服务器回 hero_choices 时才落地，
        请求半路丢了玩家再点一次就是，不会白烧一次机会。"""
        if not self.ws or self._ol_rerolls <= 0:
            return
        asyncio.run_coroutine_threadsafe(
            self.ws.send(json.dumps({"type": "reroll_hero"})), self.loop
        )

    def _on_ol_hero_selected(self, event=None):
        idx = self.ol_hero_combo.current()
        if idx < 0 or idx >= len(self._ol_hero_names):
            return
        hero_name = self._ol_hero_names[idx]
        self._update_ol_skill_display()
        if self.ws:
            asyncio.run_coroutine_threadsafe(
                self.ws.send(json.dumps({"type": "select_hero", "hero_name": hero_name})),
                self.loop
            )

    def _update_ol_skill_display(self):
        if not hasattr(self, 'ol_skill_label') or not self.ol_skill_label.winfo_exists():
            return
        idx = self.ol_hero_combo.current()
        if idx < 0:
            idx = 0
        if idx >= len(self._ol_hero_names):
            return
        hero = HEROES[self._ol_hero_names[idx]]
        skills_text = " | ".join(f"【{s.name}】{s.description[:20]}..." for s in hero.skills)
        if not hero.skills:
            skills_text = "无技能"
        self.ol_skill_label.configure(text=f"{hero.name}({hero.kingdom}) ♥{hero.hp}  {skills_text}")

    def _online_send_chat(self):
        if not hasattr(self, 'lobby_chat_entry') or not self.ws:
            return
        text = self.lobby_chat_entry.get().strip()
        if text:
            asyncio.run_coroutine_threadsafe(
                self.ws.send(json.dumps({"type": "chat", "text": text})),
                self.loop
            )
            self.lobby_chat_entry.delete(0, tk.END)

    def _online_start_game(self):
        if self._busy:
            return
        if self.ws:
            self._busy = True
            self._show_loading("等待开局")
            asyncio.run_coroutine_threadsafe(
                self.ws.send(json.dumps({"type": "start_game"})),
                self.loop
            )

    def _online_add_bot(self):
        if self._busy:
            return
        if self.ws:
            self._debounce_action()
            asyncio.run_coroutine_threadsafe(
                self.ws.send(json.dumps({"type": "add_bot"})),
                self.loop
            )

    def _online_remove_bot(self):
        if self._busy:
            return
        if self.ws and self.game_state:
            bots = [p for p in self.game_state.get("players", []) if p["player_id"].startswith("bot_")]
            if bots:
                self._debounce_action()
                bot_id = bots[-1]["player_id"]
                asyncio.run_coroutine_threadsafe(
                    self.ws.send(json.dumps({"type": "remove_bot", "bot_id": bot_id})),
                    self.loop
                )
            else:
                messagebox.showinfo("提示", "没有可移除的机器人")

    def _leave_room(self):
        if self._busy:
            return
        self._busy = True
        self._intentional_close = True
        if self.ws and self.loop:
            asyncio.run_coroutine_threadsafe(self.ws.close(), self.loop)
        self.ws = None
        self.connected = False
        self._reset_connection_state()
        self._offline_players = set()
        self._ol_offers = []
        self._lobby_heroes.clear()
        self._show_main_menu()

    def _on_close(self):
        self._intentional_close = True
        self._hide_loading()
        if self.ws and self.loop:
            try:
                asyncio.run_coroutine_threadsafe(self.ws.close(), self.loop)
            except Exception:
                pass
        self.root.destroy()

    def _on_disconnect(self):
        self.connected = False
        self.ws = None
        in_game = bool(self.my_state) and self.my_state.get("phase") == "playing"
        can_reconnect = (not self._intentional_close and in_game
                         and self.room_token and self.player_id
                         and self.current_room_name and self.server_uri
                         and self._reconnect_tries < 5)
        if can_reconnect:
            self._reconnect_tries += 1
            self._reconnecting = True
            self._show_inline_msg(
                f"与服务器断开，正在尝试重连（{self._reconnect_tries}/5）…", "#ffab40")
            self.root.after(1500, self._try_reconnect)
            return
        if self._intentional_close:
            return
        self._reset_connection_state()
        self._show_main_menu()

    def _reset_connection_state(self):
        self.game_state = None
        self.my_state = None
        self.player_id = None
        self.is_host = False
        self.host_id = None
        self.is_ready = False
        self.spectating = False
        self.room_announcement = ""
        self.room_token = None
        ## 换了房间就是另一份时限了，留着上一间的数会把新房间说成旧的秒数。
        self.prompt_seconds = 0
        self._reconnecting = False
        self._reconnect_tries = 0
        ## 日志窗口当地基也作废：不重设的话，重连后的第一份历史日志会被当成「新写的行」，
        ## 平白补演一遍出肘音效和摸牌动画。
        self._prev_log_lines = []

    def _try_reconnect(self):
        if self._intentional_close or not self.server_uri:
            return
        payload = {
            "type": "reconnect",
            "room_name": self.current_room_name,
            "player_id": self.player_id,
            "token": self.room_token,
        }

        def run_loop():
            try:
                loop = asyncio.new_event_loop()
                asyncio.set_event_loop(loop)
                self.loop = loop
                loop.run_until_complete(self._ws_reconnect(payload))
            except Exception as e:
                print(f"重连错误: {e}")
                self.root.after(0, self._on_disconnect)

        threading.Thread(target=run_loop, daemon=True).start()

    async def _ws_reconnect(self, payload):
        try:
            self.ws = await websockets.connect(self.server_uri)
            await self.ws.send(json.dumps(payload, ensure_ascii=False))
            self.connected = True
            await self._receive_loop()
        except Exception as e:
            print(f"重连失败: {e}")
            self.connected = False
            self.root.after(0, self._on_disconnect)

    def _show_game_ui(self, online=True):
        self.online_mode = online
        self._prev_hp = {}
        self._offline_players = set()
        self._table_photo = None
        self._table_bg_key = None
        self._table_bg_id = None
        self._banner_after = None
        self._last_turn_pid = None
        self._last_log_len = 0
        self._victory_shown = False
        self._spec_seats_key = None
        self._stop_turn_pulse()
        page = self._switch_page("game")
        self.game_page = page
        self._build_game_ui(page)

        if not online and self.single_player:
            self.my_state = self.single_player.get_state()
            self.game_state = self.single_player.get_full_state()
            self._update_game_display()

    def _build_game_ui(self, page):
        top_bar = tk.Frame(page, bg=self.style["accent2"], height=40)
        top_bar.pack(fill=tk.X)
        top_bar.pack_propagate(False)

        mode_text = "观战" if self.spectating else ("联机" if self.online_mode else "单人")
        tk.Label(top_bar, text=f"山鸡杀 - {mode_text}模式",
                 font=("Microsoft YaHei", 13, "bold"),
                 fg=self.style["gold"], bg=self.style["accent2"]).pack(side=tk.LEFT, padx=15)

        self.turn_info = tk.Label(top_bar, text="", font=("Microsoft YaHei", 12, "bold"),
                                  fg=self.style["text"], bg=self.style["accent2"])
        self.turn_info.pack(side=tk.LEFT, padx=20)

        self.deck_info = tk.Label(top_bar, text="", font=("Microsoft YaHei", 11, "bold"),
                                  fg=self.style["text"], bg=self.style["accent2"])
        self.deck_info.pack(side=tk.RIGHT, padx=15)

        if not self.online_mode:
            back_btn = tk.Button(top_bar, text="返回主菜单", font=("Microsoft YaHei", 10),
                      bg=self.style["red"], fg="white", relief=tk.FLAT, padx=10,
                      command=self._back_to_menu_from_game)
            back_btn.pack(side=tk.RIGHT, padx=5)
            self._bind_hover_animation(back_btn)
        else:
            ## 观战的人没有椅子，「返回大厅」对他等于下场：这一局看完就该退出观战。
            back_btn = tk.Button(top_bar,
                                 text="退出观战" if self.spectating else "返回大厅",
                                 font=("Microsoft YaHei", 10),
                      bg=self.style["red"], fg="white", relief=tk.FLAT, padx=10,
                      command=self._leave_room if self.spectating
                      else self._back_to_lobby_from_game)
            back_btn.pack(side=tk.RIGHT, padx=5)
            self._bind_hover_animation(back_btn)

        self.sound_btn = tk.Button(top_bar, text="音效:开", font=("Microsoft YaHei", 10),
                                   bg=self.style["accent2"], fg="white", relief=tk.FLAT,
                                   padx=8, command=self._toggle_sound)
        self.sound_btn.pack(side=tk.RIGHT, padx=5)
        self._bind_hover_animation(self.sound_btn)

        volume_btn = tk.Button(top_bar, text="音量", font=("Microsoft YaHei", 10),
                               bg=self.style["accent2"], fg="white", relief=tk.FLAT,
                               padx=8, command=self._open_volume_dialog)
        volume_btn.pack(side=tk.RIGHT, padx=5)
        self._bind_hover_animation(volume_btn)

        if self.spectating:
            self._build_spectate_bar(page)

        main_area = tk.Frame(page, bg=self.style["bg"])
        main_area.pack(fill=tk.BOTH, expand=True)

        left_panel = tk.Frame(main_area, bg=self.style["card_bg"], width=300)
        left_panel.pack(side=tk.LEFT, fill=tk.Y, padx=(5, 5), pady=5)
        left_panel.pack_propagate(False)

        tk.Label(left_panel, text="玩家信息", font=("Microsoft YaHei", 12, "bold"),
                 fg=self.style["gold"], bg=self.style["card_bg"]).pack(pady=5)

        self.players_canvas = tk.Canvas(left_panel, bg=self.style["card_bg"],
                                        highlightthickness=0, width=290)
        self.players_canvas.pack(fill=tk.BOTH, expand=True, padx=5)
        self.players_canvas.bind("<MouseWheel>",
                                 lambda e: self.players_canvas.yview_scroll(int(-e.delta / 120), "units"))

        self.players_inner = tk.Frame(self.players_canvas, bg=self.style["card_bg"])
        self._players_win = self.players_canvas.create_window((0, 0), window=self.players_inner, anchor=tk.NW)
        self.players_canvas.bind(
            "<Configure>",
            lambda e: self.players_canvas.itemconfigure(self._players_win, width=e.width))

        right_panel = tk.Frame(main_area, bg=self.style["bg"])
        right_panel.pack(side=tk.RIGHT, fill=tk.BOTH, expand=True, padx=5, pady=5)

        center = tk.Frame(right_panel, bg=self.style["bg"])
        center.pack(fill=tk.BOTH, expand=True)

        log_tabs = tk.Frame(center, bg=self.style["bg"])
        log_tabs.pack(fill=tk.X)
        self._log_tab = "log"
        self.tab_log_btn = tk.Button(log_tabs, text="战斗日志", font=("Microsoft YaHei", 10, "bold"),
                                     bg=self.style["accent2"], fg="white", relief=tk.FLAT,
                                     padx=14, pady=2, command=lambda: self._switch_log_tab("log"))
        self.tab_log_btn.pack(side=tk.LEFT)
        self._bind_hover_animation(self.tab_log_btn)
        self.tab_chat_btn = tk.Button(log_tabs, text="聊天", font=("Microsoft YaHei", 10),
                                      bg=self.style["card_bg"], fg=self.style["text"],
                                      relief=tk.FLAT, padx=14, pady=2,
                                      command=lambda: self._switch_log_tab("chat"))
        self.tab_chat_btn.pack(side=tk.LEFT, padx=(2, 0))
        self._bind_hover_animation(self.tab_chat_btn)

        self.game_log = scrolledtext.ScrolledText(
            center, font=("Microsoft YaHei", 10), bg=self.style["card_bg"],
            fg=self.style["text"], relief=tk.FLAT, height=6, wrap=tk.WORD,
            insertbackground=self.style["text"]
        )
        self.game_log.pack(fill=tk.X, pady=(2, 5))

        self.chat_log = scrolledtext.ScrolledText(
            center, font=("Microsoft YaHei", 10), bg=self.style["card_bg"],
            fg=self.style["text"], relief=tk.FLAT, height=6, wrap=tk.WORD,
            insertbackground=self.style["text"]
        )
        self.chat_row = tk.Frame(center, bg=self.style["bg"])
        self.chat_entry = tk.Entry(self.chat_row, font=("Microsoft YaHei", 10),
                                   bg=self.style["card_bg"], fg=self.style["text"],
                                   relief=tk.FLAT, insertbackground=self.style["text"])
        self.chat_entry.pack(side=tk.LEFT, fill=tk.X, expand=True, padx=(0, 4))
        self.chat_entry.bind("<Return>", lambda e: self._send_chat())
        chat_send = tk.Button(self.chat_row, text="发送", font=("Microsoft YaHei", 10),
                              bg=self.style["accent2"], fg="white", relief=tk.FLAT,
                              padx=12, command=self._send_chat)
        chat_send.pack(side=tk.LEFT)
        self._bind_hover_animation(chat_send)

        self.table_canvas = tk.Canvas(center, bg="#141420", highlightthickness=0, height=150)
        self.table_canvas.bind("<Configure>", self._on_table_resize)
        self._table_bg_id = None
        self._banner_id = None
        self._banner_text_id = None

        self.hand_frame = tk.Frame(center, bg=self.style["bg"])

        hand_header = tk.Frame(self.hand_frame, bg=self.style["bg"])
        hand_header.pack(fill=tk.X)
        tk.Label(hand_header, text="我的手牌", font=("Microsoft YaHei", 11, "bold"),
                 fg=self.style["gold"], bg=self.style["bg"]).pack(side=tk.LEFT)
        self.hand_limit_label = tk.Label(hand_header, text="", font=("Microsoft YaHei", 10),
                 fg="#aaa", bg=self.style["bg"])
        self.hand_limit_label.pack(side=tk.LEFT, padx=10)
        self.target_label = tk.Label(hand_header, text="", font=("Microsoft YaHei", 10, "bold"),
                 fg="#ff9800", bg=self.style["bg"])
        self.target_label.pack(side=tk.RIGHT)

        self.cards_frame = tk.Frame(center, bg=self.style["bg"])
        self.cards_inner = tk.Frame(self.cards_frame, bg=self.style["bg"])
        self.cards_inner.pack(fill=tk.X)

        self.action_frame = tk.Frame(center, bg=self.style["bg"])

        # 自底向上 pack，保证手牌/按钮不被可伸缩的桌面画布挤掉
        self.action_frame.pack(side=tk.BOTTOM, fill=tk.X, pady=5)
        self.cards_frame.pack(side=tk.BOTTOM, fill=tk.X, pady=5)
        self.hand_frame.pack(side=tk.BOTTOM, fill=tk.X, pady=5)
        self.table_canvas.pack(fill=tk.BOTH, expand=True, pady=(0, 5))

        self._build_action_buttons()

        if self.spectating:
            ## 观战席没有手牌也没有动作：这三栏收掉，桌面画布自己长满那块地方。
            self.hand_frame.pack_forget()
            self.cards_frame.pack_forget()
            self.action_frame.pack_forget()

    def _build_spectate_bar(self, page):
        """观战席那一栏：这一局不是他打的，能做的只有看、聊天、
        和把 AI 代打的那几把椅子接过来。"""
        bar = tk.Frame(page, bg=self.style["accent2"], height=44)
        bar.pack(fill=tk.X)
        bar.pack_propagate(False)

        self._spec_label = tk.Label(bar, text="观战中", font=("Microsoft YaHei", 13, "bold"),
                                    fg=self.style["gold"], bg=self.style["accent2"])
        self._spec_label.pack(side=tk.LEFT, padx=15)

        self._spec_takeover_box = tk.Frame(bar, bg=self.style["accent2"])
        self._spec_takeover_box.pack(side=tk.LEFT, fill=tk.X, expand=True)

    def _refresh_spectate_bar(self, state):
        label = self._ui('_spec_label')
        if label is None:
            return
        watchers = state.get("spectators", 0)
        label.configure(text=("观战中 · %d 人观看" % watchers) if watchers else "观战中")

        seats = tuple(sorted(p.get("player_id", "") for p in state.get("players", [])
                             if p.get("ai_controlled")))
        ## 状态包每一手牌都要重画一次，接管按钮只在有人退出/被接手时才是那一排。
        if seats == self._spec_seats_key:
            return
        self._spec_seats_key = seats

        box = self._ui('_spec_takeover_box')
        for w in box.winfo_children():
            w.destroy()
        for pid in seats:
            name = self._player_name(state, pid)
            btn = tk.Button(box, text="接管 · %s 的座位" % name,
                            font=("Microsoft YaHei", 10, "bold"),
                            bg=self.style["gold"], fg="#1a1a2e", relief=tk.FLAT,
                            padx=12, pady=4,
                            command=lambda _pid=pid: self._take_over_seat(_pid))
            btn.pack(side=tk.LEFT, padx=4, pady=6)
            self._bind_hover_animation(btn)

    def _take_over_seat(self, seat):
        if self._busy or not self.spectating:
            return
        self._send_action({"type": "take_over", "seat": seat})

    def _back_to_menu_from_game(self):
        self.single_player = None
        self.game_state = None
        self.my_state = None
        self._show_main_menu()

    def _back_to_lobby_from_game(self):
        self.game_state = None
        self.my_state = None
        self.selected_cards.clear()
        self.selected_target = None
        if self.online_mode and self.ws:
            self._send_action({"type": "return_to_lobby"})
        self._show_lobby()

    def _build_action_buttons(self):
        for w in self.action_frame.winfo_children():
            w.destroy()

        btn_style = {"font": ("Microsoft YaHei", 11), "relief": tk.FLAT, "padx": 12, "pady": 5}
        self._action_btns = {}

        buttons = [
            ("play", "出牌", self.style["accent"], self._play_selected),
            ("dodge", "出闪", self.style["blue"], self._play_dodge),
            ("no_dodge", "不出闪", "#555", self._no_dodge),
            ("aoe_play", "响应", self.style["blue"], self._play_aoe),
            ("aoe_pass", "不响应", "#555", self._pass_aoe),
            ("duel_play", "出肘", "#e91e63", self._play_duel_card),
            ("duel_pass", "不出肘", "#555", self._pass_duel),
            ("peach_play", "出大台北", "#e91e63", self._play_peach),
            ("peach_pass", "不出", "#555", self._pass_peach),
            ("nullify", "无懈可击", "#7b1fa2", self._play_nullify),
            ("nullify_pass", "放弃无懈", "#555", self._pass_nullify),
            ("fanjian", "猜花色", "#7b1fa2", self._open_fanjian_dialog),
            ("guanxing", "安排观星", "#00838f", self._open_guanxing_dialog),
            ("pick_card", "选择牌", "#ef6c00", self._open_pick_card_dialog),
            ("borrow_atk", "出肘", "#e91e63", self._play_borrow_attack),
            ("borrow_refuse", "拒绝借刀", "#795548", self._refuse_borrow_sword),
            ("weapon_accept", "发动武器", "#00897b", self._accept_weapon),
            ("weapon_refuse", "放弃", "#555", self._refuse_weapon),
            ("end_turn", "结束回合", self.style["green"], self._end_turn),
            ("rende", "仁德", self.style["shu"], self._use_rende),
            ("zhiheng", "制衡", self.style["wu"], self._use_zhiheng),
            ("zhangba", "丈八蛇矛", "#8d6e63", self._use_zhangba),
            ("discard", "弃牌", "#ff9800", self._discard_selected),
            ("target", "选目标", self.style["accent2"], self._select_target_dialog),
            ("clear_target", "清除目标", "#607d8b", self._clear_target),
        ]

        for key, text, bg, cmd in buttons:
            btn = tk.Button(self.action_frame, text=text, bg=bg,
                            fg="white", command=cmd, **btn_style)
            btn.pack(side=tk.LEFT, padx=3)
            self._bind_hover_animation(btn)
            self._action_btns[key] = btn

    def _update_button_states(self, state):
        if not hasattr(self, '_action_btns'):
            return
        pending = state.get("pending_action")
        is_my_turn = state.get("current_player_id") == self.player_id
        phase = state.get("turn_phase", "")

        pa_type = pending.get("type", "") if pending else ""
        need_dodge = pa_type == "await_dodge" and pending.get("target") == self.player_id
        need_borrow = pa_type == "await_borrow_sword" and pending.get("player") == self.player_id
        need_weapon = pa_type == "await_weapon_choice" and pending.get("player") == self.player_id
        blocking = bool(pending) and pa_type != "await_play"
        can_play = is_my_turn and phase == "出牌阶段" and not blocking

        hand = state.get("hand_cards", [])

        def head(key):
            q = (pending.get(key) or []) if pending else []
            return q[0] if q else None

        def has_card(pred):
            return any(pred(c) for c in hand)

        my_hero_name = ""
        for p in state.get("players", []):
            if p["player_id"] == self.player_id and p.get("hero"):
                my_hero_name = p["hero"].get("name", "")
                break

        need_nullify = pa_type == "await_nullify" and head("ask_queue") == self.player_id
        can_nullify = need_nullify and has_card(lambda c: c.get("kind") == "无懈可击")

        need_aoe = pa_type == "await_aoe" and head("queue") == self.player_id
        aoe_trick = (pending or {}).get("trick_name", "")
        if aoe_trick == "跑操":
            aoe_ok = lambda c: c.get("kind") == "肘" or \
                (my_hero_name == "关羽" and c.get("suit_color") == "red"
                 and c.get("kind") != "大台北")
            aoe_text = "出肘"
        else:
            aoe_ok = lambda c: c.get("kind") == "闪" or \
                (my_hero_name == "赵云" and c.get("kind") == "肘")
            aoe_text = "出闪"
        can_aoe = need_aoe and has_card(aoe_ok)

        need_duel = pa_type == "await_duel" and pending.get("current") == self.player_id
        duel_ok = lambda c: c.get("kind") == "肘" or \
            (my_hero_name == "关羽" and c.get("suit_color") == "red" and c.get("kind") != "大台北")
        can_duel = need_duel and has_card(duel_ok)

        need_peach = pa_type == "await_peach" and head("ask_queue") == self.player_id
        can_peach = need_peach and has_card(lambda c: c.get("kind") == "大台北")
        peach_dying = self._player_name(state, (pending or {}).get("dying", "")) if need_peach else ""

        need_fanjian = pa_type == "await_fanjian" and pending.get("target") == self.player_id
        need_guanxing = pa_type == "await_guanxing" and pending.get("player") == self.player_id
        need_pick = pa_type == "await_pick_card" and pending.get("player") == self.player_id

        my_hero = ""
        my_equip = {}
        for p in state.get("players", []):
            if p["player_id"] == self.player_id:
                if p.get("hero"):
                    my_hero = p["hero"].get("name", "")
                my_equip = p.get("equipment") or {}
                break

        weapon_name = (my_equip.get("weapon") or {}).get("name", "")
        hand_count = len(state.get("hand_cards", []))
        hand_limit = state.get("hand_limit", 0)
        need_discard = (is_my_turn and phase == "弃牌阶段"
                        and hand_limit > 0 and hand_count > hand_limit)

        if need_weapon:
            wn = pending.get("weapon", "武器")
            btn = self._action_btns.get("weapon_accept")
            if btn:
                try:
                    if btn.winfo_exists():
                        btn.configure(text=f"发动【{wn}】")
                except tk.TclError:
                    pass

        if need_aoe:
            btn = self._action_btns.get("aoe_play")
            if btn:
                try:
                    if btn.winfo_exists():
                        btn.configure(text=aoe_text)
                except tk.TclError:
                    pass

        if need_peach:
            self_save = (pending or {}).get("dying") == self.player_id
            btn = self._action_btns.get("peach_play")
            if btn:
                try:
                    if btn.winfo_exists():
                        btn.configure(text="自救【大台北】" if self_save
                                     else f"救 {peach_dying}")
                except tk.TclError:
                    pass

        visible = {
            "play": can_play,
            "dodge": need_dodge,
            "no_dodge": need_dodge,
            "aoe_play": can_aoe,
            "aoe_pass": need_aoe,
            "duel_play": can_duel,
            "duel_pass": need_duel,
            "peach_play": can_peach,
            "peach_pass": need_peach,
            "nullify": can_nullify,
            "nullify_pass": need_nullify,
            "fanjian": need_fanjian,
            "guanxing": need_guanxing,
            "pick_card": need_pick,
            "borrow_atk": need_borrow,
            "borrow_refuse": need_borrow,
            "weapon_accept": need_weapon,
            "weapon_refuse": need_weapon,
            "end_turn": is_my_turn and not blocking and not need_discard,
            "rende": can_play and my_hero == "刘备",
            "zhiheng": can_play and my_hero == "孙权",
            "zhangba": can_play and weapon_name == "丈八蛇矛" and hand_count >= 2,
            "discard": need_discard,
            "target": can_play,
            "clear_target": bool(self.selected_target),
        }

        order = ["play", "dodge", "no_dodge", "aoe_play", "aoe_pass",
                 "duel_play", "duel_pass", "peach_play", "peach_pass",
                 "nullify", "nullify_pass",
                 "fanjian", "guanxing", "pick_card",
                 "borrow_atk", "borrow_refuse",
                 "weapon_accept", "weapon_refuse", "end_turn", "rende", "zhiheng",
                 "zhangba", "discard", "target", "clear_target"]

        for key in order:
            btn = self._action_btns.get(key)
            if btn:
                try:
                    btn.pack_forget()
                except tk.TclError:
                    pass

        for key in order:
            if not visible.get(key, False):
                continue
            btn = self._action_btns.get(key)
            if not btn:
                continue
            try:
                if btn.winfo_exists():
                    btn.pack(side=tk.LEFT, padx=3)
            except tk.TclError:
                pass

    def _update_game_display(self):
        state = self.my_state
        if state is None and self.spectating:
            ## 观战席收不到逐人包（那张椅子上没有主人）：整块界面跟着全桌快照走。
            ## 快照里各家是明牌的手牌张数、体力、装备，正是要看的那些。
            state = self.game_state
        if not state:
            return
        if self._ui('players_inner') is None:
            return

        if self._ui('turn_info') is not None:
            phase = state.get("turn_phase", "")
            turn = state.get("turn_number", 0)
            current = state.get("current_player_id", "")
            current_name = ""
            for p in state.get("players", []):
                if p["player_id"] == current:
                    current_name = p["name"]
                    break
            brawl = state.get("brawl_mode", False)
            mode_tag = "[大乱斗] " if brawl else ""

            if current and current != self._last_turn_pid:
                self._last_turn_pid = current
                self._show_turn_banner(f"{current_name} 的回合")
                self.sound.play("turn")

            pending = state.get("pending_action")
            pending_text = ""
            if pending:
                pa_type = pending.get("type", "")
                me = self.player_id
                q_head = lambda k: ((pending.get(k) or [None])[0])
                if pa_type == "await_dodge" and pending.get("target") == me:
                    pending_text = " | ⚠ 需要出【闪】！"
                elif pa_type == "await_borrow_sword" and pending.get("player") == me:
                    victim_name = self._player_name(state, pending.get("victim"))
                    pending_text = f" | ⚠ 借刀杀人：对{victim_name}出【肘】或拒绝"
                elif pa_type == "await_play" and pending.get("player") == me:
                    pending_text = " | 你的出牌阶段"
                elif pa_type == "await_discard" and pending.get("player") == me:
                    pending_text = " | ⚠ 需要弃牌！"
                elif pa_type == "await_weapon_choice":
                    wn = pending.get("weapon", "武器")
                    pending_text = (f" | ⚠ 是否发动【{wn}】？"
                                    if pending.get("player") == me
                                    else f" | 等待【{wn}】响应")
                elif pa_type == "await_dodge":
                    pending_text = " | 等待目标出【闪】"
                elif pa_type == "await_nullify":
                    trick = pending.get("trick_name", "锦囊")
                    if not pending.get("effective", True):
                        trick = f"{trick}（已被抵消）"
                    if q_head("ask_queue") == me:
                        pending_text = f" | ⚠ 是否对【{trick}】使用【无懈可击】？"
                    else:
                        who = self._player_name(state, q_head("ask_queue"))
                        pending_text = f" | 等待 {who} 响应【无懈可击】"
                elif pa_type == "await_peach":
                    dying_name = self._player_name(state, pending.get("dying"))
                    if q_head("ask_queue") == me:
                        pending_text = f" | ⚠ {dying_name} 濒死！是否出【大台北】？"
                    else:
                        who = self._player_name(state, q_head("ask_queue"))
                        pending_text = f" | 等待 {who} 救 {dying_name}"
                elif pa_type == "await_aoe":
                    trick = pending.get("trick_name", "锦囊")
                    need = "肘" if trick == "跑操" else "闪"
                    if q_head("queue") == me:
                        pending_text = f" | ⚠ 【{trick}】：请打出【{need}】或承受伤害"
                    else:
                        who = self._player_name(state, q_head("queue"))
                        pending_text = f" | 等待 {who} 响应【{trick}】"
                elif pa_type == "await_duel":
                    if pending.get("current") == me:
                        pending_text = " | ⚠ 【垫脚】：请打出【肘】或承受伤害"
                    else:
                        who = self._player_name(state, pending.get("current"))
                        pending_text = f" | 等待 {who} 响应【垫脚】"
                elif pa_type == "await_fanjian":
                    if pending.get("target") == me:
                        pending_text = " | ⚠ 【反间】：请猜测手牌花色"
                    else:
                        pending_text = " | 等待【反间】猜花色"
                elif pa_type == "await_guanxing":
                    pending_text = (" | ⚠ 【观星】：请安排牌序"
                                    if pending.get("player") == me
                                    else " | 等待【观星】安排牌序")
                elif pa_type == "await_pick_card":
                    mode = pending.get("mode")
                    verb = "牵" if mode == "steal" else "拆"
                    if pending.get("player") == me:
                        pending_text = f" | ⚠ 请选择要{verb}的牌"
                    else:
                        pending_text = f" | 等待选择要{verb}的牌"
                elif not pending_text and state.get("turn_phase") == "弃牌阶段" \
                        and state.get("current_player_id") == me:
                    pending_text = " | ⚠ 需要弃牌！"

            if not pending and state.get("turn_phase") == "弃牌阶段" \
                    and state.get("current_player_id") == self.player_id:
                pending_text = " | ⚠ 需要弃牌！"

            self.turn_info.configure(text=f"{mode_tag}第{turn}回合 | {phase} | 当前: {current_name}{pending_text}")

        if hasattr(self, 'deck_info'):
            self.deck_info.configure(text=f"牌堆: {state.get('deck_count', 0)} | 弃牌: {state.get('discard_count', 0)}")

        if hasattr(self, 'hand_limit_label'):
            hand_count = len(state.get("hand_cards", []))
            hand_limit = state.get("hand_limit", 0)
            if hand_limit > 0:
                color = self.style["red"] if hand_count > hand_limit else "#aaa"
                self.hand_limit_label.configure(text=f"({hand_count}/{hand_limit})", fg=color)
            else:
                self.hand_limit_label.configure(text=f"({hand_count}张)")

        if hasattr(self, 'target_label'):
            if self.selected_target:
                target_name = ""
                for p in state.get("players", []):
                    if p["player_id"] == self.selected_target:
                        target_name = p["name"]
                        break
                self.target_label.configure(text=f"目标: {target_name}")
            else:
                self.target_label.configure(text="")

        self._update_players_display(state)
        self._update_hand_cards(state)
        self._update_game_log(state)
        self._update_button_states(state)
        if self.spectating:
            self._refresh_spectate_bar(state)

    def _update_players_display(self, state):
        for w in self.players_inner.winfo_children():
            w.destroy()

        kingdom_colors = {"蜀": self.style["shu"], "魏": self.style["wei"],
                          "吴": self.style["wu"], "群": self.style["qun"]}

        self._pulse_widgets = []
        self._player_frames = {}

        my_attack_range = 1
        for p in state.get("players", []):
            if p["player_id"] == self.player_id:
                w = (p.get("equipment") or {}).get("weapon") or {}
                my_attack_range = w.get("attack_range", 1) or 1
                break

        for p in state.get("players", []):
            frame = tk.Frame(self.players_inner, bg=self.style["card_bg"], pady=3)
            frame.pack(fill=tk.X, padx=5, pady=2)

            pid = p["player_id"]
            self._player_frames[pid] = frame

            is_me = p["player_id"] == self.player_id
            is_current = p["player_id"] == state.get("current_player_id")
            is_target = p["player_id"] == self.selected_target

            if is_target:
                border_color = "#ff9800"
            elif is_current:
                border_color = self.style["gold"]
            elif is_me:
                border_color = self.style["accent"]
            else:
                border_color = self.style["card_bg"]

            info_frame = tk.Frame(frame, bg=border_color, padx=2, pady=2)
            info_frame.pack(fill=tk.X)

            pname = p.get("name", "")
            click_cmd = lambda e, _pid=pid, _pname=pname: self._on_player_click(_pid, _pname)
            frame.bind("<Button-1>", click_cmd)
            info_frame.bind("<Button-1>", click_cmd)

            ## 观战的人点座位只是看，不给手型光标和悬停变色——那是「能出手」的暗示。
            if not is_me and not self.spectating:
                hover_enter = lambda e, f=frame, bc=border_color: f.configure(bg="#ff9800" if bc != "#ff9800" else bc)
                hover_leave = lambda e, f=frame, bc=border_color: f.configure(bg=self.style["card_bg"])
                frame.bind("<Enter>", hover_enter)
                frame.bind("<Leave>", hover_leave)
                info_frame.bind("<Enter>", hover_enter)
                info_frame.bind("<Leave>", hover_leave)
                frame.configure(cursor="hand2")
                info_frame.configure(cursor="hand2")

            if is_current and p.get("is_alive", True):
                self._pulse_widgets.append(info_frame)

            inner = tk.Frame(info_frame, bg=self.style["card_bg"])
            inner.pack(fill=tk.X)
            inner.bind("<Button-1>", click_cmd)

            name_text = p.get("name", "???")
            if is_me:
                name_text = f"★ {name_text}"
            hero_name = p.get("hero", {}).get("name", "???") if p.get("hero") else "???"
            kingdom = p.get("hero", {}).get("kingdom", "") if p.get("hero") else ""
            k_color = kingdom_colors.get(kingdom, self.style["text"])

            tk.Label(inner, text=name_text, font=("Microsoft YaHei", 10, "bold"),
                     fg=k_color, bg=self.style["card_bg"]).pack(side=tk.LEFT, padx=3)
            tk.Label(inner, text=hero_name, font=("Microsoft YaHei", 9),
                     fg=self.style["text"], bg=self.style["card_bg"]).pack(side=tk.LEFT, padx=3)

            hp = p.get("hp", 0)
            max_hp = p.get("max_hp", 0)
            hp_text = f"♥{hp}/{max_hp}"
            hp_color = self.style["red"] if hp <= max_hp // 3 else (self.style["gold"] if hp <= max_hp * 2 // 3 else self.style["green"])
            tk.Label(inner, text=hp_text, font=("Microsoft YaHei", 13, "bold"),
                     fg=hp_color, bg=self.style["card_bg"]).pack(side=tk.LEFT, padx=5)

            prev_hp = self._prev_hp.get(p["player_id"])
            if prev_hp is not None and hp != prev_hp and p.get("is_alive", True):
                if hp < prev_hp:
                    self.root.after(50, lambda f=frame: self._flash_damage(f))
                elif hp > prev_hp:
                    self.root.after(50, lambda f=frame: self._flash_heal(f))
            self._prev_hp[p["player_id"]] = hp

            was_alive = self._prev_alive.get(p["player_id"], True)
            if was_alive and not p.get("is_alive", True):
                self.sound.play("death")
            self._prev_alive[p["player_id"]] = p.get("is_alive", True)

            role = p.get("role")
            if role:
                role_colors = {"主公": self.style["gold"], "忠臣": self.style["green"],
                               "反贼": self.style["red"], "内奸": "#9c27b0"}
                ## 服务器把别人的身份发成 "??"：画个灰问号，
                ## 干脆不画会让人以为这一局压根没有身份。
                hidden = role == "??"
                tk.Label(inner, text="?" if hidden else role,
                         font=("Microsoft YaHei", 9, "bold"),
                         fg="#666" if hidden else role_colors.get(role, self.style["text"]),
                         bg=self.style["card_bg"]).pack(side=tk.LEFT, padx=3)

            hand_count = p.get("hand_count", 0)
            tk.Label(inner, text=f"[{hand_count}牌]", font=("Microsoft YaHei", 9),
                     fg="#888", bg=self.style["card_bg"]).pack(side=tk.LEFT, padx=3)

            if not is_me and p.get("is_alive", True) and not self.spectating:
                dist = self._seat_distance(state, pid)
                reach = "可攻击" if dist <= (my_attack_range or 1) else ""
                tk.Label(inner, text=f"距{dist}" + (f"·{reach}" if reach else ""),
                         font=("Microsoft YaHei", 8),
                         fg="#4fc3f7" if reach else "#666",
                         bg=self.style["card_bg"]).pack(side=tk.LEFT, padx=3)

            if not p.get("is_alive", True):
                tk.Label(inner, text="阵亡", font=("Microsoft YaHei", 9, "bold"),
                         fg="#666", bg=self.style["card_bg"]).pack(side=tk.RIGHT, padx=3)
            elif p.get("ai_controlled"):
                ## 这一位的主人不在了，牌由 AI 接着打——观战的人能看到「接管」的入口。
                tk.Label(inner, text="托管", font=("Microsoft YaHei", 9, "bold"),
                         fg=self.style["gold"], bg=self.style["card_bg"]).pack(side=tk.RIGHT, padx=3)
            elif pid in self._offline_players:
                tk.Label(inner, text="离线", font=("Microsoft YaHei", 9, "bold"),
                         fg="#ffab40", bg=self.style["card_bg"]).pack(side=tk.RIGHT, padx=3)

            for child in inner.winfo_children():
                child.bind("<Button-1>", click_cmd)

            equip = p.get("equipment") or {}
            slots = [
                ("weapon", "武器", "#ffb74d"),
                ("armor", "防具", "#aed581"),
                ("horse_plus", "+1马", "#90caf9"),
                ("horse_minus", "-1马", "#f48fb1"),
            ]
            eq_items = [(label, equip[key], color)
                        for key, label, color in slots if equip.get(key)]
            judge_frame = None
            if eq_items:
                eq_frame = tk.Frame(info_frame, bg=self.style["card_bg"])
                eq_frame.pack(fill=tk.X, padx=2)
                eq_frame.bind("<Button-1>", click_cmd)
                for label, eq_card, color in eq_items:
                    eq_name = eq_card.get("name", "")
                    rng = eq_card.get("attack_range", 0)
                    text = f"{label}:{eq_name}" + (f"({rng})" if rng else "")
                    lbl = tk.Label(eq_frame, text=text, font=("Microsoft YaHei", 8),
                                   fg=color, bg=self.style["card_bg"], cursor="hand2")
                    lbl.pack(side=tk.LEFT, padx=2)
                    lbl.bind("<Button-1>", lambda e, n=eq_name: self._show_equip_info(n))
                    lbl.bind("<Enter>", lambda e, l=lbl, n=eq_name: l.configure(
                        text=f"{n}：{EQUIP_DESC.get(n, '')}"))
                    lbl.bind("<Leave>", lambda e, l=lbl, t=text: l.configure(text=t))

            ## 判定区是明牌：谁头上挂着【音乐】【直升机】，下一个回合就被谁拖住，
            ## 判定时该翻什么花色心里得有数。不画出来的话，玩家只能等日志跳出来才反应过来。
            for jc in (p.get("judge_area") or []):
                if not judge_frame:
                    judge_frame = tk.Frame(info_frame, bg=self.style["card_bg"])
                    judge_frame.pack(fill=tk.X, padx=2)
                    judge_frame.bind("<Button-1>", click_cmd)
                jname = jc.get("name", "")
                jtext = f"判定:{jname}"
                jlbl = tk.Label(judge_frame, text=jtext, font=("Microsoft YaHei", 8),
                                fg=JUDGE_COLORS.get(jname, "#80cbc4"),
                                bg=self.style["card_bg"], cursor="hand2")
                jlbl.pack(side=tk.LEFT, padx=2)
                jlbl.bind("<Button-1>", lambda e, c=jc: self._show_card_info(c))
                jlbl.bind("<Enter>", lambda e, l=jlbl, n=jname: l.configure(
                    text=f"{n}：{CARD_DESC.get(n, '')}"))
                jlbl.bind("<Leave>", lambda e, l=jlbl, t=jtext: l.configure(text=t))

        self.players_inner.update_idletasks()
        self.players_canvas.configure(scrollregion=self.players_canvas.bbox("all"))

        if self._pulse_widgets:
            self._start_turn_pulse()
        else:
            self._stop_turn_pulse()

    def _show_equip_info(self, name):
        self._show_inline_msg(f"【{name}】{EQUIP_DESC.get(name, '无效果说明')}", "#80deea")

    def _show_card_info(self, card):
        name = card.get("name", "")
        desc = EQUIP_DESC.get(name) or CARD_DESC.get(name) or "无效果说明"
        rng = card.get("attack_range", 0)
        prefix = f"【{name}】" + (f"（攻击范围 {rng}）" if rng else "")
        self._show_inline_msg(f"{prefix}{desc}", "#80deea")

    def _update_hand_cards(self, state):
        for w in self.cards_inner.winfo_children():
            w.destroy()
        self._card_photos = []

        hand_cards = state.get("hand_cards", [])
        if not hand_cards:
            tk.Label(self.cards_inner, text="(无手牌)", font=("Microsoft YaHei", 10),
                     fg="#666", bg=self.style["bg"]).pack(pady=10)
            return

        cards_row = tk.Frame(self.cards_inner, bg=self.style["bg"])
        cards_row.pack(fill=tk.X)

        for i, card in enumerate(hand_cards):
            is_selected = card["card_id"] in self.selected_cards
            photo = self._get_card_photo(card, is_selected)

            card_frame = tk.Frame(cards_row, bg=self.style["bg"],
                                  width=cardart.CARD_W + 4, height=cardart.CARD_H + 4)
            card_frame.pack(side=tk.LEFT, padx=2)
            card_frame.pack_propagate(False)

            card_label = tk.Label(card_frame, image=photo, bg=self.style["bg"], bd=0)
            card_label.place(relx=0.5, rely=0.5, anchor=tk.CENTER)
            self._card_photos.append(photo)

            bind_cmd = lambda e, cid=card["card_id"]: self._toggle_card(cid)
            info_cmd = lambda e, c=card: self._show_card_info(c)
            for w_ in (card_frame, card_label):
                w_.bind("<Button-1>", bind_cmd)
                w_.bind("<Button-3>", info_cmd)
                w_.configure(cursor="hand2")
                w_.bind("<Enter>", lambda e, w=card_frame: self._card_hover(w, True))
                w_.bind("<Leave>", lambda e, w=card_frame: self._card_hover(w, False))

    def _get_card_photo(self, card, selected):
        key = (card.get("name"), card.get("suit"), card.get("number"),
               card.get("card_type"), card.get("attack_range"), bool(selected))
        photo = self._card_photo_cache.get(key)
        if photo is None:
            img = cardart.render_card_face(card, selected)
            photo = ImageTk.PhotoImage(img)
            self._card_photo_cache[key] = photo
        return photo

    def _get_card_back_photo(self, w=None, h=None):
        key = ("back", w or cardart.CARD_W, h or cardart.CARD_H)
        photo = self._card_photo_cache.get(key)
        if photo is None:
            img = cardart.render_card_back(key[1], key[2])
            photo = ImageTk.PhotoImage(img)
            self._card_photo_cache[key] = photo
        return photo

    def _card_hover(self, widget, entering):
        try:
            if not widget.winfo_exists():
                return
            if entering:
                widget.configure(highlightthickness=2,
                                 highlightbackground=self.style["gold"])
                widget.lift()
            else:
                widget.configure(highlightthickness=0)
        except tk.TclError:
            pass

    def _on_table_resize(self, event):
        self._render_table_background(event.width, event.height)

    def _render_table_background(self, w, h):
        canvas = getattr(self, "table_canvas", None)
        if canvas is None or not canvas.winfo_exists() or w < 20 or h < 20:
            return
        key = (w, h)
        if getattr(self, "_table_bg_key", None) == key and self._table_photo is not None:
            return
        img = cardart.render_table_bg(w, h)
        if img is None:
            return
        photo = ImageTk.PhotoImage(img)
        self._table_photo = photo
        self._table_bg_key = key
        if self._table_bg_id is None:
            self._table_bg_id = canvas.create_image(0, 0, anchor=tk.NW, image=photo,
                                                    tags="table_bg")
            canvas.tag_lower("table_bg")
        else:
            canvas.itemconfigure(self._table_bg_id, image=photo)

    def _show_turn_banner(self, text):
        canvas = getattr(self, "table_canvas", None)
        if canvas is None or not canvas.winfo_exists():
            return
        if self._banner_after:
            self.root.after_cancel(self._banner_after)
            self._banner_after = None
        canvas.delete("banner_rect")
        canvas.delete("banner_text")
        w = canvas.winfo_width()
        h = canvas.winfo_height()
        if w < 40 or h < 40:
            return
        cx, cy = w / 2, h / 2
        canvas.create_rectangle(cx - 200, cy - 28, cx + 200, cy + 28,
                                fill="#101018", outline=self.style["gold"],
                                width=2, tags="banner_rect")
        canvas.create_text(cx, cy, text=text, font=("Microsoft YaHei", 18, "bold"),
                           fill=self.style["gold"], tags="banner_text")

        def fade(step):
            if step > 10:
                canvas.delete("banner_rect")
                canvas.delete("banner_text")
                self._banner_after = None
                return
            self._banner_after = self.root.after(80, lambda: fade(step + 1))

        self._banner_after = self.root.after(1000, lambda: fade(0))

    def _show_victory_overlay(self, state):
        if self._victory_shown:
            return
        self._victory_shown = True

        winner_line = ""
        for entry in reversed(state.get("game_log", [])):
            if "获胜" in entry or "平局" in entry:
                winner_line = entry.strip("= ").strip()
                break

        players = state.get("players", [])
        stats = state.get("stats", {}) or {}
        my_role = ""
        my_name = ""
        for p in players:
            if p["player_id"] == self.player_id:
                my_role = p.get("role", "") or ""
                my_name = p.get("name", "")
                break
        i_won = bool(winner_line) and (
            (my_role and my_role in winner_line) or (my_name and my_name in winner_line))
        ## 观战的人既不属于赢家也不属于输家：给他中性的一屏，也别放胜/败音效。
        if not self.spectating:
            self.sound.play("win" if i_won else "lose")

        overlay = tk.Frame(self.container, bg="#0b0b12")
        overlay.place(relx=0, rely=0, relwidth=1, relheight=1)
        self._victory_overlay = overlay

        inner = tk.Frame(overlay, bg="#141420", highlightthickness=3,
                         highlightbackground=self.style["gold"])
        inner.place(relx=0.5, rely=0.5, anchor=tk.CENTER, width=760, height=560)

        title = "本局结束" if self.spectating else (
            "胜 利" if i_won else ("平 局" if "平局" in winner_line else "败 北"))
        tk.Label(inner, text=title, font=("Microsoft YaHei", 44, "bold"),
                 fg=self.style["gold"] if i_won else "#9e9e9e",
                 bg="#141420").pack(pady=(24, 2))
        tk.Label(inner, text=winner_line or "对局结束",
                 font=("Microsoft YaHei", 14), fg=self.style["text"],
                 bg="#141420").pack(pady=(0, 12))

        header = tk.Frame(inner, bg="#1c1c2c")
        header.pack(fill=tk.X, padx=30)
        for text, width in (("玩家", 12), ("武将", 10), ("身份", 8), ("状态", 8),
                            ("造成伤害", 9), ("受到伤害", 9), ("出牌", 6), ("回合", 6)):
            tk.Label(header, text=text, font=("Microsoft YaHei", 10, "bold"),
                     fg=self.style["gold"], bg="#1c1c2c", width=width,
                     anchor=tk.W).pack(side=tk.LEFT)

        body = tk.Frame(inner, bg="#141420")
        body.pack(fill=tk.BOTH, expand=True, padx=30, pady=8)
        role_colors = {"主公": self.style["gold"], "忠臣": self.style["green"],
                       "反贼": self.style["red"], "内奸": "#9c27b0"}
        for p in players:
            pid = p["player_id"]
            st = stats.get(pid, {})
            row_bg = "#22223a" if pid == self.player_id else "#181826"
            row = tk.Frame(body, bg=row_bg, pady=3)
            row.pack(fill=tk.X, pady=1)
            role = p.get("role", "") or ("-" if not state.get("brawl_mode") else "混战")
            vals = [
                (p.get("name", ""), self.style["text"], 12),
                ((p.get("hero") or {}).get("name", ""), self.style["text"], 10),
                (role, role_colors.get(role, self.style["text"]), 8),
                ("存活" if p.get("is_alive", True) else "阵亡",
                 self.style["green"] if p.get("is_alive", True) else "#777", 8),
                (str(st.get("damage_dealt", 0)), "#ff8a65", 9),
                (str(st.get("damage_taken", 0)), "#ef9a9a", 9),
                (str(st.get("cards_played", 0)), "#b39ddb", 6),
                (str(st.get("turns", 0)), "#90a4ae", 6),
            ]
            for text, fg, width in vals:
                tk.Label(row, text=text, font=("Microsoft YaHei", 10),
                         fg=fg, bg=row_bg, width=width, anchor=tk.W).pack(side=tk.LEFT)

        btn_bar = tk.Frame(inner, bg="#141420")
        btn_bar.pack(pady=(0, 20))
        close_text = ("退出观战" if self.spectating
                      else ("返回大厅" if self.online_mode else "返回主菜单"))
        close_btn = tk.Button(btn_bar, text=close_text, font=("Microsoft YaHei", 12, "bold"),
                              bg=self.style["accent2"], fg="white", relief=tk.FLAT,
                              padx=24, pady=8, command=lambda: self._close_victory(overlay))
        close_btn.pack(side=tk.LEFT, padx=8)
        self._bind_hover_animation(close_btn)

    def _close_victory(self, overlay):
        try:
            overlay.destroy()
        except tk.TclError:
            pass
        self._victory_overlay = None
        if self.spectating:
            ## 观战席不跟着下一局走：这一局看完就下场。
            self._leave_room()
        elif self.online_mode:
            self._back_to_lobby_from_game()
        else:
            self._back_to_menu_from_game()

    def _switch_log_tab(self, which):
        self._log_tab = which
        show_log = which == "log"
        for wgt, shown in ((self.game_log, show_log), (self.chat_log, not show_log),
                           (self.chat_row, not show_log)):
            try:
                if shown:
                    wgt.pack(fill=tk.X, pady=(2, 5))
                else:
                    wgt.pack_forget()
            except tk.TclError:
                pass
        self.tab_log_btn.configure(
            bg=self.style["accent2"] if show_log else self.style["card_bg"],
            font=("Microsoft YaHei", 10, "bold") if show_log else ("Microsoft YaHei", 10))
        self.tab_chat_btn.configure(
            bg=self.style["accent2"] if not show_log else self.style["card_bg"],
            font=("Microsoft YaHei", 10, "bold") if not show_log else ("Microsoft YaHei", 10))

    def _send_chat(self):
        text = self.chat_entry.get().strip()
        if not text:
            return
        self.chat_entry.delete(0, tk.END)
        if self.online_mode and self.ws:
            self._send_action({"type": "chat", "text": text})
        else:
            self.chat_log.insert(tk.END, f"{self.player_name}: {text}\n")
            self.chat_log.see(tk.END)

    def _toggle_sound(self):
        on = self.sound.toggle()
        if hasattr(self, "sound_btn"):
            self.sound_btn.configure(text="音效:开" if on else "音效:关",
                                     bg=self.style["accent2"] if on else "#555")

    def _open_volume_dialog(self):
        """出牌音与按键音分两档调：拖动即时生效，改一档存一档。"""
        dialog = self._make_dialog("音效音量", "420x240")
        rows = ((sfx.GROUP_PLAY, "出牌音效", "man", "出牌、命中、【肘】那一声“man”"),
                (sfx.GROUP_UI, "按键音效", "click", "点按钮、点牌、操作被驳回的短音"))

        for group, label, sample, hint in rows:
            head = tk.Frame(dialog, bg=self.style["bg"])
            head.pack(fill=tk.X, padx=18, pady=(12, 0))
            tk.Label(head, text=label, font=("Microsoft YaHei", 11, "bold"),
                     fg=self.style["gold"], bg=self.style["bg"]).pack(side=tk.LEFT)
            value_lbl = tk.Label(head, font=("Microsoft YaHei", 10), width=5,
                                 fg=self.style["text"], bg=self.style["bg"])
            value_lbl.pack(side=tk.RIGHT)
            preview = tk.Button(head, text="试听", font=("Microsoft YaHei", 9),
                                bg=self.style["card_bg"], fg=self.style["text"],
                                relief=tk.FLAT, bd=0, padx=9,
                                command=lambda s=sample: self.sound.play(s))
            preview.pack(side=tk.RIGHT, padx=4)
            preview.bind("<Enter>", lambda e, b=preview: b.configure(bg=self.style["accent"]))
            preview.bind("<Leave>", lambda e, b=preview: b.configure(bg=self.style["card_bg"]))

            ## 挂 variable 而不是 command：滑条拖动、程序改值走同一条路，界面其余地方也能直接读这一格。
            var = tk.IntVar(master=dialog, value=int(round(self.sound.volumes[group] * 100)))

            def on_slide(*_e, g=group, v=var, lbl=value_lbl):
                self.sound.set_volume(g, v.get() / 100.0)
                lbl.configure(text="%d%%" % int(round(self.sound.volumes[g] * 100)))
                ## 改一格存一次：这么点文件不值得再等「松手」，也免得程序被掐了就忘掉这档。
                save_sound_volumes(self.sound.volumes)

            var.trace_add("write", on_slide)
            scale = tk.Scale(dialog, from_=0, to=100, orient=tk.HORIZONTAL, showvalue=False,
                             variable=var, bg=self.style["card_selected"],
                             troughcolor=self.style["card_bg"], highlightthickness=0, bd=0,
                             width=15, sliderrelief=tk.RAISED, font=("Microsoft YaHei", 9))
            scale.pack(fill=tk.X, padx=18, pady=(2, 0))
            value_lbl.configure(text="%d%%" % int(round(self.sound.volumes[group] * 100)))

            tk.Label(dialog, text=hint, font=("Microsoft YaHei", 9), anchor=tk.W,
                     fg="#8899a6", bg=self.style["bg"]).pack(fill=tk.X, padx=20)

    def _update_game_log(self, state):
        if not hasattr(self, 'game_log'):
            return
        logs = state.get("game_log", [])
        self.game_log.delete(1.0, tk.END)
        self.game_log.tag_configure("damage", foreground="#ff5252", font=("Microsoft YaHei", 10, "bold"))
        self.game_log.tag_configure("heal", foreground="#69f0ae", font=("Microsoft YaHei", 10, "bold"))
        self.game_log.tag_configure("death", foreground="#ff1744", font=("Microsoft YaHei", 10, "bold"))
        self.game_log.tag_configure("skill", foreground="#40c4ff", font=("Microsoft YaHei", 10, "bold"))
        self.game_log.tag_configure("turn", foreground="#ffd740", font=("Microsoft YaHei", 10, "bold"))
        self.game_log.tag_configure("card", foreground="#b388ff", font=("Microsoft YaHei", 10))
        self.game_log.tag_configure("system", foreground="#888888", font=("Microsoft YaHei", 9))
        self.game_log.tag_configure("inline_msg", foreground="#ffab40", font=("Microsoft YaHei", 10, "bold"))
        self.game_log.tag_configure("equip", foreground="#00bcd4", font=("Microsoft YaHei", 10))
        self.game_log.tag_configure("weapon", foreground="#ff9800", font=("Microsoft YaHei", 10, "bold"))

        for line in logs:
            tag = "system"
            if "回合" in line or "===" in line:
                tag = "turn"
            elif "伤害" in line or "受到" in line:
                tag = "damage"
            elif "阵亡" in line or "获胜" in line:
                tag = "death"
            elif "回复" in line or "大台北" in line:
                tag = "heal"
            elif "发动" in line or "技能" in line:
                tag = "skill"
            elif "装备" in line:
                tag = "equip"
            elif "肘" in line or "闪" in line or "垫脚" in line:
                tag = "weapon"
            elif "使用" in line or "打出" in line:
                tag = "card"
            self.game_log.insert(tk.END, line + "\n", tag)
        self.game_log.see(tk.END)

    def _toggle_card(self, card_id):
        self.sound.play("click")
        if card_id in self.selected_cards:
            self.selected_cards.discard(card_id)
        else:
            self.selected_cards.add(card_id)
        if self.my_state:
            self._update_hand_cards(self.my_state)

    def _play_selected(self):
        if self._busy:
            return
        if not self.selected_cards:
            self._show_inline_msg("请先选择要出的牌")
            return

        card_id = list(self.selected_cards)[0]
        card_info = None
        state = self.my_state or self.game_state
        if state:
            for c in state.get("hand_cards", []):
                if c["card_id"] == card_id:
                    card_info = c
                    break

        card_name = card_info.get("name", "") if card_info else ""
        needs_targets = self.CARD_NEEDS_TARGET.get(card_name, 0)

        if len(self.selected_cards) > 1:
            self._show_inline_msg("一次只能出一张牌（【丈八蛇矛】请用专用按钮）")
            return

        if card_name == "闪":
            self._show_inline_msg("【闪】不能主动使用，请在被攻击时响应")
            return
        if card_name == "无懈可击":
            self._show_inline_msg("【无懈可击】需要在响应时使用")
            return

        max_targets = 1
        if card_name == "肘":
            my_equip = self._my_equipment(state)
            if (my_equip.get("weapon") or {}).get("name") == "方天画戟" \
                    and len(state.get("hand_cards", [])) == 1:
                max_targets = 3

        if needs_targets > 0:
            if needs_targets == 2:
                if not hasattr(self, '_borrow_targets') or len(self._borrow_targets) < 2:
                    self._show_inline_msg("【借刀杀人】需要选择两个目标：武器持有者和被攻击者")
                    self._select_borrow_targets(card_id)
                    return
                targets = list(self._borrow_targets)
            else:
                if not self.selected_target:
                    self._show_inline_msg(f"使用【{card_name}】需要选择目标")
                    self._select_target_for_card(card_id, max_targets)
                    return
                targets = [self.selected_target]
        else:
            targets = []

        self._debounce_action()
        self._pending_fly = card_name
        if self.online_mode:
            self._send_action({"type": "play_card", "card_id": card_id, "targets": targets})
        else:
            result = self.single_player.play_card(card_id, targets)
            self._apply_local_result(result)
            if result and result.get("success"):
                self._fly_played_card()
        self.selected_cards.clear()
        if hasattr(self, '_borrow_targets'):
            del self._borrow_targets

    def _fly_played_card(self):
        name = getattr(self, "_pending_fly", "") or ""
        self._pending_fly = ""
        if not name:
            return
        ## winsound 一次只放一路，后放的会把前一段掐掉。【肘】这声留给人语音，
        ## 飞牌的唰一声就不抢了（日志里的 man 紧跟着就到）。
        if name != "肘":
            self.sound.play("card")
        src = getattr(self, "cards_inner", None)
        dst = getattr(self, "table_canvas", None)
        if src and dst:
            self._card_fly_animation(src, dst, card_name=name)

    def _play_dodge(self):
        if self._busy:
            return
        state = self.my_state or self.game_state
        pending = state.get("pending_action") if state else None
        if not pending or pending.get("type") != "await_dodge" or pending.get("target") != self.player_id:
            self._show_inline_msg("当前不需要出【闪】")
            return
        if not self.selected_cards:
            self._show_inline_msg("请选择要出的【闪】，或点击【不出闪】")
            return
        self._debounce_action()
        card_id = list(self.selected_cards)[0]
        if self.online_mode:
            self._send_action({"type": "respond_dodge", "card_id": card_id})
        else:
            result = self.single_player.respond_dodge(card_id)
            self._apply_local_result(result)
        self.selected_cards.clear()

    def _no_dodge(self):
        if self._busy:
            return
        state = self.my_state or self.game_state
        pending = state.get("pending_action") if state else None
        if not pending or pending.get("type") != "await_dodge" or pending.get("target") != self.player_id:
            self._show_inline_msg("当前不需要响应")
            return
        self._debounce_action()
        if self.online_mode:
            self._send_action({"type": "respond_dodge", "card_id": None})
        else:
            result = self.single_player.respond_dodge(None)
            self._apply_local_result(result)

    def _play_borrow_attack(self):
        if self._busy:
            return
        state = self.my_state or self.game_state
        pending = state.get("pending_action") if state else None
        if not pending or pending.get("type") != "await_borrow_sword" or pending.get("player") != self.player_id:
            self._show_inline_msg("当前不需要响应借刀杀人")
            return
        if not self.selected_cards:
            self._show_inline_msg("请选择要出的【肘】，或点击【拒绝借刀】")
            return
        self._debounce_action()
        card_id = list(self.selected_cards)[0]
        if self.online_mode:
            self._send_action({"type": "respond_borrow_sword", "card_id": card_id})
        else:
            result = self.single_player.respond_borrow_sword(card_id)
            self._apply_local_result(result)
        self.selected_cards.clear()

    def _refuse_borrow_sword(self):
        if self._busy:
            return
        state = self.my_state or self.game_state
        pending = state.get("pending_action") if state else None
        if not pending or pending.get("type") != "await_borrow_sword" or pending.get("player") != self.player_id:
            self._show_inline_msg("当前不需要响应借刀杀人")
            return
        self._debounce_action()
        if self.online_mode:
            self._send_action({"type": "respond_borrow_sword", "card_id": None})
        else:
            result = self.single_player.respond_borrow_sword(None)
            self._apply_local_result(result)

    def _accept_weapon(self):
        self._respond_weapon_choice(True)

    def _refuse_weapon(self):
        self._respond_weapon_choice(False)

    def _respond_weapon_choice(self, accept):
        if self._busy:
            return
        state = self.my_state or self.game_state
        pending = state.get("pending_action") if state else None
        if (not pending or pending.get("type") != "await_weapon_choice"
                or pending.get("player") != self.player_id):
            self._show_inline_msg("当前不需要响应武器效果")
            return
        self._debounce_action()
        if self.online_mode:
            self._send_action({"type": "respond_weapon_choice", "accept": accept})
        else:
            result = self.single_player.respond_weapon_choice(accept)
            self._apply_local_result(result)

    def _pending_mine(self, pa_type, key):
        state = self.my_state or self.game_state
        pending = state.get("pending_action") if state else None
        if not pending or pending.get("type") != pa_type:
            return None
        if key == "head":
            return pending
        if pending.get(key) != self.player_id:
            return None
        return pending

    def _queue_head(self, pending, key):
        q = (pending.get(key) or []) if pending else []
        return q[0] if q else None

    def _dispatch(self, msg_type, payload, local_call):
        self._debounce_action()
        if self.online_mode:
            data = {"type": msg_type}
            data.update(payload)
            self._send_action(data)
        else:
            result = local_call()
            self._apply_local_result(result)

    def _play_nullify(self):
        if self._busy:
            return
        state = self.my_state or self.game_state
        pending = state.get("pending_action") if state else None
        if not pending or pending.get("type") != "await_nullify" \
                or self._queue_head(pending, "ask_queue") != self.player_id:
            self._show_inline_msg("当前不需要响应【无懈可击】")
            return
        card = next((c for c in state.get("hand_cards", [])
                     if c.get("kind") == "无懈可击"), None)
        if not card:
            self._show_inline_msg("你没有【无懈可击】", "#ef5350")
            return
        trick = pending.get("trick_name", "锦囊")
        self._show_inline_msg(f"对【{trick}】使用【无懈可击】", "#ce93d8")
        self._dispatch("respond_nullify", {"play": True, "card_id": card["card_id"]},
                       lambda: self.single_player.respond_nullify(True, card["card_id"]))
        self.selected_cards.clear()

    def _pass_nullify(self):
        if self._busy:
            return
        state = self.my_state or self.game_state
        pending = state.get("pending_action") if state else None
        if not pending or pending.get("type") != "await_nullify" \
                or self._queue_head(pending, "ask_queue") != self.player_id:
            self._show_inline_msg("当前不需要响应【无懈可击】")
            return
        self._dispatch("respond_nullify", {"play": False, "card_id": None},
                       lambda: self.single_player.respond_nullify(False, None))

    def _play_aoe(self):
        if self._busy:
            return
        state = self.my_state or self.game_state
        pending = state.get("pending_action") if state else None
        if not pending or pending.get("type") != "await_aoe" \
                or self._queue_head(pending, "queue") != self.player_id:
            self._show_inline_msg("当前不需要响应该锦囊")
            return
        if not self.selected_cards:
            trick = pending.get("trick_name", "")
            need = "肘" if trick == "跑操" else "闪"
            self._show_inline_msg(f"请选择要打出的【{need}】，或点击【不响应】")
            return
        card_id = list(self.selected_cards)[0]
        self._dispatch("respond_aoe", {"card_id": card_id},
                       lambda: self.single_player.respond_aoe(card_id))
        self.selected_cards.clear()

    def _pass_aoe(self):
        if self._busy:
            return
        state = self.my_state or self.game_state
        pending = state.get("pending_action") if state else None
        if not pending or pending.get("type") != "await_aoe" \
                or self._queue_head(pending, "queue") != self.player_id:
            self._show_inline_msg("当前不需要响应该锦囊")
            return
        self._dispatch("respond_aoe", {"card_id": None},
                       lambda: self.single_player.respond_aoe(None))

    def _peach_target_ok(self, state):
        """当前是否轮到我出【大台北】，返回 (pending, 可用的大台北 card_id)。"""
        pending = state.get("pending_action") if state else None
        if not pending or pending.get("type") != "await_peach" \
                or self._queue_head(pending, "ask_queue") != self.player_id:
            return None, None
        chosen = [cid for cid in self.selected_cards
                  if any(c.get("card_id") == cid and c.get("kind") == "大台北"
                         for c in state.get("hand_cards", []))]
        card_id = chosen[0] if chosen else next(
            (c.get("card_id") for c in state.get("hand_cards", [])
             if c.get("kind") == "大台北"), None)
        return pending, card_id

    def _play_peach(self):
        if self._busy:
            return
        state = self.my_state or self.game_state
        pending, card_id = self._peach_target_ok(state)
        if not pending:
            self._show_inline_msg("现在没有人求【大台北】")
            return
        if card_id is None:
            self._show_inline_msg("你没有【大台北】", "#ef5350")
            return
        dying_name = self._player_name(state, pending.get("dying"))
        self._show_inline_msg(f"对 {dying_name} 使用【大台北】", "#f48fb1")
        self._dispatch("respond_peach", {"play": True, "card_id": card_id},
                       lambda: self.single_player.respond_peach(True, card_id))
        self.selected_cards.clear()

    def _pass_peach(self):
        if self._busy:
            return
        state = self.my_state or self.game_state
        pending, _ = self._peach_target_ok(state)
        if not pending:
            self._show_inline_msg("现在没有人求【大台北】")
            return
        self._dispatch("respond_peach", {"play": False, "card_id": None},
                       lambda: self.single_player.respond_peach(False, None))

    def _play_duel_card(self):
        if self._busy:
            return
        state = self.my_state or self.game_state
        pending = state.get("pending_action") if state else None
        if not pending or pending.get("type") != "await_duel" \
                or pending.get("current") != self.player_id:
            self._show_inline_msg("当前不需要响应【垫脚】")
            return
        if not self.selected_cards:
            self._show_inline_msg("请选择要打出的【肘】，或点击【不出肘】")
            return
        card_id = list(self.selected_cards)[0]
        self._dispatch("respond_duel", {"card_id": card_id},
                       lambda: self.single_player.respond_duel(card_id))
        self.selected_cards.clear()

    def _pass_duel(self):
        if self._busy:
            return
        state = self.my_state or self.game_state
        pending = state.get("pending_action") if state else None
        if not pending or pending.get("type") != "await_duel" \
                or pending.get("current") != self.player_id:
            self._show_inline_msg("当前不需要响应【垫脚】")
            return
        self._dispatch("respond_duel", {"card_id": None},
                       lambda: self.single_player.respond_duel(None))

    def _make_dialog(self, title, geometry="360x300"):
        """创建带自定义标题栏的无边框对话框，返回 Toplevel（可直接 pack 子控件）。"""
        dialog = tk.Toplevel(self.root)
        dialog.overrideredirect(True)
        dialog.configure(bg=self.style["bg"], highlightthickness=2,
                         highlightbackground=self.style["gold"])
        dialog.geometry(geometry)
        dialog.transient(self.root)

        bar = tk.Frame(dialog, bg=self.style["accent2"], height=34)
        bar.pack(fill=tk.X, side=tk.TOP)
        bar.pack_propagate(False)
        tk.Label(bar, text=title, font=("Microsoft YaHei", 11, "bold"),
                 fg=self.style["gold"], bg=self.style["accent2"]).pack(side=tk.LEFT, padx=12)

        drag = {}

        def start(e):
            drag["x"] = e.x_root - dialog.winfo_x()
            drag["y"] = e.y_root - dialog.winfo_y()

        def move(e):
            dialog.geometry(f"+{e.x_root - drag.get('x', 0)}+{e.y_root - drag.get('y', 0)}")

        bar.bind("<ButtonPress-1>", start)
        bar.bind("<B1-Motion>", move)

        close = tk.Button(bar, text="✕", font=("Microsoft YaHei", 10, "bold"),
                          bg=self.style["accent2"], fg="#ff8a80", relief=tk.FLAT,
                          bd=0, padx=9, command=dialog.destroy)
        close.pack(side=tk.RIGHT)
        close.bind("<Enter>", lambda e: close.configure(bg=self.style["red"], fg="white"))
        close.bind("<Leave>", lambda e: close.configure(bg=self.style["accent2"], fg="#ff8a80"))

        dialog.update_idletasks()
        try:
            w = dialog.winfo_width() or 360
            h = dialog.winfo_height() or 300
            x = self.root.winfo_rootx() + max(0, (self.root.winfo_width() - w) // 2)
            y = self.root.winfo_rooty() + max(0, (self.root.winfo_height() - h) // 2)
            dialog.geometry(f"+{x}+{y}")
        except tk.TclError:
            pass
        dialog.grab_set()
        dialog.focus_force()
        return dialog

    def _open_fanjian_dialog(self):
        state = self.my_state or self.game_state
        pending = state.get("pending_action") if state else None
        if not pending or pending.get("type") != "await_fanjian" \
                or pending.get("target") != self.player_id:
            self._show_inline_msg("当前不需要响应【反间】")
            return
        src_name = self._player_name(state, pending.get("source"))
        dialog = self._make_dialog("反间 - 猜测花色", "320x280")
        tk.Label(dialog, text=f"{src_name} 对你发动了【反间】",
                 font=("Microsoft YaHei", 12, "bold"),
                 fg=self.style["gold"], bg=self.style["bg"]).pack(pady=(14, 4))
        tk.Label(dialog, text="猜测这张牌的花色，猜错将受到1点伤害",
                 font=("Microsoft YaHei", 10), fg="#aaa",
                 bg=self.style["bg"]).pack(pady=(0, 10))
        grid = tk.Frame(dialog, bg=self.style["bg"])
        grid.pack(pady=6)
        suits = [("♠ 黑桃", "黑桃", "#212121"), ("♥ 红桃", "红桃", "#c62828"),
                 ("♣ 梅花", "梅花", "#212121"), ("♦ 方块", "方块", "#c62828")]

        def pick(suit):
            dialog.destroy()
            self._dispatch("respond_fanjian", {"suit": suit},
                           lambda: self.single_player.respond_fanjian(suit))

        for i, (label, suit, fg) in enumerate(suits):
            b = tk.Button(grid, text=label, font=("Microsoft YaHei", 13, "bold"),
                          bg=self.style["card_bg"], fg=fg, relief=tk.SOLID,
                          bd=1, width=8, height=2, command=lambda s=suit: pick(s))
            b.grid(row=i // 2, column=i % 2, padx=8, pady=8)
            self._bind_hover_animation(b)

    def _open_guanxing_dialog(self):
        state = self.my_state or self.game_state
        pending = state.get("pending_action") if state else None
        if not pending or pending.get("type") != "await_guanxing" \
                or pending.get("player") != self.player_id:
            self._show_inline_msg("当前不需要处理【观星】")
            return
        cards = pending.get("cards") or []
        if not cards:
            self._show_inline_msg("【观星】没抓到牌面，等下一回合再试")
            return
        dialog = self._make_dialog("观星 - 安排牌序", "430x470")
        tk.Label(dialog, text=f"【观星】查看 {len(cards)} 张牌",
                 font=("Microsoft YaHei", 12, "bold"),
                 fg=self.style["gold"], bg=self.style["bg"]).pack(pady=(12, 2))
        tk.Label(dialog, text="选中的牌按顺序放回牌堆顶，其余放回牌堆底",
                 font=("Microsoft YaHei", 10), fg="#aaa",
                 bg=self.style["bg"]).pack(pady=(0, 8))

        body = tk.Frame(dialog, bg=self.style["bg"])
        body.pack(fill=tk.BOTH, expand=True, padx=14)
        tk.Label(body, text="牌堆顶（点一下置顶，再点一下取消；先点的排最上）",
                 font=("Microsoft YaHei", 10, "bold"), fg=self.style["text"],
                 bg=self.style["bg"]).pack(anchor=tk.W)
        ## MULTIPLE 而不是 EXTENDED：EXTENDED 下普通单击会把其余选中全清掉，
        ## 玩家必须按住 Ctrl 才点得动第二张——界面写的却是「点击选中，可多选」，
        ## 于是观星看着「选不了置顶牌」。exportselection 关掉，否则 Listbox 一失焦
        ## （点「确认安排」那一下）就把高亮清空，看着像挑好的牌又没了。
        lb = tk.Listbox(body, font=("Microsoft YaHei", 11), height=min(8, len(cards)),
                        bg=self.style["card_bg"], fg=self.style["text"],
                        selectbackground=self.style["accent"], relief=tk.FLAT,
                        selectmode=tk.MULTIPLE, exportselection=False)
        lb.pack(fill=tk.X, pady=(2, 8))
        for c in cards:
            lb.insert(tk.END, self._card_label(c))

        chosen_label = tk.Label(body, text="牌堆顶：（无，全部置底）",
                                font=("Microsoft YaHei", 10),
                                fg="#ffab40", bg=self.style["bg"], anchor=tk.W,
                                justify=tk.LEFT)
        chosen_label.pack(fill=tk.X)
        ## 这扇窗是 grab_set 模态的，同时只可能开一扇，所以点击顺序直接挂在 self 上：
        ## 无头自检没有真鼠标（主窗 withdraw 时 Tk 把送进这扇窗的事件全丢掉），
        ## 只能这样把「选中的牌」喂给重画那一步。
        self._guanxing = {"lb": lb, "cards": cards, "order": [], "label": chosen_label}
        lb.bind("<<ListboxSelect>>", lambda e=None: self._guanxing_repaint())

        def on_confirm():
            order = self._guanxing["order"]
            top = [cards[i]["card_id"] for i in order]
            bottom = [c["card_id"] for c in cards
                      if c["card_id"] not in top]
            dialog.destroy()
            self._dispatch("respond_guanxing", {"top_ids": top, "bottom_ids": bottom},
                           lambda: self.single_player.respond_guanxing(top, bottom))

        btns = tk.Frame(dialog, bg=self.style["bg"])
        btns.pack(pady=10)
        ok = tk.Button(btns, text="确认安排", font=("Microsoft YaHei", 11),
                       bg=self.style["accent"], fg="white", relief=tk.FLAT,
                       padx=15, command=on_confirm)
        ok.pack(side=tk.LEFT, padx=5)
        self._bind_hover_animation(ok)
        all_top = tk.Button(btns, text="全部置顶", font=("Microsoft YaHei", 11),
                            bg="#00838f", fg="white", relief=tk.FLAT, padx=12,
                            command=lambda: (lb.selection_set(0, tk.END),
                                             self._guanxing_repaint()))
        all_top.pack(side=tk.LEFT, padx=5)
        self._bind_hover_animation(all_top)

    def _guanxing_repaint(self):
        """把「现在还选中着哪些」并回置顶队列，再改写预览那一行。"""
        ui = self._guanxing
        ui["order"][:] = guanxing_top_order(ui["order"], list(ui["lb"].curselection()))
        cards = ui["cards"]
        names = " → ".join(self._card_label(cards[i]) for i in ui["order"])
        ui["label"].configure(text=f"牌堆顶：{names}" if names else "牌堆顶：（无，全部置底）")

    def _open_pick_card_dialog(self):
        state = self.my_state or self.game_state
        pending = state.get("pending_action") if state else None
        if not pending or pending.get("type") != "await_pick_card" \
                or pending.get("player") != self.player_id:
            self._show_inline_msg("当前不需要选择牌")
            return
        options = pending.get("options") or []
        if not options:
            return
        mode = pending.get("mode", "discard")
        verb = "获得" if mode == "steal" else "弃置"
        tgt = self._player_name(state, pending.get("target"))
        dialog = self._make_dialog(f"选择要{verb}的牌", "380x400")
        tk.Label(dialog, text=f"从 {tgt} 处{verb}一张牌",
                 font=("Microsoft YaHei", 12, "bold"),
                 fg=self.style["gold"], bg=self.style["bg"]).pack(pady=(12, 2))
        tk.Label(dialog, text="手牌是暗的，只能盲选；装备牌是明的",
                 font=("Microsoft YaHei", 10), fg="#aaa",
                 bg=self.style["bg"]).pack(pady=(0, 8))
        lb = tk.Listbox(dialog, font=("Microsoft YaHei", 11),
                        bg=self.style["card_bg"], fg=self.style["text"],
                        selectbackground=self.style["accent"], relief=tk.FLAT,
                        selectmode=tk.BROWSE, exportselection=False)
        lb.pack(fill=tk.BOTH, expand=True, padx=14, pady=4)
        for i, o in enumerate(options):
            if o.get("hidden"):
                lb.insert(tk.END, f"？？？ {tgt} 的一张手牌")
                lb.itemconfig(i, foreground="#90a4ae")
            else:
                lb.insert(tk.END, f"【装备】{o.get('name', '')}")
                lb.itemconfig(i, foreground="#4fc3f7")

        def on_confirm():
            sel = lb.curselection()
            if not sel:
                self._show_inline_msg("请先选择一张牌", "#ef5350")
                return
            card_id = options[sel[0]]["card_id"]
            dialog.destroy()
            self._dispatch("respond_pick_card", {"card_id": card_id},
                           lambda: self.single_player.respond_pick_card(card_id))

        lb.bind("<Double-Button-1>", lambda e: on_confirm())
        btns = tk.Frame(dialog, bg=self.style["bg"])
        btns.pack(pady=10)
        ok = tk.Button(btns, text=f"确认{verb}", font=("Microsoft YaHei", 11),
                       bg=self.style["accent"], fg="white", relief=tk.FLAT,
                       padx=15, command=on_confirm)
        ok.pack(side=tk.LEFT, padx=5)
        self._bind_hover_animation(ok)

    def _card_label(self, c):
        symbols = {"黑桃": "♠", "红桃": "♥", "梅花": "♣", "方块": "♦"}
        s = symbols.get(c.get("suit", ""), "")
        color = "红" if c.get("suit_color") == "red" else "黑"
        return f"{s}{c.get('number', '')} {c.get('name', '')}（{color}）"

    def _player_name(self, state, pid):
        for p in (state or {}).get("players", []):
            if p.get("player_id") == pid:
                return p.get("name", "")
        return ""

    def _use_zhangba(self):
        if self._busy:
            return
        state = self.my_state or self.game_state
        if not state or state.get("current_player_id") != self.player_id:
            self._show_inline_msg("还没到你的回合")
            return
        card_ids = list(self.selected_cards)
        if len(card_ids) != 2:
            self._show_inline_msg("【丈八蛇矛】请先选择两张手牌")
            return
        if self.selected_target:
            self._fire_zhangba(card_ids, [self.selected_target])
            return
        self._select_zhangba_target(card_ids)

    def _fire_zhangba(self, card_ids, targets):
        self._debounce_action()
        if self.online_mode:
            self._send_action({"type": "use_zhangba", "card_ids": card_ids, "targets": targets})
        else:
            result = self.single_player.use_zhangba(card_ids, targets)
            self._apply_local_result(result)
        self.selected_cards.clear()

    def _select_zhangba_target(self, card_ids):
        state = self.my_state or self.game_state
        if not state:
            return
        players = [p for p in state.get("players", [])
                   if p["player_id"] != self.player_id and p.get("is_alive", True)]
        if not players:
            self._show_inline_msg("没有可选的目标")
            return

        dialog = self._make_dialog("丈八蛇矛 - 选择目标", "320x350")

        tk.Label(dialog, text="【丈八蛇矛】两张牌当【肘】- 选择目标",
                 font=("Microsoft YaHei", 12, "bold"),
                 fg=self.style["gold"], bg=self.style["bg"]).pack(pady=10)

        listbox = tk.Listbox(dialog, font=("Microsoft YaHei", 11),
                             bg=self.style["card_bg"], fg=self.style["text"],
                             selectbackground=self.style["accent"], relief=tk.FLAT,
                             selectmode=tk.BROWSE, exportselection=False)
        listbox.pack(fill=tk.BOTH, expand=True, padx=15, pady=5)
        for p in players:
            hero = p.get("hero", {}).get("name", "???") if p.get("hero") else "???"
            listbox.insert(tk.END, f"{p['name']} ({hero}) ♥{p.get('hp', 0)}/{p.get('max_hp', 0)}")

        def on_confirm():
            sel = listbox.curselection()
            if not sel:
                return
            target = players[sel[0]]
            dialog.destroy()
            self._fire_zhangba(card_ids, [target["player_id"]])

        listbox.bind("<Double-Button-1>", lambda e: on_confirm())

        btn_frame = tk.Frame(dialog, bg=self.style["bg"])
        btn_frame.pack(pady=10)
        confirm_btn = tk.Button(btn_frame, text="确认", font=("Microsoft YaHei", 11),
                                bg=self.style["accent"], fg="white", relief=tk.FLAT,
                                padx=15, command=on_confirm)
        confirm_btn.pack(side=tk.LEFT, padx=5)
        self._bind_hover_animation(confirm_btn)
        cancel_btn = tk.Button(btn_frame, text="取消", font=("Microsoft YaHei", 11),
                               bg="#555", fg="white", relief=tk.FLAT, padx=15,
                               command=dialog.destroy)
        cancel_btn.pack(side=tk.LEFT, padx=5)
        self._bind_hover_animation(cancel_btn)

    def _end_turn(self):
        if self._busy:
            return
        if self.online_mode:
            self._debounce_action()
            self._send_action({"type": "end_turn"})
        else:
            self._busy = True
            self._show_loading("对手回合")
            self.root.update_idletasks()
            try:
                result = self.single_player.end_turn()
                self._apply_local_result(result)
                self.my_state = self.single_player.get_state()
                self.game_state = self.single_player.get_full_state()
                self._update_game_display()
            finally:
                self._hide_loading()

    def _use_rende(self):
        if self._busy:
            return
        state = self.my_state or self.game_state
        if not state or state.get("current_player_id") != self.player_id:
            self._show_inline_msg("不是你的回合，无法发动技能")
            return
        my_hero = ""
        for p in state.get("players", []):
            if p["player_id"] == self.player_id and p.get("hero"):
                my_hero = p["hero"].get("name", "")
                break
        if my_hero != "刘备":
            self._show_inline_msg("只有刘备才能发动【仁德】")
            return
        if not self.selected_cards:
            self._show_inline_msg("请选择要给出的牌（至少2张可回复体力）")
            return
        if not self.selected_target:
            self._show_inline_msg("请先点击左侧玩家选择目标")
            return
        self._debounce_action()
        if self.online_mode:
            self._send_action({
                "type": "use_skill",
                "skill_name": "仁德",
                "params": {"target": self.selected_target, "cards": list(self.selected_cards)}
            })
        else:
            result = self.single_player.use_skill("仁德", {"target": self.selected_target, "cards": list(self.selected_cards)})
            self._apply_local_result(result)
        self.selected_cards.clear()

    def _use_zhiheng(self):
        if self._busy:
            return
        state = self.my_state or self.game_state
        if not state or state.get("current_player_id") != self.player_id:
            self._show_inline_msg("不是你的回合，无法发动技能")
            return
        my_hero = ""
        for p in state.get("players", []):
            if p["player_id"] == self.player_id and p.get("hero"):
                my_hero = p["hero"].get("name", "")
                break
        if my_hero != "孙权":
            self._show_inline_msg("只有孙权才能发动【制衡】")
            return
        if not self.selected_cards:
            self._show_inline_msg("请选择要弃置的牌（弃几张摸几张）")
            return
        self._debounce_action()
        if self.online_mode:
            self._send_action({
                "type": "use_skill",
                "skill_name": "制衡",
                "params": {"cards": list(self.selected_cards)}
            })
        else:
            result = self.single_player.use_skill("制衡", {"cards": list(self.selected_cards)})
            self._apply_local_result(result)
        self.selected_cards.clear()

    def _discard_selected(self):
        if self._busy:
            return
        if not self.selected_cards:
            self._show_inline_msg("请选择要弃置的牌")
            return
        self._debounce_action()
        if self.online_mode:
            self._send_action({"type": "discard", "card_ids": list(self.selected_cards)})
        else:
            result = self.single_player.discard(list(self.selected_cards))
            self._apply_local_result(result)
        self.selected_cards.clear()

    def _select_target_dialog(self):
        state = self.my_state or self.game_state
        if not state:
            return
        players = [p for p in state.get("players", [])
                   if p["player_id"] != self.player_id and p.get("is_alive", True)]
        if not players:
            self._show_inline_msg("没有可选的目标")
            return

        dialog = self._make_dialog("选择目标", "300x300")

        tk.Label(dialog, text="选择目标玩家:", font=("Microsoft YaHei", 12, "bold"),
                 fg=self.style["gold"], bg=self.style["bg"]).pack(pady=10)

        listbox = tk.Listbox(dialog, font=("Microsoft YaHei", 11),
                             bg=self.style["card_bg"], fg=self.style["text"],
                             selectbackground=self.style["accent"], relief=tk.FLAT,
                             selectmode=tk.BROWSE, exportselection=False)
        listbox.pack(fill=tk.BOTH, expand=True, padx=15, pady=5)

        for p in players:
            hero = p.get("hero", {}).get("name", "???") if p.get("hero") else "???"
            listbox.insert(tk.END, f"{p['name']} ({hero}) ♥{p.get('hp', 0)}")

        def on_select():
            sel = listbox.curselection()
            if sel:
                self.selected_target = players[sel[0]]["player_id"]
                target_name = players[sel[0]]["name"]
                self._show_inline_msg(f"已选择目标：{target_name}", "#ff9800")
                if hasattr(self, 'target_label'):
                    self.target_label.configure(text=f"目标: {target_name}")
                if self.my_state:
                    self._update_players_display(self.my_state)
            dialog.destroy()

        btn_frame = tk.Frame(dialog, bg=self.style["bg"])
        btn_frame.pack(pady=10)

        confirm_btn = tk.Button(btn_frame, text="确认", font=("Microsoft YaHei", 11),
                  bg=self.style["accent"], fg="white", relief=tk.FLAT,
                  command=on_select)
        confirm_btn.pack(side=tk.LEFT, padx=5)
        self._bind_hover_animation(confirm_btn)

        cancel_btn = tk.Button(btn_frame, text="取消", font=("Microsoft YaHei", 11),
                  bg="#666", fg="white", relief=tk.FLAT,
                  command=dialog.destroy)
        cancel_btn.pack(side=tk.LEFT, padx=5)
        self._bind_hover_animation(cancel_btn)

    def _clear_target(self):
        if self.selected_target:
            self._show_inline_msg("已清除目标")
        self.selected_target = None
        if hasattr(self, 'target_label'):
            self.target_label.configure(text="")
        if self.my_state:
            self._update_players_display(self.my_state)

    def _on_player_click(self, player_id, player_name):
        if self.spectating:
            ## 观战席不出牌，点座位只是看，不进入选目标那套流程。
            return
        if player_id == self.player_id:
            return
        if self.selected_target == player_id:
            self.selected_target = None
            self._show_inline_msg(f"已取消选择目标")
        else:
            self.selected_target = player_id
            self._show_inline_msg(f"已选择目标：{player_name}", "#ff9800")
            if hasattr(self, '_player_frames') and player_id in self._player_frames:
                self.root.after(50, lambda: self._flash_target(self._player_frames[player_id]))
        if hasattr(self, 'target_label'):
            if self.selected_target:
                self.target_label.configure(text=f"目标: {player_name}")
            else:
                self.target_label.configure(text="")
        if self.my_state:
            self._update_players_display(self.my_state)

    def _show_inline_msg(self, text, color=None):
        box = self._ui('game_log')
        if box is None:
            ## 大厅页没有桌面上的日志框，那一页的话只说在公屏里：
            ## 直接 return 等于什么也没讲，玩家只会以为按钮坏了。
            box = self._ui('lobby_chat')
            if box is None:
                return
            box.insert(tk.END, "[系统] %s\n" % text)
            box.see(tk.END)
            return
        color = color or "#ffab40"
        box.insert(tk.END, f"» {text}\n", "inline_msg")
        box.tag_configure("inline_msg", foreground=color)
        box.see(tk.END)

    def _my_equipment(self, state=None):
        state = state or self.my_state or self.game_state
        if not state:
            return {}
        for p in state.get("players", []):
            if p.get("player_id") == self.player_id:
                return p.get("equipment") or {}
        return {}

    def _seat_distance(self, state, target_id):
        alive_ids = [p["player_id"] for p in state.get("players", [])
                     if p.get("is_alive", True)]
        if self.player_id not in alive_ids or target_id not in alive_ids:
            return 1
        my_idx = alive_ids.index(self.player_id)
        t_idx = alive_ids.index(target_id)
        n = len(alive_ids)
        dist = min((t_idx - my_idx) % n, (my_idx - t_idx) % n)
        my_eq = self._my_equipment(state)
        if my_eq.get("horse_minus"):
            dist -= 1
        for p in state.get("players", []):
            if p.get("player_id") == target_id and (p.get("equipment") or {}).get("horse_plus"):
                dist += 1
                break
        return max(1, dist)

    def _target_validity(self, state, card_dict, p):
        """客户端预判目标是否合法，返回 (ok, reason)。与引擎校验保持一致。"""
        if not p.get("is_alive", True):
            return False, "已阵亡"
        if p.get("player_id") == self.player_id:
            return False, "不能选自己"
        card_dict = card_dict or {}
        kind = card_dict.get("kind", "")
        my_eq = self._my_equipment(state)
        weapon = (my_eq.get("weapon") or {}).get("name", "")
        t_eq = p.get("equipment") or {}
        armor = (t_eq.get("armor") or {}).get("name", "")
        hero = (p.get("hero") or {}).get("name", "")
        hand = p.get("hand_count", 0)
        has_cards = hand > 0 or any(t_eq.get(k) for k in
                                    ("weapon", "armor", "horse_plus", "horse_minus"))
        dist = self._seat_distance(state, p["player_id"])

        if kind == "肘":
            rng = (my_eq.get("weapon") or {}).get("attack_range", 1) or 1
            if dist > rng:
                return False, f"距离{dist}＞范围{rng}"
            if hero == "诸葛亮" and hand == 0:
                return False, "空城"
            if weapon != "青釭剑":
                if armor == "藤甲" and weapon != "朱雀羽扇":
                    return False, "藤甲免疫"
                if armor == "仁王盾" and card_dict.get("suit_color") == "black":
                    return False, "仁王盾免疫黑肘"
        elif kind == "垫脚":
            if hero == "诸葛亮" and hand == 0:
                return False, "空城"
        elif kind == "融侨楼废墟":
            if dist > 1:
                return False, f"距离{dist}＞1"
            if not has_cards:
                return False, "无牌可牵"
        elif kind == "小测":
            if not has_cards:
                return False, "无牌可拆"
        return True, ""

    def _pick_row_and_confirm(self, listbox, count, y, on_confirm):
        """双击某一行直接出牌。MULTIPLE 下 Tk 已经把那一行翻了两个来回（等于没选中），
        所以按鼠标 y 认出那一行、钉成唯一选中，再交给确认。nearest 是 Tk 的活，自检直接喂行号。"""
        row = listbox.nearest(y)
        if 0 <= row < count:
            listbox.selection_clear(0, tk.END)
            listbox.selection_set(row)
        on_confirm()

    def _select_target_for_card(self, card_id, max_targets=1):
        state = self.my_state or self.game_state
        if not state:
            return
        players = [p for p in state.get("players", [])
                   if p["player_id"] != self.player_id and p.get("is_alive", True)]
        if not players:
            self._show_inline_msg("没有可选的目标")
            return

        dialog = self._make_dialog("选择目标", "440x360")

        card_name = ""
        for c in (self.my_state or {}).get("hand_cards", []):
            if c["card_id"] == card_id:
                card_name = c.get("name", "")
                break
        title = f"使用【{card_name}】- 选择目标"
        if max_targets > 1:
            title += f"（最多{max_targets}个）"
        tk.Label(dialog, text=title, font=("Microsoft YaHei", 12, "bold"),
                 fg=self.style["gold"], bg=self.style["bg"]).pack(pady=10)

        ## MULTIPLE 而不是默认的 EXTENDED：EXTENDED 下普通单击会把其余选中全清掉，
        ## 必须按住 Ctrl 才点得动第二个，看着就像「选不了目标」（观星那回是同一个毛病）。
        ## exportselection 关掉，否则焦点一移到「确认出牌」按钮上，高亮就被清空。
        listbox = tk.Listbox(dialog, font=("Microsoft YaHei", 11),
                             bg=self.style["card_bg"], fg=self.style["text"],
                             selectbackground=self.style["accent"], relief=tk.FLAT,
                             exportselection=False,
                             selectmode=tk.MULTIPLE if max_targets > 1 else tk.BROWSE)
        listbox.pack(fill=tk.BOTH, expand=True, padx=15, pady=5)

        card_dict = None
        for c in (self.my_state or {}).get("hand_cards", []):
            if c["card_id"] == card_id:
                card_dict = c
                break
        validity = [self._target_validity(state, card_dict, p) for p in players]

        for i, p in enumerate(players):
            hero = p.get("hero", {}).get("name", "???") if p.get("hero") else "???"
            hp = p.get("hp", 0)
            max_hp = p.get("max_hp", 0)
            hand = p.get("hand_count", 0)
            ok, reason = validity[i]
            line = f"{p['name']} ({hero})  ♥{hp}/{max_hp}  手牌:{hand}"
            if not ok:
                line += f"   ✕{reason}"
            listbox.insert(tk.END, line)
            if not ok:
                listbox.itemconfigure(i, fg="#666")
            elif max_hp > 0 and hp <= max_hp // 3:
                listbox.itemconfigure(i, fg="#ff8a80")
            elif max_hp > 0 and hp <= max_hp * 2 // 3:
                listbox.itemconfigure(i, fg="#ffd54f")
            else:
                listbox.itemconfigure(i, fg="#a5d6a7")

        def on_confirm():
            sel = list(listbox.curselection())
            if not sel:
                return
            if len(sel) > max_targets:
                ## 以前这里是静默截断前 N 个（按座位序，不是玩家挑的那个序），
                ## 玩家会以为多点的那位也挨了刀。现在让他自己取消一个。
                self._show_inline_msg(f"最多选 {max_targets} 个目标，已选 {len(sel)} 个，请再点一下取消多余的",
                                      "#ffd54f")
                return
            bad = [i for i in sel if not validity[i][0]]
            if bad:
                names = "、".join(players[i]["name"] for i in bad)
                reason = validity[bad[0]][1]
                self._show_inline_msg(f"无法选择 {names}：{reason}", "#ef5350")
                return
            chosen = [players[i] for i in sel]
            targets = [p["player_id"] for p in chosen]
            self.selected_target = targets[0]
            if hasattr(self, 'target_label'):
                self.target_label.configure(text=f"目标: {'、'.join(p['name'] for p in chosen)}")
            dialog.destroy()
            self._debounce_action()
            if self.online_mode:
                self._send_action({"type": "play_card", "card_id": card_id, "targets": targets})
            else:
                result = self.single_player.play_card(card_id, targets)
                self._apply_local_result(result)
            self.selected_cards.clear()

        def on_double(e):
            ## MULTIPLE 下一次双击会把同一行翻两下（选中又翻回未选中），
            ## 于是「双击直接出牌」会变成选空。这里按鼠标那一行钉成唯一目标再确认。
            self._pick_row_and_confirm(listbox, len(players), e.y, on_confirm)
        listbox.bind("<Double-Button-1>", on_double)

        btn_frame = tk.Frame(dialog, bg=self.style["bg"])
        btn_frame.pack(pady=10)
        confirm_btn = tk.Button(btn_frame, text="确认出牌", font=("Microsoft YaHei", 11),
                  bg=self.style["accent"], fg="white", relief=tk.FLAT, padx=15,
                  command=on_confirm)
        confirm_btn.pack(side=tk.LEFT, padx=5)
        self._bind_hover_animation(confirm_btn)
        cancel_btn = tk.Button(btn_frame, text="取消", font=("Microsoft YaHei", 11),
                  bg="#555", fg="white", relief=tk.FLAT, padx=15,
                  command=dialog.destroy)
        cancel_btn.pack(side=tk.LEFT, padx=5)
        self._bind_hover_animation(cancel_btn)

    def _select_borrow_targets(self, card_id):
        state = self.my_state or self.game_state
        if not state:
            return
        players = [p for p in state.get("players", [])
                   if p["player_id"] != self.player_id and p.get("is_alive", True)]
        weapon_holders = [p for p in players if p.get("equipment", {}).get("weapon")]
        if not weapon_holders:
            self._show_inline_msg("没有玩家装备了武器")
            return

        dialog = self._make_dialog("借刀杀人 - 选择目标", "400x450")

        tk.Label(dialog, text="【借刀杀人】选择两个目标", font=("Microsoft YaHei", 12, "bold"),
                 fg=self.style["gold"], bg=self.style["bg"]).pack(pady=5)
        tk.Label(dialog, text="1. 武器持有者  2. 被攻击者", font=("Microsoft YaHei", 10),
                 fg="#aaa", bg=self.style["bg"]).pack(pady=(0, 5))

        tk.Label(dialog, text="选择武器持有者:", font=("Microsoft YaHei", 10, "bold"),
                 fg=self.style["text"], bg=self.style["bg"]).pack(anchor=tk.W, padx=15)
        holder_list = tk.Listbox(dialog, font=("Microsoft YaHei", 10), height=5,
                             bg=self.style["card_bg"], fg=self.style["text"],
                             selectbackground=self.style["accent"], relief=tk.FLAT,
                             selectmode=tk.BROWSE, exportselection=False)
        holder_list.pack(fill=tk.X, padx=15, pady=(0, 5))
        for p in weapon_holders:
            wname = p["equipment"]["weapon"]["name"]
            holder_list.insert(tk.END, f"{p['name']} - 武器:{wname}")

        tk.Label(dialog, text="选择被攻击者:", font=("Microsoft YaHei", 10, "bold"),
                 fg=self.style["text"], bg=self.style["bg"]).pack(anchor=tk.W, padx=15)
        victim_list = tk.Listbox(dialog, font=("Microsoft YaHei", 10), height=5,
                             bg=self.style["card_bg"], fg=self.style["text"],
                             selectbackground=self.style["accent"], relief=tk.FLAT,
                             selectmode=tk.BROWSE, exportselection=False)
        victim_list.pack(fill=tk.X, padx=15, pady=(0, 5))
        for p in players:
            hero = p.get("hero", {}).get("name", "???") if p.get("hero") else "???"
            victim_list.insert(tk.END, f"{p['name']} ({hero}) ♥{p.get('hp', 0)}")

        def on_confirm():
            h_sel = holder_list.curselection()
            v_sel = victim_list.curselection()
            if not h_sel or not v_sel:
                self._show_inline_msg("请选择两个目标")
                return
            holder = weapon_holders[h_sel[0]]
            victim = players[v_sel[0]]
            if holder["player_id"] == victim["player_id"]:
                self._show_inline_msg("武器持有者不能攻击自己")
                return
            dialog.destroy()
            self._debounce_action()
            targets = [holder["player_id"], victim["player_id"]]
            if self.online_mode:
                self._send_action({"type": "play_card", "card_id": card_id, "targets": targets})
            else:
                result = self.single_player.play_card(card_id, targets)
                self._apply_local_result(result)
            self.selected_cards.clear()

        btn_frame = tk.Frame(dialog, bg=self.style["bg"])
        btn_frame.pack(pady=10)
        confirm_btn = tk.Button(btn_frame, text="确认出牌", font=("Microsoft YaHei", 11),
                  bg=self.style["accent"], fg="white", relief=tk.FLAT, padx=15,
                  command=on_confirm)
        confirm_btn.pack(side=tk.LEFT, padx=5)
        self._bind_hover_animation(confirm_btn)
        cancel_btn = tk.Button(btn_frame, text="取消", font=("Microsoft YaHei", 11),
                  bg="#555", fg="white", relief=tk.FLAT, padx=15,
                  command=dialog.destroy)
        cancel_btn.pack(side=tk.LEFT, padx=5)
        self._bind_hover_animation(cancel_btn)

    def _apply_local_result(self, result):
        if result and result.get("message"):
            if result.get("success"):
                self._show_inline_msg(result["message"], "#69f0ae")
            else:
                self._show_inline_msg(result["message"], "#ff5252")

        # 触发特效动画
        if result and result.get("success") and not self.online_mode and self.single_player:
            msg = result.get("message", "")
            state = self.single_player.get_full_state()

            # 伤害动画
            if "受到" in msg and "点伤害" in msg:
                import re
                match = re.search(r'(\S+?)\s*受到\s*(\d+)\s*点伤害', msg)
                if match:
                    target_name = match.group(1)
                    amount = int(match.group(2))
                    for p in state.get("players", []):
                        if p.get("name") == target_name:
                            self._show_damage_number(p["player_id"], amount, is_heal=False)
                            if hasattr(self, '_player_frames') and p["player_id"] in self._player_frames:
                                self._shake_widget(self._player_frames[p["player_id"]], intensity=8)
                            break

            # 治疗动画
            elif "回复" in msg and "点体力" in msg:
                import re
                match = re.search(r'(\S+?)\s*回复\s*(\d+)\s*点体力', msg)
                if match:
                    target_name = match.group(1)
                    amount = int(match.group(2))
                    for p in state.get("players", []):
                        if p.get("name") == target_name:
                            self._show_damage_number(p["player_id"], amount, is_heal=True)
                            break

            # 装备动画
            elif "装备了" in msg:
                import re
                match = re.search(r'(\S+?)\s*装备了【(.+?)】', msg)
                if match:
                    player_name = match.group(1)
                    equip_name = match.group(2)
                    for p in state.get("players", []):
                        if p.get("name") == player_name:
                            self._show_skill_effect(f"装备 {equip_name}", "#00bcd4")
                            break

            # 技能动画
            elif "发动" in msg and "】" in msg:
                import re
                match = re.search(r'(\S+?)\s*发动【(.+?)】', msg)
                if match:
                    skill_name = match.group(2)
                    self._show_skill_effect(f"【{skill_name}】", "#ffd700")

            self._last_attack_msg = msg

        if not self.online_mode and self.single_player:
            self.my_state = self.single_player.get_state()
            self.game_state = self.single_player.get_full_state()
            self._update_game_display()
            self._check_log_animations()
            if getattr(self, '_last_attack_msg', "") and "使用了【肘】" in self._last_attack_msg:
                self._check_continue_attack(self.my_state)
                self._last_attack_msg = ""
            if self.game_state.get("phase") == "finished" and not self._victory_shown:
                self._show_victory_overlay(self.game_state)

    def _check_continue_attack(self, state):
        """检查是否可以继续出肘并显示提醒"""
        if not state:
            return

        # 获取当前玩家信息
        current_pid = state.get("current_player_id")
        if current_pid != self.player_id:
            return

        # 检查手牌中是否还有肘
        hand_cards = state.get("hand_cards", [])
        has_attack = any(c.get("kind") == "肘" or c.get("name") == "肘" for c in hand_cards)

        # 检查装备的武器
        my_equip = self._my_equipment(state)
        weapon = my_equip.get("weapon", {})
        weapon_name = weapon.get("name", "") if weapon else ""

        # 检查是否有允许连续出肘的武器效果
        can_continue = False
        reason = ""

        # 青龙偃月刀：肘被闪后可以继续出肘
        if weapon_name == "青龙偃月刀":
            # 检查是否有肘被闪的 pending
            pending = state.get("pending_action", {})
            if pending.get("type") == "await_dodge" and pending.get("attacker") == self.player_id:
                can_continue = True
                reason = "【青龙偃月刀】：肘被闪后可继续出肘"

        # 贯石斧：可以强制命中（但需要弃牌）
        elif weapon_name == "贯石斧":
            pending = state.get("pending_action", {})
            if pending.get("type") == "await_dodge" and pending.get("attacker") == self.player_id:
                if len(hand_cards) >= 2:
                    can_continue = True
                    reason = "【贯石斧】：可弃2张牌强制命中"

        # 诸葛连弩：可以无限出肘（但规则已改为每回合限一次）
        # elif weapon_name == "诸葛连弩":
        #     can_continue = True
        #     reason = "【诸葛连弩】：可无限出肘"

        # 张飞咆哮：可以无限出肘（但规则已改为每回合限一次）
        # my_hero = ""
        # for p in state.get("players", []):
        #     if p.get("player_id") == self.player_id and p.get("hero"):
        #         my_hero = p["hero"].get("name", "")
        # if my_hero == "张飞":
        #     can_continue = True
        #     reason = "【咆哮】：可无限出肘"

        # 显示提醒
        if has_attack and can_continue:
            self._show_inline_msg(f"可以继续出肘！{reason}", "#ff9800")
        elif has_attack and not can_continue:
            self._show_inline_msg("本回合已出过肘", "#888")

    def _fresh_log_lines(self, logs):
        """返回这一帧里「新出现」的日志行。

        服务器只回传最近 20 条，日志是个滑动窗口，用条数当下标在窗口装满后就永久失效
        （动画和音效就此哑掉）。改成拿上一窗口的尾部去对这一窗口的头部，
        重叠之后的行才是新写的。第一个窗口只当地基，不补演历史。
        """
        prev = getattr(self, "_prev_log_lines", None) or []
        self._prev_log_lines = list(logs)
        if not prev:
            return []
        for k in range(min(len(prev), len(logs)), 0, -1):
            if prev[len(prev) - k:] == logs[:k]:
                return list(logs[k:])
        return list(logs)

    def _check_log_animations(self):
        """检查游戏日志触发摸牌等动画、出【肘】配音"""
        state = self.my_state or self.game_state
        if not state:
            return

        heard_attack = False
        for line in self._fresh_log_lines(state.get("game_log", [])):
            # 有人打出一张【肘】：这一声只跟着真正的那条日志，不跟「拒绝出【肘】」这类结果行。
            # 一帧里挤了好几行（机器人连打）也只喊一声——winsound 一次只放一路，
            # 连着放等于把语音从头截断重放。
            if not heard_attack and is_attack_play_line(line):
                self.sound.play("man")
                heard_attack = True

            # 摸牌动画
            if "摸了" in line and "张牌" in line:
                match = re.search(r'(\S+?)\s*摸了\s*(\d+)\s*张牌', line)
                if match:
                    player_name = match.group(1)
                    count = int(match.group(2))
                    for p in state.get("players", []):
                        if p.get("name") == player_name:
                            for j in range(count):
                                self.root.after(j * 200, lambda pid=p["player_id"]: self._show_damage_number(pid, 1, is_heal=True))
                            break

    def _send_action(self, data):
        if self.ws:
            asyncio.run_coroutine_threadsafe(
                self.ws.send(json.dumps(data)),
                self.loop
            )

    def run(self):
        self.root.mainloop()


if __name__ == "__main__":
    import sys
    client = GameClient()
    if len(sys.argv) > 1:
        client._cmd_server_addr = sys.argv[1]
    client.run()
