"""联机链路探针：隔着隧道也能一眼看出断在哪一步。

用法（在「服务器那台电脑」和「玩家那台电脑」都可以跑）：

    python tools/net_probe.py 127.0.0.1 8765
    python tools/net_probe.py <节点域名> <远端端口>

三步各管一段：
  1 解析   —— 域名拼错了没有
  2 TCP    —— 隧道/端口通没通
  3 握手   —— 对端是不是「游戏服务器」本身（HTTP 隧道会死在这一步）

退出码：0 全通；1 解析失败；2 TCP 不通；3 WebSocket 握手失败。
"""
import argparse
import asyncio
import sys


async def probe(host: str, port: int, timeout: float) -> int:
    print(f"[1/3] 解析 {host}")
    try:
        infos = await asyncio.get_event_loop().getaddrinfo(
            host, port, type=0, proto=0)
    except Exception as err:  # noqa: BLE001
        print("  ✗ 解析失败：%r" % (err,))
        return 1
    addrs = sorted({info[4][0] for info in infos})
    print("  ✓ %s" % ", ".join(addrs))

    print("[2/3] TCP 连接 %s:%d" % (host, port))
    try:
        _, writer = await asyncio.wait_for(
            asyncio.open_connection(host, port), timeout)
    except Exception as err:  # noqa: BLE001
        print("  ✗ TCP 连不上：%r" % (err,))
        print("  → 隧道「在线」不代表本地 8765 有服务器在跑；也可能是端口填错、节点没连上。")
        return 2
    writer.close()
    try:
        await writer.wait_closed()
    except Exception:  # noqa: BLE001
        pass
    print("  ✓ TCP 通了")

    print("[3/3] WebSocket 握手 ws://%s:%d" % (host, port))
    try:
        import websockets
    except ImportError:
        print("  ! 没装 websockets，跳过握手检查（pip install websockets）")
        return 0
    try:
        async with websockets.connect(
                "ws://%s:%d" % (host, port), open_timeout=timeout):
            print("  ✓ 握手成功，对端就是游戏服务器")
            return 0
    except Exception as err:  # noqa: BLE001
        print("  ✗ 握手失败：%s: %s" % (type(err).__name__, err))
        print("  → TCP 通但 ws 不通：隧道类型很可能是 HTTP/HTTPS，删掉重建为 TCP。")
        return 3


def main() -> int:
    parser = argparse.ArgumentParser(description="山鸡杀联机链路探针")
    parser.add_argument("host", help="127.0.0.1 / 节点域名 / IP")
    parser.add_argument("port", type=int, help="8765 / 隧道给的远端端口")
    parser.add_argument("--timeout", type=float, default=8.0)
    args = parser.parse_args()
    try:
        return asyncio.run(probe(args.host, args.port, args.timeout))
    except KeyboardInterrupt:
        return 130


if __name__ == "__main__":
    sys.exit(main())
