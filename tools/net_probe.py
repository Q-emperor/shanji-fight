"""联机链路探针：隔着隧道也能一眼看出断在哪一步。

用法（在「服务器那台电脑」和「玩家那台电脑」都可以跑）：

    python tools/net_probe.py 127.0.0.1 8765
    python tools/net_probe.py <节点域名> <远端端口>
    python tools/net_probe.py <隧道域名> 443 --tls   # HTTP 隧道 + 自动 HTTPS

三步各管一段：
  1 解析   —— 域名拼错了没有
  2 TCP    —— 隧道/端口通没通
  3 握手   —— 对端是不是「游戏服务器」本身（HTTP 隧道会死在这一步）

退出码：0 全通；1 解析失败；2 TCP 不通；3 WebSocket 握手失败。
"""
import argparse
import asyncio
import sys


async def probe(host: str, port: int, timeout: float, secure: bool = False) -> int:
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

    scheme = "wss" if secure else "ws"
    print("[3/3] WebSocket 握手 %s://%s:%d" % (scheme, host, port))
    try:
        import websockets
    except ImportError:
        print("  ! 没装 websockets，跳过握手检查（pip install websockets）")
        return 0
    ctx = None
    if secure:
        # 只验能不能过握手，不拿证书链卡人（隧道域名证书由 sakurafrp 代签）。
        import ssl
        ctx = ssl.create_default_context()
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
    try:
        async with websockets.connect(
                "%s://%s:%d" % (scheme, host, port), open_timeout=timeout,
                ssl=ctx):
            print("  ✓ 握手成功，对端就是游戏服务器")
            return 0
    except Exception as err:  # noqa: BLE001
        print("  ✗ 握手失败：%s: %s" % (type(err).__name__, err))
        if secure:
            print("  → 域名/端口不对，或隧道没开 HTTPS。确认填的是隧道域名、端口 443。")
        else:
            print("  → TCP 通但 ws 不通：隧道类型很可能是 HTTP/HTTPS。")
            print("     HTTP 隧道请改用「隧道域名 + 端口 443 + --tls」再测，")
            print("     TCP 隧道则换一个不拦 WebSocket 的节点。")
        return 3


def main() -> int:
    parser = argparse.ArgumentParser(description="山鸡杀联机链路探针")
    parser.add_argument("host", help="127.0.0.1 / 节点域名 / IP")
    parser.add_argument("port", type=int, help="8765 / 隧道给的远端端口")
    parser.add_argument("--timeout", type=float, default=8.0)
    parser.add_argument("--tls", action="store_true",
                        help="用 wss 握手（HTTP 隧道 + 自动 HTTPS 时用，端口填 443）")
    args = parser.parse_args()
    try:
        return asyncio.run(probe(args.host, args.port, args.timeout, args.tls))
    except KeyboardInterrupt:
        return 130


if __name__ == "__main__":
    sys.exit(main())
