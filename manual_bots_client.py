"""
山鸡杀 - 手挂假玩家的小工具（不是测试套件）

它发的是多房间改造前的 `join` 协议，服务器只会回一句错误，然后这里就一直在
recv 上等；而且写死 8765，会把真人房间挤进来。以前它叫 test_bots.py，
`python -X utf8 test_*.py` 一起捞走时把整轮回归钉死，所以改名叫 manual_ 前缀。
真要看协议：test_online_peach.py 和 roles_probe.py。
"""

import asyncio
import json
import sys
import websockets


async def bot_client(name, port):
    uri = f"ws://localhost:{port}"
    try:
        async with websockets.connect(uri) as ws:
            await ws.send(json.dumps({"type": "join", "name": name}))
            print(f"[{name}] 已连接")

            while True:
                msg = json.loads(await ws.recv())
                msg_type = msg.get("type", "")

                if msg_type == "joined":
                    print(f"[{name}] 加入成功 (ID: {msg['player_id']})")
                elif msg_type == "player_joined":
                    print(f"[{name}] 看到新玩家加入，当前 {msg['count']} 人")
                elif msg_type == "game_started":
                    print(f"[{name}] 游戏开始！")
                elif msg_type == "game_state":
                    pass
                elif msg_type == "your_state":
                    hand = msg["data"].get("hand_cards", [])
                    print(f"[{name}] 手牌: {len(hand)} 张")
                elif msg_type == "player_left":
                    print(f"[{name}] 有玩家离开")

    except Exception as e:
        print(f"[{name}] 错误: {e}")


async def main():
    port = 8765
    bots = ["机器人A", "机器人B", "机器人C"]
    tasks = [bot_client(name, port) for name in bots]
    await asyncio.gather(*tasks)


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        print("\n机器人已退出")
