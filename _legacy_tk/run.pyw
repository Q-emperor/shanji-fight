"""
山鸡杀 - 无黑框启动器
双击运行即可启动游戏客户端，不会显示命令行黑框
"""
import sys
import os

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from client import GameClient

if __name__ == "__main__":
    client = GameClient()
    if len(sys.argv) > 1:
        client._cmd_server_addr = sys.argv[1]
    client.run()
