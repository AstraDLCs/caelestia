#!/usr/bin/env bash
# Register the system Drawing model with skwd-walld, then rescan so enabled bundled
# wallpapers are prepared for the Drawing transition.
set -uo pipefail

CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/skwd-wall-v2/config.json"
MANIFEST="${SKWD_DRAWING_HOME:-/usr/share/skwd-deck/models/drawing}/pack.json"
SOCKET="${SKWD_WALL_V2_SOCK:-${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/skwd-wall-v2/wall.sock}"

[[ -f "$CONFIG" && -f "$MANIFEST" && -S "$SOCKET" ]] || exit 0
command -v python3 >/dev/null 2>&1 || exit 0

python3 - "$CONFIG" "$SOCKET" <<'PY' || exit 0
import json
import socket
import sys
import time
from pathlib import Path

config_path = Path(sys.argv[1])
socket_path = sys.argv[2]

try:
    data = json.loads(config_path.read_text(encoding="utf-8"))
except Exception:
    sys.exit(1)

drawing = data.get("drawing") if isinstance(data, dict) else None
if not isinstance(drawing, dict):
    sys.exit(1)
wallpapers = drawing.get("wallpapers")
wallpaper_enabled = isinstance(wallpapers, dict) and any(value is True for value in wallpapers.values())
if not (drawing.get("enabled") is True or wallpaper_enabled):
    sys.exit(1)
if drawing.get("autoPrepare") is False:
    sys.exit(1)

deadline = time.monotonic() + 90
connection = None
while time.monotonic() < deadline:
    try:
        connection = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        connection.settimeout(10)
        connection.connect(socket_path)
        break
    except OSError:
        if connection is not None:
            connection.close()
        connection = None
        time.sleep(0.5)
if connection is None:
    sys.exit(1)

request_id = 0
pending = b""

def call(method, params):
    global request_id, pending
    request_id += 1
    payload = json.dumps({"method": method, "params": params, "id": request_id}).encode() + b"\n"
    connection.sendall(payload)
    while True:
        while b"\n" not in pending:
            chunk = connection.recv(65536)
            if not chunk:
                raise RuntimeError("skwd-walld closed the connection")
            pending += chunk
        line, pending = pending.split(b"\n", 1)
        if not line.strip():
            continue
        try:
            message = json.loads(line)
        except Exception:
            continue
        if message.get("id") == request_id:
            if message.get("error"):
                raise RuntimeError(message["error"].get("message", "rpc error"))
            return message.get("result") or {}

try:
    while True:
        status = call("drawing.status", {"key": ""})
        pack = status.get("pack")
        phase = status.get("phase")
        if pack == "invalid":
            sys.exit(1)
        if pack == "available" and phase != "checking":
            break
        if time.monotonic() >= deadline:
            sys.exit(1)
        time.sleep(0.5)
except Exception:
    sys.exit(1)
finally:
    connection.close()
PY

if command -v systemctl >/dev/null 2>&1; then
    systemctl --user try-restart skwd-walld.service >/dev/null 2>&1 || true
fi
exit 0
