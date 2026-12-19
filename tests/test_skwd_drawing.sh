#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXPORT_SCRIPT="$REPO_ROOT/shell/scripts/export-plasma-config.sh"
ADOPT_SCRIPT="$REPO_ROOT/shell/scripts/adopt-skwd-drawing-pack.sh"
COMPAT_WRAPPER="$REPO_ROOT/shell/scripts/skwd-paper-v2-compat.sh"
SKWD_HOOK="$REPO_ROOT/shell/services/startuptasks/08-skwd-wall-hook.sh"

test_export_enables_drawing_for_bundled_pack() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/user-config" "$tmp/walls/caelestia-digital"
    : > "$tmp/walls/caelestia-digital/a_house_in_the_snow.png"
    : > "$tmp/walls/caelestia-digital/b_forest.webp"
    : > "$tmp/walls/caelestia-digital/notes.txt"

    (
        export CAELESTIA_CONFIG_DIR="$REPO_ROOT/shell/scripts/plasma-config"
        export CAELESTIA_USER_CONFIG_DIR="$tmp/user-config"
        export CAELESTIA_WALLPAPERS_DIR="$tmp/walls"
        export CAELESTIA_TEST_MODE=1
        bash "$EXPORT_SCRIPT" skwd >/dev/null
    ) || fail "export-plasma-config.sh skwd failed"

    python3 - "$tmp/user-config/skwd-wall-v2/config.json" <<'PY' || fail "exported config should enable Drawing for bundled wallpapers"
import json
import os
import sys

data = json.load(open(sys.argv[1], encoding="utf-8"))
drawing = data.get("drawing", {})
assert drawing.get("autoPrepare") is True, drawing
assert drawing.get("durationMs") == 1200, drawing
assert drawing.get("enabled") is False, drawing
assert drawing.get("wallpapers") == {
    "static:caelestia-digital/a_house_in_the_snow.png": True,
    "static:caelestia-digital/b_forest.webp": True,
}, drawing.get("wallpapers")
assert data.get("transition", {}).get("fps") == 30, data.get("transition")
paper_bin = data.get("paths", {}).get("paperBin", "")
assert paper_bin.endswith("/skwd-paper-v2-compat.sh"), paper_bin
assert os.path.isfile(paper_bin), paper_bin
assert os.access(paper_bin, os.X_OK), paper_bin
PY
}

test_compat_wrapper_uses_cpu_stream_for_static_assignments() {
    local tmp fake_bin output
    tmp="$(new_tmpdir)"
    fake_bin="$tmp/fake-paper-v2"
    cat > "$fake_bin" <<'EOF'
#!/bin/sh
printf 'gpu=%s\n' "${SKWD_PAPER_PLASMA_GPU_STREAM-unset}"
printf 'device=%s\n' "${SKWD_PAPER_PLASMA_DEVICE_UUID-unset}"
printf 'driver=%s\n' "${SKWD_PAPER_PLASMA_DRIVER_UUID-unset}"
printf 'args=%s\n' "$*"
EOF
    chmod +x "$fake_bin"

    output="$(
        SKWD_PAPER_REAL_BIN="$fake_bin" \
        SKWD_PAPER_PLASMA_GPU_STREAM=1 \
        SKWD_PAPER_PLASMA_DEVICE_UUID='' \
        SKWD_PAPER_PLASMA_DRIVER_UUID='' \
        sh "$COMPAT_WRAPPER" --assignment '{"kind":"static","source":"caelestia-digital/a.png"}'
    )" || fail "compat wrapper failed for static assignment"
    assert_contains "$output" "gpu=0" "static wallpapers must use the CPU stream"
    assert_contains "$output" "device=unset" "empty device UUID must be removed"
    assert_contains "$output" "driver=unset" "empty driver UUID must be removed"
    assert_contains "$output" 'args=--assignment {"kind":"static","source":"caelestia-digital/a.png"}' \
        "compat wrapper must pass arguments through"

    output="$(
        SKWD_PAPER_REAL_BIN="$fake_bin" \
        SKWD_PAPER_PLASMA_GPU_STREAM=1 \
        SKWD_PAPER_PLASMA_DEVICE_UUID=0123456789abcdef0123456789abcdef \
        SKWD_PAPER_PLASMA_DRIVER_UUID=abcdef0123456789abcdef0123456789 \
        sh "$COMPAT_WRAPPER" --assignment '{"kind":"video","source":"clip.mp4"}'
    )" || fail "compat wrapper failed for video assignment"
    assert_contains "$output" "gpu=1" "video wallpapers must keep the GPU stream"
    assert_contains "$output" "device=0123456789abcdef0123456789abcdef" \
        "non-empty device UUID must be preserved"
    assert_contains "$output" "driver=abcdef0123456789abcdef0123456789" \
        "non-empty driver UUID must be preserved"
}

test_adopt_script_registers_pack_and_restarts_daemon() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/config/skwd-wall-v2" "$tmp/models" "$tmp/bin" "$tmp/runtime"
    cat > "$tmp/config/skwd-wall-v2/config.json" <<'EOF'
{"drawing": {"enabled": false, "autoPrepare": true, "wallpapers": {"static:caelestia-digital/a.png": true}}}
EOF
    printf '{}\n' > "$tmp/models/pack.json"
    local socket_path="$tmp/runtime/wall.sock"

    python3 - "$socket_path" <<'PY' &
import json
import os
import socket
import sys

path = sys.argv[1]
server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
server.bind(path)
server.listen(1)
connection, _ = server.accept()
pending = b""
while True:
    chunk = connection.recv(65536)
    if not chunk:
        break
    pending += chunk
    while b"\n" in pending:
        line, pending = pending.split(b"\n", 1)
        if not line.strip():
            continue
        request = json.loads(line)
        response = {"id": request.get("id", 0), "result": {"pack": "available", "phase": "idle"}}
        connection.sendall((json.dumps(response) + "\n").encode())
PY
    local server_pid=$!
    local i
    for i in $(seq 1 50); do
        [[ -S "$socket_path" ]] && break
        sleep 0.1
    done

    stub_bin "$tmp/bin" systemctl "printf '%s\\n' \"\$*\" >> \"$tmp/restart.log\""

    (
        export XDG_CONFIG_HOME="$tmp/config"
        export SKWD_DRAWING_HOME="$tmp/models"
        export SKWD_WALL_V2_SOCK="$socket_path"
        export XDG_RUNTIME_DIR="$tmp/runtime"
        export PATH="$tmp/bin:$PATH"
        bash "$ADOPT_SCRIPT"
    ) || fail "adopt-skwd-drawing-pack.sh should succeed"

    kill "$server_pid" 2>/dev/null || true
    wait "$server_pid" 2>/dev/null || true
    assert_file_contains "$tmp/restart.log" "try-restart skwd-walld.service" \
        "adoption should restart skwd-walld so autoPrepare scans and runs"
}

test_skwd_wall_hook_runs_drawing_adoption() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/config/skwd-wall-v2" "$tmp/scripts"
    echo '{}' > "$tmp/config/skwd-wall-v2/config.json"
    cat > "$tmp/scripts/adopt-skwd-drawing-pack.sh" <<EOF
#!/bin/sh
printf 'called\\n' >> "$tmp/adopt.log"
EOF

    (
        export XDG_CONFIG_HOME="$tmp/config"
        export SCRIPTS_DIR="$tmp/scripts"
        bash "$SKWD_HOOK" >/dev/null
    ) || fail "skwd-wall-hook startup task failed"

    assert_file_contains "$tmp/adopt.log" "called" \
        "startup task should run the Drawing pack adoption helper"
}

run_tests
