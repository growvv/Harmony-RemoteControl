#!/usr/bin/env python3
# -*- coding: utf-8 -*-

import argparse
import asyncio
import json
import secrets
import signal
import time
from dataclasses import dataclass, field
from typing import Dict, Optional, Tuple


def now_ms() -> int:
    return int(time.time() * 1000)


def log(msg: str) -> None:
    print(msg, flush=True)


def json_line(obj: dict) -> bytes:
    return (json.dumps(obj, ensure_ascii=False) + "\n").encode("utf-8")


async def read_json_line(reader: asyncio.StreamReader, max_bytes: int = 64 * 1024) -> dict:
    line = await reader.readline()
    if not line:
        raise EOFError("control connection closed")
    if len(line) > max_bytes:
        raise ValueError("json line too large")
    return json.loads(line.decode("utf-8"))


async def pipe(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
    try:
        while True:
            data = await reader.read(64 * 1024)
            if not data:
                break
            writer.write(data)
            await writer.drain()
    finally:
        try:
            writer.close()
            await writer.wait_closed()
        except Exception:
            pass


@dataclass
class PendingChannel:
    created_ms: int
    future: asyncio.Future


@dataclass
class ControlSession:
    device_id: str
    token: str
    control_writer: asyncio.StreamWriter
    local_hdc_host: str
    local_hdc_port: int
    forward_port: int
    forward_server: asyncio.AbstractServer
    pending: Dict[str, PendingChannel] = field(default_factory=dict)
    cmd_lock: asyncio.Lock = field(default_factory=asyncio.Lock)
    uitest_ready: bool = False

    def send(self, obj: dict) -> None:
        self.control_writer.write(json_line(obj))


class RemoteHdcServer:
    def __init__(self, *, host: str, public_host: str, control_port: int, data_port: int, forward_port_base: int) -> None:
        self.host = host
        self.public_host = public_host
        self.control_port = control_port
        self.data_port = data_port
        self.forward_port_base = forward_port_base
        self._next_forward_port = forward_port_base

        self._sessions_by_device: Dict[str, ControlSession] = {}
        self._sessions_by_token: Dict[str, ControlSession] = {}
        self._forward_by_device: Dict[str, Tuple[int, asyncio.AbstractServer]] = {}

        self._control_server: Optional[asyncio.AbstractServer] = None
        self._data_server: Optional[asyncio.AbstractServer] = None

    def _alloc_forward_port(self) -> int:
        port = self._next_forward_port
        self._next_forward_port += 1
        return port

    def _hdc_serial_for_session(self, session: ControlSession) -> str:
        # HDC client runs on the server and connects to the server-side forward port.
        return f"127.0.0.1:{session.forward_port}"

    async def _run_hdc(self, argv: list, timeout_s: float) -> Tuple[int, str, str]:
        proc = await asyncio.create_subprocess_exec(
            *argv,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )
        try:
            stdout_b, stderr_b = await asyncio.wait_for(proc.communicate(), timeout=timeout_s)
        except asyncio.TimeoutError:
            try:
                proc.kill()
            except Exception:
                pass
            raise
        stdout = (stdout_b or b"").decode("utf-8", errors="replace")
        stderr = (stderr_b or b"").decode("utf-8", errors="replace")
        return proc.returncode or 0, stdout, stderr

    async def _hdc_shell(self, session: ControlSession, cmd: str, timeout_s: float = 15.0) -> Tuple[int, str, str]:
        serial = self._hdc_serial_for_session(session)
        argv = ["hdc", "-t", serial, "shell", cmd]
        return await self._run_hdc(argv, timeout_s=timeout_s)

    async def _ensure_uitest_daemon(self, session: ControlSession) -> None:
        if session.uitest_ready:
            return
        try:
            code, out, err = await self._hdc_shell(session, "uitest start-daemon singleness", timeout_s=10.0)
            log(f"[cmd] deviceId={session.device_id} uitest start-daemon exit={code} out={out.strip()} err={err.strip()}")
            session.uitest_ready = True
        except Exception as e:
            log(f"[cmd] deviceId={session.device_id} uitest start-daemon failed err={e!r}")
            # Keep uitest_ready as False; next command may retry.

    async def _process_cmd(self, session: ControlSession, msg: dict) -> None:
        cmd_id = str(msg.get("id") or "")
        action = str(msg.get("action") or "")
        if not cmd_id:
            session.send({"type": "cmdResult", "id": "", "ok": False, "exitCode": -1, "stdout": "", "stderr": "missing id"})
            await session.control_writer.drain()
            return

        async with session.cmd_lock:
            try:
                if action in ("tap", "swipe", "inputText", "keyEvent"):
                    await self._ensure_uitest_daemon(session)

                if action == "tap":
                    x = int(msg.get("x"))
                    y = int(msg.get("y"))
                    code, out, err = await self._hdc_shell(session, f"uitest uiInput click {x} {y}", timeout_s=10.0)
                elif action == "swipe":
                    x1 = int(msg.get("x1"))
                    y1 = int(msg.get("y1"))
                    x2 = int(msg.get("x2"))
                    y2 = int(msg.get("y2"))
                    speed = int(msg.get("speed") or 1000)
                    code, out, err = await self._hdc_shell(session, f"uitest uiInput swipe {x1} {y1} {x2} {y2} {speed}", timeout_s=15.0)
                elif action == "inputText":
                    x = int(msg.get("x"))
                    y = int(msg.get("y"))
                    text = str(msg.get("text") or "")
                    # Quote text to reduce shell parsing ambiguity.
                    safe = text.replace("'", "'\\''")
                    code, out, err = await self._hdc_shell(session, f"uitest uiInput inputText {x} {y} '{safe}'", timeout_s=15.0)
                elif action == "keyEvent":
                    key_code = int(msg.get("keyCode"))
                    code, out, err = await self._hdc_shell(session, f"uitest uiInput keyEvent {key_code}", timeout_s=10.0)
                elif action == "listApps":
                    include_system = bool(msg.get("includeSystemApps") or False)
                    cmd = "bm dump -a" if include_system else "bm dump -a | grep -v 'com.huawei'"
                    code, out, err = await self._hdc_shell(session, cmd, timeout_s=20.0)
                elif action == "startApp":
                    bundle = str(msg.get("bundleName") or "").strip()
                    ability = str(msg.get("abilityName") or "").strip()
                    if not bundle or not ability:
                        raise ValueError("missing bundleName/abilityName")
                    code, out, err = await self._hdc_shell(session, f"aa start -a {ability} -b {bundle}", timeout_s=20.0)
                else:
                    raise ValueError(f"unsupported action: {action}")

                ok = code == 0
                session.send({"type": "cmdResult", "id": cmd_id, "ok": ok, "exitCode": code, "stdout": out, "stderr": err})
                await session.control_writer.drain()
            except Exception as e:
                session.send({"type": "cmdResult", "id": cmd_id, "ok": False, "exitCode": -1, "stdout": "", "stderr": str(e)})
                await session.control_writer.drain()

    async def _handle_forward_conn(self, device_id: str, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        session = self._sessions_by_device.get(device_id)
        if not session:
            writer.close()
            await writer.wait_closed()
            return

        channel_id = secrets.token_hex(8)
        peer = writer.get_extra_info("peername")
        log(f"[forward] deviceId={device_id} peer={peer} channelId={channel_id} accepted")
        fut: asyncio.Future = asyncio.get_running_loop().create_future()
        session.pending[channel_id] = PendingChannel(created_ms=now_ms(), future=fut)
        try:
            session.send({"type": "open", "channelId": channel_id})
            await session.control_writer.drain()

            try:
                data_reader, data_writer = await asyncio.wait_for(fut, timeout=10.0)
            except asyncio.TimeoutError:
                session.send({"type": "openTimeout", "channelId": channel_id})
                await session.control_writer.drain()
                log(f"[forward] deviceId={device_id} channelId={channel_id} timeout waiting data channel")
                writer.close()
                await writer.wait_closed()
                return

            log(f"[forward] deviceId={device_id} channelId={channel_id} data channel attached; start proxy")
            await asyncio.gather(
                pipe(reader, data_writer),
                pipe(data_reader, writer),
            )
            log(f"[forward] deviceId={device_id} channelId={channel_id} proxy finished")
        finally:
            session.pending.pop(channel_id, None)

    async def _start_forward_server(self, device_id: str) -> Tuple[int, asyncio.AbstractServer]:
        existing = self._forward_by_device.get(device_id)
        if existing:
            return existing

        async def on_conn(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
            await self._handle_forward_conn(device_id, reader, writer)

        last_err: Optional[Exception] = None
        for _ in range(128):
            port = self._alloc_forward_port()
            try:
                server = await asyncio.start_server(on_conn, host=self.host, port=port)
                self._forward_by_device[device_id] = (port, server)
                return port, server
            except OSError as e:
                last_err = e
                continue
        raise RuntimeError(f"failed to allocate forward port for {device_id}: {last_err!r}")

    async def _handle_control(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        peer = writer.get_extra_info("peername")
        log(f"[control] connected peer={peer}")
        session: Optional[ControlSession] = None
        try:
            hello = await read_json_line(reader)
            if hello.get("type") != "hello":
                writer.write(json_line({"type": "error", "message": "first message must be hello"}))
                await writer.drain()
                return

            device_id = str(hello.get("deviceId") or "").strip()
            if not device_id:
                writer.write(json_line({"type": "error", "message": "missing deviceId"}))
                await writer.drain()
                return

            local_host = str(hello.get("localHost") or "127.0.0.1")
            local_port = int(hello.get("localPort") or 0)
            if local_port <= 0 or local_port > 65535:
                writer.write(json_line({"type": "error", "message": "invalid localPort"}))
                await writer.drain()
                return

            # Replace existing control session (keep forward port stable per device)
            old = self._sessions_by_device.get(device_id)
            if old:
                try:
                    old.control_writer.close()
                    await old.control_writer.wait_closed()
                except Exception:
                    pass
                self._sessions_by_token.pop(old.token, None)
                self._sessions_by_device.pop(device_id, None)

            token = secrets.token_hex(16)
            forward_port, forward_server = await self._start_forward_server(device_id)
            session = ControlSession(
                device_id=device_id,
                token=token,
                control_writer=writer,
                local_hdc_host=local_host,
                local_hdc_port=local_port,
                forward_port=forward_port,
                forward_server=forward_server,
            )
            self._sessions_by_device[device_id] = session
            self._sessions_by_token[token] = session

            session.send(
                {
                    "type": "helloAck",
                    "deviceId": device_id,
                    "token": token,
                    "forwardHost": self.public_host,
                    "forwardPort": forward_port,
                    "dataHost": self.public_host,
                    "dataPort": self.data_port,
                }
            )
            await writer.drain()
            log(f"[control] registered deviceId={device_id} forward={self.public_host}:{forward_port}")

            while True:
                msg = await read_json_line(reader)
                mtype = msg.get("type")
                if mtype == "ping":
                    session.send({"type": "pong", "t": now_ms()})
                    await writer.drain()
                elif mtype == "cmd":
                    # Process asynchronously so the control reader keeps flowing.
                    asyncio.create_task(self._process_cmd(session, msg))
                else:
                    session.send({"type": "error", "message": f"unknown type={mtype}"})
                    await writer.drain()
        except EOFError:
            pass
        except Exception as e:
            log(f"[control] error peer={peer} err={e!r}")
        finally:
            if session and self._sessions_by_device.get(session.device_id) is session:
                log(f"[control] disconnected deviceId={session.device_id}")
                self._sessions_by_device.pop(session.device_id, None)
                self._sessions_by_token.pop(session.token, None)
            try:
                writer.close()
                await writer.wait_closed()
            except Exception:
                pass

    async def _handle_data(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        peer = writer.get_extra_info("peername")
        try:
            first = await read_json_line(reader)
            if first.get("type") != "channel":
                writer.close()
                await writer.wait_closed()
                return
            token = str(first.get("token") or "")
            channel_id = str(first.get("channelId") or "")
            session = self._sessions_by_token.get(token)
            if not session:
                writer.close()
                await writer.wait_closed()
                return
            pending = session.pending.get(channel_id)
            if not pending or pending.future.done():
                writer.close()
                await writer.wait_closed()
                return
            log(f"[data] deviceId={session.device_id} peer={peer} channelId={channel_id} attached")
            pending.future.set_result((reader, writer))
        except Exception as e:
            log(f"[data] error peer={peer} err={e!r}")
            try:
                writer.close()
                await writer.wait_closed()
            except Exception:
                pass

    async def start(self) -> None:
        self._control_server = await asyncio.start_server(self._handle_control, host=self.host, port=self.control_port)
        self._data_server = await asyncio.start_server(self._handle_data, host=self.host, port=self.data_port)

        log(f"[boot] control={self.host}:{self.control_port} data={self.host}:{self.data_port} forward_base={self.forward_port_base}")
        addrs = ", ".join(str(s.getsockname()) for s in (self._control_server.sockets or []))
        log(f"[boot] control listening on {addrs}")
        addrs = ", ".join(str(s.getsockname()) for s in (self._data_server.sockets or []))
        log(f"[boot] data listening on {addrs}")

    async def close(self) -> None:
        for s in list(self._sessions_by_device.values()):
            try:
                s.control_writer.close()
                await s.control_writer.wait_closed()
            except Exception:
                pass
        self._sessions_by_device.clear()
        self._sessions_by_token.clear()

        for _, server in list(self._forward_by_device.values()):
            try:
                server.close()
                await server.wait_closed()
            except Exception:
                pass
        self._forward_by_device.clear()

        if self._control_server:
            self._control_server.close()
            await self._control_server.wait_closed()
        if self._data_server:
            self._data_server.close()
            await self._data_server.wait_closed()


async def amain() -> None:
    p = argparse.ArgumentParser(description="RemoteHdc reverse tunnel server")
    p.add_argument("--host", default="0.0.0.0")
    p.add_argument("--public-host", default="")
    p.add_argument("--control-port", type=int, default=19000)
    p.add_argument("--data-port", type=int, default=19001)
    p.add_argument("--forward-port-base", type=int, default=20000)
    args = p.parse_args()

    public_host = args.public_host.strip() or args.host
    if public_host == "0.0.0.0":
        raise SystemExit("Please provide --public-host when binding to 0.0.0.0")

    srv = RemoteHdcServer(
        host=args.host,
        public_host=public_host,
        control_port=args.control_port,
        data_port=args.data_port,
        forward_port_base=args.forward_port_base,
    )
    await srv.start()

    stop = asyncio.Event()

    def _sig(*_):
        stop.set()

    loop = asyncio.get_running_loop()
    for sig in (signal.SIGINT, signal.SIGTERM):
        try:
            loop.add_signal_handler(sig, _sig)
        except NotImplementedError:
            pass

    await stop.wait()
    await srv.close()


def main() -> None:
    asyncio.run(amain())


if __name__ == "__main__":
    main()
