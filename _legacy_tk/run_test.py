"""
山鸡杀 - 完整测试启动器
启动服务器 + 创建房间 + 添加机器人 + GUI客户端
"""

import asyncio
import json
import subprocess
import sys
import os
import time
import websockets


async def test_client(port, room_name):
    uri = f"ws://localhost:{port}"
    try:
        async with websockets.connect(uri) as ws:
            await ws.send(json.dumps({
                "type": "join_room",
                "room_name": room_name,
                "player_name": "测试玩家",
            }))
            resp = json.loads(await ws.recv())
            print(f"[测试] 已加入房间: {resp.get('room_name', '?')}")

            msg_count = 0
            while True:
                msg = json.loads(await ws.recv())
                msg_count += 1
                t = msg.get("type", "")
                if t == "game_started":
                    print(f"[测试] 游戏开始！模式: {msg.get('mode_text', '?')}")
                    break
                if t == "error":
                    print(f"[测试] 错误: {msg.get('message', '?')}")
                    break
                if msg_count > 50:
                    break
    except Exception as e:
        print(f"[测试] 错误: {e}")


async def start_server_and_setup(port=9001):
    from server import GameServer

    server = GameServer(port=port)
    print(f"[服务器] 启动中...")
    ws_server = await websockets.serve(server.handle_client, server.host, port)
    print(f"[服务器] 启动在端口 {port}")

    uri = f"ws://localhost:{port}"
    ws = await websockets.connect(uri)

    await ws.send(json.dumps({
        "type": "create_room",
        "name": "测试房间",
        "player_name": "房主",
    }))
    resp = json.loads(await ws.recv())
    print(f"[服务器] 房间已创建: {resp.get('room_name', '?')}")
    player_id = resp.get("player_id", "")

    for i in range(3):
        await ws.send(json.dumps({"type": "add_bot"}))
        resp = json.loads(await ws.recv())
        print(f"[服务器] 机器人已添加 ({i+1}/3)")
        await asyncio.sleep(0.3)

    await ws.send(json.dumps({"type": "start_game"}))
    resp = json.loads(await ws.recv())
    if resp.get("type") == "game_started":
        print(f"[服务器] 游戏开始！模式: {resp.get('mode_text', '?')}")
    else:
        print(f"[服务器] 开始游戏响应: {resp}")

    await ws.close()
    return server, ws_server


def main():
    import random
    port = random.randint(10000, 60000)
    print("=" * 50)
    print("  山鸡杀 - 完整测试")
    print("=" * 50)

    loop = asyncio.new_event_loop()
    asyncio.set_event_loop(loop)

    server, ws_server = loop.run_until_complete(start_server_and_setup(port))

    print(f"\n[启动] 客户端 GUI (连接到 localhost:{port})")
    print("[提示] 输入房间名 '测试房间' 加入\n")

    client_proc = subprocess.Popen([sys.executable, "client.py", f"localhost:{port}"])

    try:
        client_proc.wait()
    except KeyboardInterrupt:
        print("\n[关闭] 正在停止...")
    finally:
        client_proc.terminate()
        server.running = False
        ws_server.close()
        loop.run_until_complete(ws_server.wait_closed())
        loop.close()


if __name__ == "__main__":
    os.chdir(os.path.dirname(os.path.abspath(__file__)))
    main()
