#!/usr/bin/env python3
"""Tesla 远程控制 —— 本机小服务：观看并点击/滑动车机中控屏（仅监听 127.0.0.1）。

车机端通过 Tailscale SSH 连接：
  - 抓屏：/home/tesla/carview-run.sh grab - <q>（XComposite → JPEG）
  - 触摸：/home/tesla/carview-run.sh tap|swipe ... /dev/input/touch（evdev 注入）
  - 点亮：/home/tesla/carwake.sh（写 CD_displayState=2 + 背光）
"""
from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

APP_DIR = Path(__file__).resolve().parent
TOKEN = os.urandom(16).hex()
SSH_USER = "root"
DEFAULT_HOST = "100.119.94.63"
REMOTE_BIN_DIR = "/home/tesla"
SOCK = os.path.join(tempfile.gettempdir(), "tesla_remote_%s.sock" % os.getuid())

_state = {"host": "", "at": 0.0, "lock": threading.Lock()}
_ssh_lock = threading.Lock()
_deploy_done = {"host": "", "ok": False}


def log(msg: str) -> None:
    try:
        print(time.strftime("%H:%M:%S"), msg, flush=True)
    except Exception:  # noqa: BLE001
        pass


def _config_path() -> Path:
    base = Path.home() / "Library" / "Application Support" / "TeslaRemote"
    try:
        base.mkdir(parents=True, exist_ok=True)
    except OSError:
        base = Path(tempfile.gettempdir()) / "TeslaRemote"
        base.mkdir(parents=True, exist_ok=True)
    return base / "config.json"


