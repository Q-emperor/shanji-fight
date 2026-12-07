"""
山鸡杀 - 引擎宿主桥（route B）

server.py 从此不再自己算规则：一桌牌只有一个实现，就是 Godot 里的 GameEngine，
跑在一个无头宿主进程里（scripts/host/engine_host.gd）。本模块只管三件事：
  1) 起进程、连上它（127.0.0.1 上的行分隔 JSON）；
  2) 请求按 id 配回执，宿主主动推的事件转给监听器；
  3) 进程没了就叫服务器重建房间。

坑（2026-10-16 踩过两次）：宿主的 stdout 必须一直有人读。Godot 的 print 是阻塞写，
管道满了整台宿主就停在那儿不回话，然后服务器 sendall 也堵死，两头一起僵住。
所以这里用 asyncio 的子进程管道一路读到底，攒进日志文件。
"""

import asyncio
import json
import os
import socket
import sys

HOST_SCRIPT = "res://scripts/host/engine_host.gd"
READY_MARK = "HOST_READY"
DEFAULT_PORT = 8790
## 一条请求最多等多久。宿主里没有任何长阻塞操作，超时就当它死了。
CALL_TIMEOUT = 20.0
## 留在内存里的宿主输出行数，够把崩溃现场说清楚
TAIL_LINES = 60


def default_port(try_start: int = DEFAULT_PORT, span: int = 40) -> int:
    """挑一个没人占的本地端口，省得和上一代服务器或别的宿主撞车。"""
    for p in range(try_start, try_start + span):
        with socket.socket() as s:
            s.settimeout(0.2)
            if s.connect_ex(("127.0.0.1", p)) != 0:
                return p
    return try_start


def find_engine(base_dir: str = "") -> tuple:
    """找到宿主用的引擎：返回 (可执行文件, 附加参数)。

    打包后：服务器旁边就是客户端那对 山鸡杀.exe + 山鸡杀.pck，直接复用同一份规则，
    这样客户端和服务器永远跑同一版引擎，不会出现「客户端有新牌、服务器算不出来」。
    开发环境：用 godot_test/自检.exe 加 --path 指到工程目录。
    """
    root = base_dir or (os.path.dirname(sys.executable) if getattr(sys, "frozen", False)
                        else os.path.dirname(os.path.abspath(__file__)))
    frozen = getattr(sys, "frozen", False)
    if frozen:
        exe = os.path.join(root, "山鸡杀.exe")
        if os.path.exists(exe):
            return exe, []
        # 也可能把引擎单独放进了子目录（打包布局换了时的兜底）
        for name in ("_engine", "engine"):
            sub = os.path.join(root, name)
            exe = os.path.join(sub, "山鸡杀.exe")
            if os.path.exists(exe):
                return exe, ["--path", sub]
        raise FileNotFoundError("找不到宿主用的 山鸡杀.exe（服务器包必须带上客户端那对 exe+pck）")
    exe = os.path.join(root, "godot_test", "自检.exe")
    project = os.path.join(root, "shanji_godot")
    if not os.path.exists(exe):
        raise FileNotFoundError("找不到宿主用的自检引擎：%s" % exe)
    return exe, ["--path", project]


