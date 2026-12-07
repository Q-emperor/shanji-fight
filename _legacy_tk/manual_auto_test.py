"""
山鸡杀 - 旧的 GUI 自动化（改造前的协议，已经跑不起来，仅作存档）

它按单房间时代的 `join` 加入，`server.clients` 这个属性也早没了；
更糟的是它会 FindWindow 抓「山鸡杀」窗口、SetCursorPos + mouse_event 替你点鼠标、
ImageGrab 截全屏。以前它叫 auto_test.py，改名 manual_ 前缀是为了不让批量回归
把用户的鼠标抢走。要做端到端自检请走 test_*.py 那几套 + roles_probe.py。
"""

import asyncio
import json
import random
import subprocess
import sys
import os
import time
import websockets
from PIL import ImageGrab


async def bot_client(name, port, ready_event):
    """机器人客户端"""
    uri = f"ws://localhost:{port}"
    try:
        async with websockets.connect(uri) as ws:
            await ws.send(json.dumps({"type": "join", "name": name}))
            resp = json.loads(await ws.recv())
            print(f"[{name}] 已加入 (ID: {resp['player_id']})")
            ready_event.set()

            while True:
                msg = json.loads(await ws.recv())
                if msg["type"] == "game_started":
                    print(f"[{name}] 游戏开始！")
    except Exception as e:
        print(f"[{name}] 错误: {e}")


async def start_server_and_bots(port=9001):
    """启动服务器和机器人"""
    from server import GameServer

    server = GameServer(port=port)
    
    print(f"[服务器] 启动中...")
    ws_server = await websockets.serve(server.handle_client, server.host, port)
    print(f"[服务器] 启动在端口 {port}")

    bots_ready = [asyncio.Event() for _ in range(3)]
    bot_names = ["机器人A", "机器人B", "机器人C"]

    bot_tasks = []
    for i, name in enumerate(bot_names):
        task = asyncio.create_task(bot_client(name, port, bots_ready[i]))
        bot_tasks.append(task)
        await asyncio.sleep(0.5)
        try:
            await asyncio.wait_for(bots_ready[i].wait(), timeout=5)
            print(f"[服务器] {name} 已连接")
        except asyncio.TimeoutError:
            print(f"[服务器] {name} 连接超时")

    print(f"[服务器] {len(server.clients)} 个机器人已连接")
    return server, ws_server, bot_tasks


def take_screenshot(filename="game_screenshot.png"):
    """截取屏幕"""
    try:
        img = ImageGrab.grab()
        img.save(filename)
        print(f"[截图] 已保存到 {filename}")
        return True
    except Exception as e:
        print(f"[截图] 失败: {e}")
        return False


def main():
    import random
    port = random.randint(10000, 60000)
    print("=" * 50)
    print("  山鸡杀 - 自动测试")
    print("=" * 50)

    loop = asyncio.new_event_loop()
    asyncio.set_event_loop(loop)

    server, ws_server, bot_tasks = loop.run_until_complete(start_server_and_bots(port))

    print(f"\n[启动] 客户端 GUI (连接到 localhost:{port})")

    # 启动客户端
    client_proc = subprocess.Popen([sys.executable, "client.py", f"localhost:{port}"])

    # 等待客户端启动
    print("[等待] 客户端启动中...")
    time.sleep(3)

    # 自动点击"加入游戏"按钮
    print("[自动] 点击加入游戏...")
    import ctypes
    from ctypes import wintypes
    
    user32 = ctypes.windll.user32
    hwnd = user32.FindWindowW(None, '山鸡杀')
    if hwnd:
        rect = wintypes.RECT()
        user32.GetWindowRect(hwnd, ctypes.byref(rect))
        
        # 点击"加入游戏"按钮 (大约位置)
        x = rect.left + 700
        y = rect.top + 520
        user32.SetForegroundWindow(hwnd)
        time.sleep(0.5)
        user32.SetCursorPos(x, y)
        time.sleep(0.2)
        user32.mouse_event(0x0002 | 0x0004, 0, 0, 0, 0)
        print(f"[自动] 已点击 ({x}, {y})")
        
        # 等待进入大厅
        time.sleep(2)
        
        # 点击"开始游戏"按钮
        print("[自动] 点击开始游戏...")
        hwnd = user32.FindWindowW(None, '山鸡杀')
        if hwnd:
            user32.GetWindowRect(hwnd, ctypes.byref(rect))
            # "开始游戏"按钮大约位置
            x = rect.left + 150
            y = rect.top + 380
            user32.SetCursorPos(x, y)
            time.sleep(0.2)
            user32.mouse_event(0x0002 | 0x0004, 0, 0, 0, 0)
            print(f"[自动] 已点击开始游戏 ({x}, {y})")
            
            # 等待游戏开始
            time.sleep(3)
            
            # 截图
            take_screenshot("game_playing.png")
    else:
        print("[错误] 未找到游戏窗口")

    try:
        # 再等待一会儿让用户查看
        time.sleep(5)
    except KeyboardInterrupt:
        print("\n[关闭] 正在停止...")
    finally:
        client_proc.terminate()
        server.running = False
        for task in bot_tasks:
            task.cancel()
        ws_server.close()
        loop.run_until_complete(ws_server.wait_closed())
        loop.close()


if __name__ == "__main__":
    os.chdir(os.path.dirname(os.path.abspath(__file__)))
    main()