def load_config() -> dict:
    try:
        data = json.loads(_config_path().read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except Exception:  # noqa: BLE001
        return {}


def save_config(cfg: dict) -> None:
    try:
        _config_path().write_text(json.dumps(cfg, ensure_ascii=False, indent=2), encoding="utf-8")
    except OSError:
        pass


def tailscale_exe() -> str:
    for c in ("/Applications/Tailscale.app/Contents/MacOS/Tailscale", shutil.which("tailscale"),
              "/opt/homebrew/bin/tailscale", "/usr/local/bin/tailscale"):
        if c and Path(c).exists():
            return str(c)
    return ""


def detect_car_host() -> str:
    """确定车机地址：设置 > 环境变量 > tailscale 在线节点 > 默认。"""
    cfg = load_config()
    if cfg.get("host"):
        return str(cfg["host"]).strip()
    env = (os.environ.get("TESLA_CAR_HOST") or "").strip()
    if env:
        return env
    now = time.monotonic()
    with _state["lock"]:
        if _state["host"] and now - _state["at"] < 60:
            return _state["host"]
    host = ""
    exe = tailscale_exe()
    if exe:
        try:
            out = subprocess.run([exe, "status", "--json"], capture_output=True, timeout=5).stdout
            peers = (json.loads(out.decode("utf-8", "replace")) or {}).get("Peer") or {}
            best = None
            for p in peers.values():
                if not isinstance(p, dict) or not p.get("Online"):
                    continue
                ips = [ip for ip in (p.get("TailscaleIPs") or []) if ":" not in str(ip)]
                if not ips:
                    continue
                name = (str(p.get("HostName") or "") + " " + str(p.get("DNSName") or "")).lower()
                score = 3 if "tesla-car" in name else (2 if ("tesla" in name or "car" in name) else (1 if p.get("OS") == "linux" else 0))
                if score and (best is None or score > best[0]):
                    best = (score, ips[0])
            if best:
                host = best[1]
        except Exception:  # noqa: BLE001
            pass
    if not host:
        host = DEFAULT_HOST
    with _state["lock"]:
        _state["host"] = host
        _state["at"] = now
    return host


def _ssh_argv(host: str, cmd: str, extra: list[str] | None = None) -> list[str]:
    exe = shutil.which("ssh") or "/usr/bin/ssh"
    argv = [
        exe,
        "-o", "ControlMaster=auto", "-o", "ControlPath=" + SOCK, "-o", "ControlPersist=600",
        "-o", "ConnectTimeout=6", "-o", "BatchMode=yes",
        "-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=/dev/null",
        "-o", "LogLevel=ERROR",
    ]
    if extra:
        argv.extend(extra)
    argv.extend(["%s@%s" % (SSH_USER, host), cmd])
    return argv


def _ssh_stream_argv(host: str, cmd: str) -> list[str]:
    exe = shutil.which("ssh") or "/usr/bin/ssh"
    return [
        exe,
        "-o", "ControlMaster=no", "-o", "ControlPath=none",
        "-o", "ConnectTimeout=6", "-o", "BatchMode=yes",
        "-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=/dev/null",
        "-o", "LogLevel=ERROR", "-o", "ServerAliveInterval=15",
        "%s@%s" % (SSH_USER, host), cmd,
    ]


def ssh_run(host: str, cmd: str, timeout: float = 20) -> dict:
    """经 SSH 连接车机执行命令（连接复用，首条建立 master，后续很快）。"""
    argv = _ssh_argv(host, cmd)
    try:
        proc = subprocess.run(argv, capture_output=True, timeout=timeout)
        return {"rc": proc.returncode, "stdout": proc.stdout or b"", "stderr": proc.stderr or b""}
    except subprocess.TimeoutExpired:
        return {"rc": 124, "stdout": b"", "stderr": b"timeout"}
    except Exception as exc:  # noqa: BLE001
        return {"rc": 127, "stdout": b"", "stderr": str(exc).encode("utf-8", "replace")}


def _scp_file(host: str, local: Path, remote: str) -> bool:
    exe = shutil.which("scp") or "/usr/bin/scp"
    argv = [
        exe,
        "-o", "ControlPath=" + SOCK, "-o", "ConnectTimeout=6", "-o", "BatchMode=yes",
        "-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=/dev/null", "-o", "LogLevel=ERROR",
        str(local), "%s@%s:%s" % (SSH_USER, host, remote),
    ]
    try:
        return subprocess.run(argv, capture_output=True, timeout=25).returncode == 0
    except Exception:  # noqa: BLE001
        return False


def ensure_remote(host: str, force: bool = False) -> bool:
    """把车机端抓屏/触摸/点亮工具同步到 /home/tesla（已存在且大小一致则跳过）。"""
    if not force and _deploy_done["ok"] and _deploy_done["host"] == host:
        return True
    deploy = APP_DIR / "deploy"
    need = []
    for fn in ("carview", "carview-run.sh", "carwake.sh"):
        p = deploy / fn
        if not p.is_file():
            continue
        need.append((fn, p, p.stat().st_size))
    if not need:
        return True
    remote = " ".join(
        "[ %s ] && echo %s=$(stat -c %%s %s 2>/dev/null)" % (REMOTE_BIN_DIR + "/" + fn, fn, REMOTE_BIN_DIR + "/" + fn)
        for fn, _, _ in need
    )
    res = ssh_run(host, remote, timeout=15)
    have = {}
    for line in (res.get("stdout") or b"").decode("utf-8", "replace").splitlines():
        if "=" in line:
            k, v = line.split("=", 1)
            try:
                have[k.strip()] = int(v.strip() or 0)
            except ValueError:
                pass
    ok = True
    for fn, p, size in need:
        if not force and have.get(fn) == size:
            continue
        tmp = "/tmp/.tr_" + fn
        if not _scp_file(host, p, tmp):
            ok = False
            continue
        r = ssh_run(host, "cp -f %s %s/%s && chmod 755 %s/%s" % (tmp, REMOTE_BIN_DIR, fn, REMOTE_BIN_DIR, fn), timeout=15)
        if r.get("rc") != 0:
            ok = False
    if ok:
        _deploy_done.update(host=host, ok=True)
    return ok


DEFAULT_STREAM_WIDTH = 1024


def stream_params(cfg: dict) -> tuple[int, int]:
    """根据配置返回 (宽度, JPEG 质量)。宽度越大越清晰，但中继链路下帧率会降低。"""
    try:
        w = int(cfg.get("width") or DEFAULT_STREAM_WIDTH)
    except (TypeError, ValueError):
        w = DEFAULT_STREAM_WIDTH
    w = max(640, min(1920, w))
    if cfg.get("quality"):
        try:
            q = int(cfg["quality"])
        except (TypeError, ValueError):
            q = 42
    else:
        q = 42 if w <= 1152 else (46 if w <= 1280 else (50 if w <= 1600 else 56))
    q = max(20, min(92, q))
    return w, q


class CarStream:
    """车机常驻抓屏/触摸通道：单条 SSH 会话内流水线取帧（最多 2 帧在途），
    既避免每条命令的 SSH 往返延迟，也不会把命令队列堵住。"""

    def __init__(self):
        self.proc = None
        self.host = ""
        self.lock = threading.RLock()
        self.wlock = threading.Lock()
        self.cv = threading.Condition()
        self.reader_thread = None
        self.writer_thread = None
        self.latest = None
        self.latest_at = 0.0
        self.last_rx_at = 0.0
        self.last_change = 0.0
        self.seq = 0
        self.active_until = 0.0
        self.alive = False
        self.inflight = 0
        self.pending = []          # 与在途 grab 对应的档位（m=动态/探针低清 / s=静止强制高清）
        self.settled = False       # 静止后是否已发过一张高清静帧

    def touch(self):
        self.active_until = time.time() + 12.0
        self._ensure_threads()
        with self.cv:
            self.cv.notify_all()

    def _ensure_threads(self):
        if self.reader_thread is None or not self.reader_thread.is_alive():
            self.reader_thread = threading.Thread(target=self._reader_loop, daemon=True)
            self.reader_thread.start()
        if self.writer_thread is None or not self.writer_thread.is_alive():
            self.writer_thread = threading.Thread(target=self._writer_loop, daemon=True)
            self.writer_thread.start()

    def _start(self, host: str) -> bool:
        self.stop()
        cmd = "export DISPLAY=:0; sh %s/carview-run.sh serve" % REMOTE_BIN_DIR
        argv = _ssh_stream_argv(host, cmd)
        try:
            self.proc = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                         stderr=subprocess.DEVNULL, bufsize=0)
            self.host = host
            self.alive = True
            with self.cv:
                self.inflight = 0
                self.pending = []
                self.settled = False
            return True
        except Exception as exc:  # noqa: BLE001
            log("stream start failed: %s" % exc)
            self.proc = None
            return False

    def stop(self):
        p = self.proc
        self.proc = None
        self.alive = False
        if p is not None:
            try:
                p.stdin.close()
            except Exception:  # noqa: BLE001
                pass
            try:
                p.kill()
            except Exception:  # noqa: BLE001
                pass
        with self.cv:
            self.inflight = 0
            self.cv.notify_all()

    def ensure(self, host: str) -> bool:
        with self.lock:
            if self.proc is not None and self.proc.poll() is None and self.host == host:
                return True
            return self._start(host)

    def _read_exact(self, n: int) -> bytes:
        p = self.proc
        if p is None or p.stdout is None:
            return b""
        buf = bytearray()
        while len(buf) < n:
            chunk = p.stdout.read(n - len(buf))
            if not chunk:
                return b""
            buf.extend(chunk)
        return bytes(buf)

    def _frame_done(self):
        with self.cv:
            if self.inflight > 0:
                self.inflight -= 1
            self.cv.notify_all()

    def _reader_loop(self):
        while True:
            p = self.proc
            if p is None or p.stdout is None:
                time.sleep(0.15)
                continue
            try:
                hdr = self._read_exact(4)
                if len(hdr) < 4:
                    self.alive = False
                    if self.proc is p:
                        self.stop()
                    time.sleep(0.25)
                    continue
                n = int.from_bytes(hdr, "big")
                with self.lock:
                    prof = self.pending.pop(0) if self.pending else "m"
                if n == 0:
                    # 画面未变化的心跳帧（不占带宽），只更新存活时间
                    with self.lock:
                        self.last_rx_at = time.time()
                    self._frame_done()
                    continue
                if n < 0 or n > 4_000_000:
                    self._frame_done()
                    continue
                data = self._read_exact(n)
                if len(data) == n and data[:2] == b"\xff\xd8":
                    now = time.time()
                    with self.lock:
                        self.latest = data
                        self.latest_at = now
                        self.last_rx_at = now
                        if prof != "s":
                            # 动态帧或探针帧出现新画面 = 屏幕正在变化
                            self.last_change = now
                            self.settled = False
                        self.seq += 1
                self._frame_done()
            except Exception:  # noqa: BLE001
                self.alive = False
                if self.proc is p:
                    self.stop()
                time.sleep(0.25)

    def _writer_loop(self):
        while True:
            try:
                if time.time() < self.active_until:
                    host = detect_car_host()
                    if not self.ensure(host):
                        time.sleep(0.35)
                        continue
                    cfg = load_config()
                    width, quality = stream_params(cfg)
                    mw = min(width, 448)
                    mq = 22
                    active = (time.time() - self.last_change) < 1.2
                    limit = 4 if active else 1
                    with self.cv:
                        while time.time() < self.active_until and self.inflight >= limit:
                            self.cv.wait(0.15)
                        if time.time() >= self.active_until:
                            continue
                        active = (time.time() - self.last_change) < 1.2
                        if active:
                            # 画面正在变化：低清小帧快速连发
                            prof, w, q, force = "m", mw, mq, False
                        elif not self.settled:
                            # 刚静止：补一张高清静帧（强制重编码）
                            prof, w, q, force = "s", width, quality, True
                            self.settled = True
                        else:
                            # 静止待机：低清探针（画面不变只回 4 字节）
                            prof, w, q, force = "m", mw, mq, False
                        self.inflight += 1
                        self.pending.append(prof)
                    if not self._write("grab %d %d%s\n" % (q, w, " force" if force else "")):
                        with self.lock:
                            if self.pending:
                                self.pending.pop()
                        self._frame_done()
                        self.stop()
                        time.sleep(0.25)
                        continue
                    # 动态时全力流水线；静止探针降到 ~8 次/秒，省车机 CPU
                    if not active:
                        time.sleep(0.10)
                else:
                    with self.cv:
                        self.cv.wait(0.12)
            except Exception:  # noqa: BLE001
                time.sleep(0.25)

    def _write(self, line: str) -> bool:
        with self.wlock:
            p = self.proc
            if p is None or p.stdin is None or p.poll() is not None:
                return False
            try:
                p.stdin.write(line.encode("ascii"))
                p.stdin.flush()
                return True
            except Exception:  # noqa: BLE001
                return False

    def send_tap(self, x: int, y: int, x2: int | None, y2: int | None) -> bool:
        host = detect_car_host()
        if not self.ensure(host):
            return False
        if x2 is not None and y2 is not None:
            line = "swipe %d %d %d %d /dev/input/touch\n" % (x, y, x2, y2)
        else:
            line = "tap %d %d /dev/input/touch\n" % (x, y)
        self.touch()
        with self.lock:
            self.last_change = time.time()
            self.settled = False
        return self._write(line)

    def get_frame(self, wait: float = 1.6) -> bytes | None:
        self.touch()
        with self.lock:
            if self.latest is not None and time.time() - self.last_rx_at < 3.5:
                return self.latest
        deadline = time.time() + wait
        while time.time() < deadline:
            with self.lock:
                if self.latest is not None and time.time() - self.last_rx_at < 3.5:
                    return self.latest
            time.sleep(0.03)
        return None


