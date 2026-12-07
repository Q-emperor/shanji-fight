"""
山鸡杀 - 快速启动脚本
"""

import subprocess
import sys
import os

def check_deps():
    try:
        import websockets
        return True
    except ImportError:
        print("正在安装依赖...")
        subprocess.check_call([sys.executable, "-m", "pip", "install", "websockets>=12.0"])
        return True

def main():
    check_deps()

    print("=" * 50)
    print("  山鸡杀")
    print("=" * 50)
    print()
    print("  1. 启动服务器 (房主)")
    print("  2. 启动客户端 (玩家)")
    print("  3. 同时启动服务器和客户端 (本机测试)")
    print()

    choice = input("请选择 [1/2/3]: ").strip()

    if choice == "1":
        print("\n启动服务器...")
        os.system(f"{sys.executable} server.py")
    elif choice == "2":
        print("\n启动客户端...")
        os.system(f"{sys.executable} client.py")
    elif choice == "3":
        print("\n同时启动服务器和客户端...")
        server = subprocess.Popen([sys.executable, "server.py"])
        import time
        time.sleep(1)
        client = subprocess.Popen([sys.executable, "client.py"])
        client.wait()
        server.terminate()
    else:
        print("无效选择")

if __name__ == "__main__":
    os.chdir(os.path.dirname(os.path.abspath(__file__)))
    main()