class EngineHost:
    """一个宿主进程 + 一条控制连接。房间状态活在宿主里，服务器只转发。"""

    def __init__(self, port: int = 0, exe: str = "", extra_args=None,
                 log_path: str = "", on_event=None, on_dead=None) -> None:
        self.port = port or default_port()
        self.exe, self.extra = (exe, list(extra_args or [])) if exe else find_engine()
        self.log_path = log_path
        self.on_event = on_event
        self.on_dead = on_dead
        self.proc: asyncio.subprocess.Process = None
        self.reader = None
        self.writer = None
        self._pending: dict[int, asyncio.Future] = {}
        self._seq = 0
        self._tail: list[str] = []
        self._log_file = None
        self._reader_task = None
        self._out_task = None
        self._stopping = False
        self.starting = False

    # ---------------- 生命周期 ----------------

    async def start(self) -> None:
        if self.proc is not None and self.proc.returncode is None and self.writer is not None:
            return
        self.starting = True
        self._stopping = False
        ## --path 是给 Godot 本体的，必须排在 "--" 之前；"--" 后面才是脚本自己的参数
        args = [self.exe] + self.extra + ["--headless", "--script", HOST_SCRIPT,
                                         "--", "--port=%d" % self.port]
        if self.log_path and not self._log_file:
            self._log_file = open(self.log_path, "a", encoding="utf-8", buffering=1)
        self._write_log("==== 宿主启动 %s" % " ".join(args))
        self.proc = await asyncio.create_subprocess_exec(
                *args, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.STDOUT)
        try:
            await asyncio.wait_for(self._wait_ready(), timeout=60)
            self.reader, self.writer = await asyncio.wait_for(
                    asyncio.open_connection("127.0.0.1", self.port), timeout=15)
        except asyncio.TimeoutError:
            await self._teardown()
            raise RuntimeError("宿主 60 秒没报到：%s" % " / ".join(self._tail[-6:]))
        except Exception:
            await self._teardown()
            raise
        self._reader_task = asyncio.ensure_future(self._read_loop())
        self._out_task = asyncio.ensure_future(self._drain_stdout())
        self.starting = False

    async def _drain_stdout(self) -> None:
        """HOST_READY 之后也要有人接着读宿主的标准输出。
        Godot 的 print 是阻塞写：管道一满，宿主就停在原地既不发事件也不回话，
        服务器这边只会看到一串超时——认不出根因。攒进日志文件，一直读到进程退出。
        """
        while self.proc is not None and self.proc.stdout is not None:
            try:
                line = await self.proc.stdout.readline()
            except (ConnectionError, ValueError, asyncio.LimitOverrunError):
                break
            if not line:
                break
            self._remember(line.decode("utf-8", "replace").rstrip())

    async def _wait_ready(self) -> None:
        """读宿主自己的输出，直到看见 HOST_READY（或进程退出）。"""
        while True:
            line = await self.proc.stdout.readline()
            if not line:
                break
            text = line.decode("utf-8", "replace").rstrip()
            self._remember(text)
            if READY_MARK in text:
                return
        raise RuntimeError("宿主启动即退出（码 %s）：%s"
                           % (self.proc.returncode, " / ".join(self._tail[-6:])))

    async def stop(self) -> None:
        self._stopping = True
        try:
            await self.call("quit")
        except Exception:
            pass
        await self._teardown()

    async def _teardown(self) -> None:
        if self._reader_task is not None:
            self._reader_task.cancel()
            self._reader_task = None
        if getattr(self, "_out_task", None) is not None:
            self._out_task.cancel()
            self._out_task = None
        for fut in list(self._pending.values()):
            if not fut.done():
                fut.cancel()
        self._pending.clear()
        if self.writer is not None:
            try:
                self.writer.close()
            except Exception:
                pass
            self.writer = None
        self.reader = None
        if self.proc is not None and self.proc.returncode is None:
            try:
                self.proc.kill()
                await asyncio.wait_for(self.proc.wait(), timeout=5)
            except Exception:
                pass
        if self._log_file is not None:
            try:
                self._log_file.close()
            except Exception:
                pass
            ## 置空让下次 start 重新打开：restart 之后日志还得继续落盘
            self._log_file = None

    async def restart(self) -> None:
        """宿主没了就重开一个。房间里的对局跟着旧进程一起没了，
        由服务器收到 on_dead 之后按自己记得的名单重建。"""
        await self._teardown()
        self._write_log("==== 宿主重启")
        await self.start()

    @property
    def alive(self) -> bool:
        return (self.writer is not None and self.proc is not None
                and self.proc.returncode is None)

    # ---------------- 收发 ----------------

    async def call(self, op: str, **kw) -> dict:
        if not self.alive:
            raise ConnectionError("宿主没在跑")
        self._seq += 1
        rid = self._seq
        req = {"id": rid, "op": op}
        req.update(kw)
        fut = asyncio.get_event_loop().create_future()
        self._pending[rid] = fut
        try:
            self.writer.write((json.dumps(req, ensure_ascii=False) + "\n").encode("utf-8"))
            await self.writer.drain()
            return await asyncio.wait_for(fut, timeout=CALL_TIMEOUT)
        finally:
            ## 收的是自己那一号：_seq 早就被后面排上的调用推走了，
            ## 拿它当钥匙会把别人的等待摘掉，那条回话就再也没人认领，
            ## 调用方只能干等到 20 秒超时（2026-10-16 卡在观战自检里查出来）。
            self._pending.pop(rid, None)

    async def _read_loop(self) -> None:
        """一条线读到头：回执叫醒等待者，事件交给监听器，其余一律往下读。"""
        while True:
            try:
                line = await self.reader.readline()
            except (ConnectionError, asyncio.IncompleteReadError):
                break
            if not line:
                break
            text = line.decode("utf-8", "replace").strip()
            if not text:
                continue
            if not text.startswith("{"):
                self._remember(text)
                continue
            try:
                obj = json.loads(text)
            except json.JSONDecodeError:
                self._remember("坏行 " + text[:200])
                continue
            ev = obj.get("ev")
            if ev:
                if self.on_event is not None:
                    asyncio.ensure_future(self._fire_event(obj))
                continue
            fut = self._pending.get(int(obj.get("id", -1)))
            if fut is None:
                ## 迟到的回话（调用方已经超时走了）：留一行，别闷着
                self._remember("没人等的回话 id=%s" % obj.get("id"))
                continue
            if not fut.done():
                fut.set_result(obj)
        if not self._stopping:
            ## 连接断了 / 宿主没了：正在等的调用立刻报错，服务器据此重建房间
            self.note_dead("读循环结束")

    async def _fire_event(self, obj: dict) -> None:
        try:
            res = self.on_event(obj)
            if asyncio.iscoroutine(res):
                await res
        except Exception as exc:  # 事件处理炸了不能把读循环带下水
            self._remember("事件处理异常 %r" % (exc,))

    # ---------------- 日志 ----------------

    def _remember(self, text: str) -> None:
        self._tail.append(text)
        if len(self._tail) > TAIL_LINES:
            del self._tail[:-TAIL_LINES]
        self._write_log(text)

    def _write_log(self, text: str) -> None:
        if self._log_file is None:
            return
        try:
            self._log_file.write(text + "\n")
        except Exception:
            pass

    def note_dead(self, reason: str = "") -> None:
        """让服务器知道宿主断了：房间要重建，正在等的调用会自己超时。"""
        self._write_log("==== 宿主断开 %s" % reason)
        for fut in list(self._pending.values()):
            if not fut.done():
                fut.set_exception(ConnectionError("宿主断开了连接"))
        self._pending.clear()
        if self.on_dead is not None:
            asyncio.ensure_future(self._fire_dead())

    async def _fire_dead(self) -> None:
        try:
            res = self.on_dead()
            if asyncio.iscoroutine(res):
                await res
        except Exception as exc:
            self._remember("断线处理异常 %r" % (exc,))