_stream = CarStream()


def warm_connection() -> None:
    host = detect_car_host()
    with _ssh_lock:
        ensure_remote(host)
    _stream._ensure_threads()


# --------------------------------------------------------------------------- #
# 车机操作
# --------------------------------------------------------------------------- #
def car_wake(host: str) -> dict:
    res = ssh_run(host, "sh %s/carwake.sh" % REMOTE_BIN_DIR, timeout=12)
    ok = res.get("rc") == 0
    return {"ok": ok, "rc": res.get("rc"), "error": None if ok else (res.get("stderr") or b"").decode("utf-8", "replace").strip()[:200]}


def car_screen(host: str, quality: int = 70) -> tuple[int, bytes | dict]:
    if host == detect_car_host() and _deploy_done["ok"] and _deploy_done["host"] == host:
        fr = _stream.get_frame(1.8)
        if fr:
            return 200, fr
    cmd = "export DISPLAY=:0; sh %s/carview-run.sh grab - %d 2>/dev/null" % (REMOTE_BIN_DIR, quality)
    res = ssh_run(host, cmd, timeout=20)
    data = res.get("stdout") or b""
    if res.get("rc") == 0 and data[:2] == b"\xff\xd8":
        return 200, data
    err = (res.get("stderr") or b"").decode("utf-8", "replace").strip()
    if not err:
        err = "无法读取车机画面（请确认车机在线、Tailscale 已连接、且当前电脑已被车机授权 SSH）"
    return 502, {"ok": False, "error": err[:240]}


