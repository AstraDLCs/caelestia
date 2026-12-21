#!/usr/bin/env bash
# Wait for skwd-walld to accept the Drawing model, then restart it so enabled
# bundled wallpapers are rescanned and prepared for the Drawing transition.
set -uo pipefail

CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/skwd-wall-v2/config.json"
MANIFEST="${SKWD_DRAWING_HOME:-/usr/share/skwd-deck/models/drawing}/pack.json"
SOCKET="${SKWD_WALL_V2_SOCK:-${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/skwd-wall-v2/wall.sock}"

notify_drawing_started() {
    command -v notify-send >/dev/null 2>&1 || return 0
    command -v timeout >/dev/null 2>&1 || return 0
    timeout 2s notify-send -a Caelestia -u normal \
        "Preparing Drawing wallpapers" \
        "Wallpaper transitions are being prepared. This takes time and power. Please be patient." \
        >/dev/null 2>&1 || true
}

[[ -f "$CONFIG" && -f "$MANIFEST" ]] || exit 0
command -v python3 >/dev/null 2>&1 || exit 0

adopt_rc=0
python3 - "$CONFIG" "$SOCKET" <<'PY' || adopt_rc=$?
import json
import os
import socket
import sys
import time
from pathlib import Path

config_path = Path(sys.argv[1])
socket_path = sys.argv[2]

try:
    data = json.loads(config_path.read_text(encoding="utf-8"))
except Exception:
    sys.exit(0)

drawing = data.get("drawing") if isinstance(data, dict) else None
if not isinstance(drawing, dict):
    sys.exit(0)
wallpapers = drawing.get("wallpapers")
wallpaper_enabled = isinstance(wallpapers, dict) and any(value is True for value in wallpapers.values())
if not (drawing.get("enabled") is True or wallpaper_enabled):
    sys.exit(0)
if drawing.get("autoPrepare") is False:
    sys.exit(0)

try:
    wait = float(os.environ.get("SKWD_ADOPT_TIMEOUT", "90"))
except ValueError:
    wait = 90.0

deadline = time.monotonic() + wait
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
        time.sleep(0.2)
if connection is None:
    sys.exit(2)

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

status_deadline = time.monotonic() + wait
try:
    while True:
        status = call("drawing.status", {"key": ""})
        pack = status.get("pack")
        phase = status.get("phase")
        if pack == "invalid":
            sys.exit(0)
        if pack == "available" and phase != "checking":
            sys.exit(10)
        if time.monotonic() >= status_deadline:
            sys.exit(2)
        time.sleep(0.5)
except Exception:
    sys.exit(2)
finally:
    connection.close()
PY

case "$adopt_rc" in
    10) ;;
    2) exit 2 ;;
    *) exit 0 ;;
esac

if command -v systemctl >/dev/null 2>&1; then
    if systemctl --user is-active --quiet skwd-walld.service >/dev/null 2>&1 &&
        systemctl --user try-restart skwd-walld.service >/dev/null 2>&1; then
        notify_drawing_started
    fi
fi
exit 0