def car_tap(host: str, x: int, y: int, x2: int | None = None, y2: int | None = None) -> dict:
    if host == detect_car_host() and _deploy_done["ok"] and _deploy_done["host"] == host:
        if _stream.send_tap(x, y, x2, y2):
            return {"ok": True, "rc": 0, "output": "", "error": None}
    if x2 is not None and y2 is not None:
        cmd = "export DISPLAY=:0; sh %s/carview-run.sh swipe %d %d %d %d /dev/input/touch" % (REMOTE_BIN_DIR, x, y, x2, y2)
    else:
        cmd = "export DISPLAY=:0; sh %s/carview-run.sh tap %d %d /dev/input/touch" % (REMOTE_BIN_DIR, x, y)
    res = ssh_run(host, cmd, timeout=15)
    ok = res.get("rc") == 0
    out = ((res.get("stdout") or b"") + (res.get("stderr") or b"")).decode("utf-8", "replace").strip()
    return {"ok": ok, "rc": res.get("rc"), "output": out[:200], "error": None if ok else (out or "车机点击失败")[:200]}


# --------------------------------------------------------------------------- #
# HTTP 服务
# --------------------------------------------------------------------------- #
class Handler(BaseHTTPRequestHandler):
    server_version = "TeslaRemote/1.0"

    def log_message(self, fmt, *args):  # noqa: A003
        return

    def _send(self, code: int, body: bytes, ctype: str) -> None:
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        try:
            self.wfile.write(body)
        except BrokenPipeError:
            pass

    def _json(self, code: int, obj: dict) -> None:
        self._send(code, json.dumps(obj, ensure_ascii=False).encode("utf-8"), "application/json; charset=utf-8")

    def _authed(self) -> bool:
        give = self.headers.get("X-Tesla-Remote-Token") or ""
        return bool(give) and give == TOKEN

    def do_GET(self):  # noqa: N802
        path = self.path.split("?", 1)[0]
        if path in ("/", "/index.html"):
            html = (APP_DIR / "index.html").read_text(encoding="utf-8")
            html = html.replace("__TOKEN__", TOKEN)
            html = html.replace("__HOST__", detect_car_host())
            self._send(200, html.encode("utf-8"), "text/html; charset=utf-8")
            return
        if path == "/api/status":
            host = detect_car_host()
            now = time.time()
            fresh = _stream.latest is not None and now - _stream.last_rx_at < 4.0
            if fresh:
                up = True
            else:
                with _ssh_lock:
                    up = ssh_run(host, "echo __OK__", timeout=4).get("rc") == 0
            w, q = stream_params(load_config())
            self._json(200, {"ok": True, "host": host, "connected": bool(up), "token": TOKEN, "width": w, "quality": q})
            return
        if path == "/api/screen":
            if not self._authed():
                self._json(403, {"ok": False, "error": "forbidden"})
                return
            host = detect_car_host()
            code, payload = car_screen(host)
            if code == 200 and isinstance(payload, (bytes, bytearray)):
                self._send(200, bytes(payload), "image/jpeg")
            else:
                self._json(code, payload if isinstance(payload, dict) else {"ok": False, "error": "抓屏失败"})
            return
        self._json(404, {"ok": False, "error": "not found"})

    def do_POST(self):  # noqa: N802
        path = self.path.split("?", 1)[0]
        try:
            length = int(self.headers.get("Content-Length") or 0)
            raw = self.rfile.read(min(length, 65536)) if length else b"{}"
            body = json.loads(raw.decode("utf-8", "replace") or "{}")
            if not isinstance(body, dict):
                body = {}
        except Exception:  # noqa: BLE001
            body = {}
        if path == "/api/config":
            if not self._authed():
                self._json(403, {"ok": False, "error": "forbidden"})
                return
            cfg = load_config()
            if body.get("host") is not None:
                host = str(body.get("host") or "").strip()
                if host:
                    cfg["host"] = host
                    with _state["lock"]:
                        _state["host"] = host
                        _state["at"] = time.monotonic()
                    _deploy_done.update(host="", ok=False)
                else:
                    cfg.pop("host", None)
                    with _state["lock"]:
                        _state["host"] = ""
                        _state["at"] = 0.0
            if body.get("width") is not None:
                try:
                    cfg["width"] = max(640, min(1920, int(body.get("width"))))
                    cfg.pop("quality", None)
                except (TypeError, ValueError):
                    pass
            if body.get("quality") is not None:
                try:
                    cfg["quality"] = max(20, min(92, int(body.get("quality"))))
                except (TypeError, ValueError):
                    pass
            save_config(cfg)
            w, q = stream_params(cfg)
            with _stream.lock:
                _stream.settled = False
            _stream.touch()
            self._json(200, {"ok": True, "host": detect_car_host(), "width": w, "quality": q})
            return
        if not self._authed():
            self._json(403, {"ok": False, "error": "forbidden"})
            return
        host = detect_car_host()
        if path == "/api/wake":
            res = car_wake(host)
            self._json(200 if res["ok"] else 400, res)
            return
        if path == "/api/tap":
            try:
                x = int(round(float(body.get("x"))))
                y = int(round(float(body.get("y"))))
            except (TypeError, ValueError):
                self._json(400, {"ok": False, "error": "缺少坐标 x / y"})
                return
            x = max(0, min(1919, x))
            y = max(0, min(1199, y))
            x2 = y2 = None
            if body.get("x2") is not None and body.get("y2") is not None:
                try:
                    x2 = max(0, min(1919, int(round(float(body.get("x2"))))))
                    y2 = max(0, min(1199, int(round(float(body.get("y2"))))))
                except (TypeError, ValueError):
                    x2 = y2 = None
            res = car_tap(host, x, y, x2, y2)
            self._json(200 if res["ok"] else 400, res)
            return
        if path == "/api/ensure":
            with _ssh_lock:
                ok = ensure_remote(host, force=bool(body.get("force")))
            self._json(200 if ok else 400, {"ok": ok})
            return
        self._json(404, {"ok": False, "error": "not found"})


def find_port(start: int = 8760) -> int:
    import socket
    for port in range(start, start + 40):
        try:
            s = socket.socket()
            s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            s.bind(("127.0.0.1", port))
            s.close()
            return port
        except OSError:
            continue
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    p = s.getsockname()[1]
    s.close()
    return p


def open_window(url: str) -> None:
    """优先用 Chrome / Edge 的 --app 模式打开独立窗口，其次默认浏览器。"""
    for app in ("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
                "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
                "/Applications/Chromium.app/Contents/MacOS/Chromium",
                "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser"):
        if Path(app).exists():
            try:
                subprocess.Popen([app, "--app=" + url, "--window-size=1280,920"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                return
            except Exception:  # noqa: BLE001
                pass
    webbrowser.open(url)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description="Tesla 远程控制")
    ap.add_argument("--port", type=int, default=0)
    ap.add_argument("--no-browser", action="store_true")
    args = ap.parse_args(argv)

    port = args.port or find_port()
    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    url = "http://127.0.0.1:%d/" % port
    log("Tesla 远程控制已启动: " + url + "  车机=" + detect_car_host())
    threading.Thread(target=warm_connection, daemon=True).start()
    if not args.no_browser:
        threading.Timer(0.5, lambda: open_window(url)).start()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
