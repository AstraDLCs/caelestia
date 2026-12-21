#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXPORT_SCRIPT="$REPO_ROOT/shell/scripts/export-plasma-config.sh"
ADOPT_SCRIPT="$REPO_ROOT/shell/scripts/adopt-skwd-drawing-pack.sh"
COMPAT_WRAPPER="$REPO_ROOT/shell/scripts/skwd-paper-v2-compat.sh"
ADOPT_TASK="$REPO_ROOT/shell/services/startuptasks/09-skwd-drawing-pack.sh"
STARTUP_TASKS_QML="$REPO_ROOT/shell/services/StartupTasks.qml"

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

    python3 - "$tmp/user-config/skwd-wall-v2/config.json" "$tmp/user-config" <<'PY' || fail "exported config should enable Drawing for bundled wallpapers"
import json
import os
import sys

data = json.load(open(sys.argv[1], encoding="utf-8"))
user_config = sys.argv[2]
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
expected_paper_bin = os.path.join(user_config, "caelestia", "skwd-paper-v2-compat.sh")
assert paper_bin == expected_paper_bin, paper_bin
assert os.path.isfile(paper_bin), paper_bin
assert os.access(paper_bin, os.X_OK), paper_bin
PY
}

test_export_keeps_user_settings_and_opt_outs() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/user-config/skwd-wall-v2" "$tmp/walls/caelestia-digital"
    : > "$tmp/walls/caelestia-digital/a_house_in_the_snow.png"
    : > "$tmp/walls/caelestia-digital/b_forest.webp"
    cat > "$tmp/user-config/skwd-wall-v2/config.json" <<'EOF'
{"drawing": {"enabled": false, "autoPrepare": true, "wallpapers": {"static:caelestia-digital/a_house_in_the_snow.png": false}}, "general": {"uiScale": 2.0}}
EOF

    (
        export CAELESTIA_CONFIG_DIR="$REPO_ROOT/shell/scripts/plasma-config"
        export CAELESTIA_USER_CONFIG_DIR="$tmp/user-config"
        export CAELESTIA_WALLPAPERS_DIR="$tmp/walls"
        export CAELESTIA_TEST_MODE=1
        bash "$EXPORT_SCRIPT" skwd >/dev/null
    ) || fail "export-plasma-config.sh skwd failed"

    python3 - "$tmp/user-config/skwd-wall-v2/config.json" "$tmp/user-config" <<'PY' || fail "export must keep user settings and per-wallpaper opt-outs"
import json
import os
import sys

data = json.load(open(sys.argv[1], encoding="utf-8"))
drawing = data.get("drawing", {})
assert drawing.get("wallpapers") == {
    "static:caelestia-digital/a_house_in_the_snow.png": False,
    "static:caelestia-digital/b_forest.webp": True,
}, drawing.get("wallpapers")
assert data.get("general", {}).get("uiScale") == 2.0, data.get("general")
paper_bin = data.get("paths", {}).get("paperBin", "")
expected_paper_bin = os.path.join(sys.argv[2], "caelestia", "skwd-paper-v2-compat.sh")
assert paper_bin == expected_paper_bin, paper_bin
assert data.get("components", {}).get("wallpaperSelector", {}).get("enabled") is True
PY
}

test_compat_wrapper_handles_static_streams() {
    local tmp fake_bin output
    tmp="$(new_tmpdir)"
    fake_bin="$tmp/fake-paper-v2"
    cat > "$fake_bin" <<'EOF'
#!/bin/sh
printf 'gpu=%s\n' "${SKWD_PAPER_PLASMA_GPU_STREAM-unset}"
printf 'device=%s\n' "${SKWD_PAPER_PLASMA_DEVICE_UUID-unset}"
printf 'driver=%s\n' "${SKWD_PAPER_PLASMA_DRIVER_UUID-unset}"
printf 'intel_debug=%s\n' "${INTEL_DEBUG-unset}"
printf 'vk_layer_path=%s\n' "${VK_LAYER_PATH-unset}"
printf 'vk_instance_layers=%s\n' "${VK_INSTANCE_LAYERS-unset}"
printf 'args=%s\n' "$*"
EOF
    chmod +x "$fake_bin"

    output="$(
        SKWD_PAPER_REAL_BIN="$fake_bin" \
        SKWD_PAPER_PLASMA_GPU_STREAM=1 \
        SKWD_PAPER_PLASMA_DEVICE_UUID='' \
        SKWD_PAPER_PLASMA_DRIVER_UUID='' \
        SKWD_COMPAT_LAYER_DIR="$tmp/no-layer" \
        bash "$COMPAT_WRAPPER" --assignment '{"kind":"static","source":"caelestia-digital/a.png"}' \
        --stream 'fd=3,size=2880x1920,fps=30,output=eDP-1,frame_fd=4'
    )" || fail "compat wrapper failed for static assignment"
    assert_contains "$output" "gpu=0" "static wallpapers must use the CPU stream"
    assert_contains "$output" "device=unset" "empty device UUID must be removed"
    assert_contains "$output" "driver=unset" "empty driver UUID must be removed"
    assert_contains "$output" 'args=--assignment {"kind":"static","source":"caelestia-digital/a.png"} --stream fd=3,size=2880x1920,fps=30,output=eDP-1,frame_fd=4' \
        "compat wrapper must leave non-transition full-size streams alone"

    output="$(
        SKWD_PAPER_REAL_BIN="$fake_bin" \
        SKWD_PAPER_PLASMA_GPU_STREAM=1 \
        SKWD_PAPER_PLASMA_DEVICE_UUID='' \
        SKWD_PAPER_PLASMA_DRIVER_UUID='' \
        SKWD_COMPAT_LAYER_DIR="$tmp/no-layer" \
        bash "$COMPAT_WRAPPER" \
        --assignment '{"kind":"static","source":"caelestia-digital/a.png","transition":{"effect":"drawing"}}' \
        --stream 'fd=3,size=2880x1920,fps=30,output=eDP-1,frame_fd=4' \
        --stream 'fd=5,size=2560x1440,fps=30,output=DP-1,frame_fd=6'
    )" || fail "compat wrapper failed for shared static transition"
    assert_contains "$output" "gpu=0" "shared static transitions must use the CPU stream"
    assert_contains "$output" "size=1280x852,fps=30" \
        "shared static transitions must cap the 2880x1920 stream"
    assert_contains "$output" "size=1280x720,fps=30" \
        "shared static transitions must cap the 2560x1440 stream"

    output="$(
        SKWD_PAPER_REAL_BIN="$fake_bin" \
        SKWD_PAPER_PLASMA_GPU_STREAM=1 \
        SKWD_PAPER_PLASMA_DEVICE_UUID='' \
        SKWD_PAPER_PLASMA_DRIVER_UUID='' \
        SKWD_COMPAT_LAYER_DIR="$tmp/no-layer" \
        bash "$COMPAT_WRAPPER" \
        --assignment '{"kind":"static","source":"caelestia-digital/a.png","transition":{"effect":"drawing"}}' \
        --stream 'fd=3,size=2880x1920,fps=30,output=eDP-1,frame_fd=4'
    )" || fail "compat wrapper failed for single-output static transition"
    assert_contains "$output" "gpu=0" "single-output static transitions must use the CPU stream"
    assert_contains "$output" "size=2880x1920,fps=30" \
        "single-output static transitions must keep full resolution"

    output="$(
        SKWD_PAPER_REAL_BIN="$fake_bin" \
        SKWD_PAPER_PLASMA_GPU_STREAM=1 \
        SKWD_PAPER_PLASMA_DEVICE_UUID='' \
        SKWD_PAPER_PLASMA_DRIVER_UUID='' \
        SKWD_COMPAT_LAYER_DIR="$tmp/no-layer" \
        bash "$COMPAT_WRAPPER" \
        --assignment '{"kind":"static","source":"caelestia-digital/a.png","transition":{"effect":"drawing"}}' \
        --stream=fd=3,size=2880x1920,fps=30,output=eDP-1,frame_fd=4 \
        --stream=fd=5,size=2560x1440,fps=30,output=DP-1,frame_fd=6
    )" || fail "compat wrapper failed for inline shared static transition"
    assert_contains "$output" "gpu=0" "inline shared static transitions must use the CPU stream"
    assert_contains "$output" "size=1280x852,fps=30" \
        "inline shared static transitions must cap the 2880x1920 stream"
    assert_contains "$output" "size=1280x720,fps=30" \
        "inline shared static transitions must cap the 2560x1440 stream"

    output="$(
        SKWD_PAPER_REAL_BIN="$fake_bin" \
        SKWD_PAPER_PLASMA_GPU_STREAM=1 \
        SKWD_PAPER_PLASMA_DEVICE_UUID=0123456789abcdef0123456789abcdef \
        SKWD_PAPER_PLASMA_DRIVER_UUID=abcdef0123456789abcdef0123456789 \
        bash "$COMPAT_WRAPPER" --assignment '{"kind":"video","source":"clip.mp4","transition":{"effect":"drawing"}}' \
        --stream 'fd=3,size=2560x1440,fps=30,output=DP-1'
    )" || fail "compat wrapper failed for video assignment"
    assert_contains "$output" "gpu=1" "video wallpapers must keep the GPU stream"
    assert_contains "$output" "device=0123456789abcdef0123456789abcdef" \
        "non-empty device UUID must be preserved"
    assert_contains "$output" "driver=abcdef0123456789abcdef0123456789" \
        "non-empty driver UUID must be preserved"
    assert_contains "$output" "size=2560x1440" "video streams must keep their resolution"
}

test_compat_wrapper_enables_gpu_stream_with_layer() {
    local tmp fake_bin output
    tmp="$(new_tmpdir)"
    fake_bin="$tmp/fake-paper-v2"
    cat > "$fake_bin" <<'EOF'
#!/bin/sh
printf 'gpu=%s\n' "${SKWD_PAPER_PLASMA_GPU_STREAM-unset}"
printf 'intel_debug=%s\n' "${INTEL_DEBUG-unset}"
printf 'vk_layer_path=%s\n' "${VK_LAYER_PATH-unset}"
printf 'vk_instance_layers=%s\n' "${VK_INSTANCE_LAYERS-unset}"
printf 'args=%s\n' "$*"
EOF
    chmod +x "$fake_bin"
    mkdir -p "$tmp/layer" "$tmp/drm/renderD128/device" "$tmp/drivers/xe" \
        "$tmp/drm-i915/renderD128/device" "$tmp/drivers/i915"
    : > "$tmp/layer/libskwd_gpu_stream.so"
    printf '{}\n' > "$tmp/layer/VK_LAYER_SKWD_gpu_stream.json"
    printf '0x8086\n' > "$tmp/drm/renderD128/device/vendor"
    ln -s "$tmp/drivers/xe" "$tmp/drm/renderD128/device/driver"
    printf '0x8086\n' > "$tmp/drm-i915/renderD128/device/vendor"
    ln -s "$tmp/drivers/i915" "$tmp/drm-i915/renderD128/device/driver"

    output="$(
        SKWD_PAPER_REAL_BIN="$fake_bin" \
        SKWD_PAPER_PLASMA_GPU_STREAM=1 \
        SKWD_COMPAT_LAYER_DIR="$tmp/layer" \
        SKWD_COMPAT_DRM_ROOT="$tmp/drm" \
        bash "$COMPAT_WRAPPER" \
        --assignment '{"kind":"static","source":"caelestia-digital/a.png","transition":{"effect":"drawing"}}' \
        --stream 'fd=3,size=2880x1920,fps=30,output=eDP-1,frame_fd=4' \
        --stream 'fd=5,size=2560x1440,fps=30,output=DP-1,frame_fd=6'
    )" || fail "compat wrapper failed for Intel xe GPU stream"
    assert_contains "$output" "gpu=1" "Intel xe with the layer must keep the GPU stream"
    assert_contains "$output" "intel_debug=noccs" \
        "GPU stream workaround must disable Intel color compression"
    assert_contains "$output" "vk_layer_path=$tmp/layer" \
        "GPU stream workaround must expose the layer directory"
    assert_contains "$output" "vk_instance_layers=VK_LAYER_SKWD_gpu_stream" \
        "GPU stream workaround must force the layer"
    assert_contains "$output" "size=2880x1920,fps=30" \
        "GPU stream transitions must keep the 2880x1920 stream full size"
    assert_contains "$output" "size=2560x1440,fps=30" \
        "GPU stream transitions must keep the 2560x1440 stream full size"
    assert_not_contains "$output" "size=1280" "GPU stream transitions must not be downscaled"

    output="$(
        SKWD_PAPER_REAL_BIN="$fake_bin" \
        SKWD_PAPER_PLASMA_GPU_STREAM=1 \
        SKWD_COMPAT_LAYER_DIR="$tmp/layer" \
        SKWD_COMPAT_DRM_ROOT="$tmp/drm-i915" \
        bash "$COMPAT_WRAPPER" \
        --assignment '{"kind":"static","source":"caelestia-digital/a.png","transition":{"effect":"drawing"}}' \
        --stream 'fd=3,size=2880x1920,fps=30,output=eDP-1,frame_fd=4' \
        --stream 'fd=5,size=2560x1440,fps=30,output=DP-1,frame_fd=6'
    )" || fail "compat wrapper failed for i915 GPU stream"
    assert_contains "$output" "gpu=0" "i915 Intel GPUs must keep the CPU fallback"
    assert_contains "$output" "size=1280x852,fps=30" \
        "CPU fallback must still cap shared transitions"

    output="$(
        SKWD_PAPER_REAL_BIN="$fake_bin" \
        SKWD_PAPER_PLASMA_GPU_STREAM=1 \
        SKWD_COMPAT_GPU_STREAM=0 \
        SKWD_COMPAT_LAYER_DIR="$tmp/layer" \
        SKWD_COMPAT_DRM_ROOT="$tmp/drm" \
        bash "$COMPAT_WRAPPER" \
        --assignment '{"kind":"static","source":"caelestia-digital/a.png","transition":{"effect":"drawing"}}' \
        --stream 'fd=3,size=2880x1920,fps=30,output=eDP-1,frame_fd=4' \
        --stream 'fd=5,size=2560x1440,fps=30,output=DP-1,frame_fd=6'
    )" || fail "compat wrapper failed with GPU stream disabled"
    assert_contains "$output" "gpu=0" "SKWD_COMPAT_GPU_STREAM=0 must force the CPU stream"
    assert_contains "$output" "size=1280x852,fps=30" \
        "explicit CPU fallback must still cap shared transitions"

    output="$(
        SKWD_PAPER_REAL_BIN="$fake_bin" \
        SKWD_PAPER_PLASMA_GPU_STREAM=0 \
        SKWD_COMPAT_LAYER_DIR="$tmp/layer" \
        SKWD_COMPAT_DRM_ROOT="$tmp/drm" \
        bash "$COMPAT_WRAPPER" \
        --assignment '{"kind":"static","source":"caelestia-digital/a.png","transition":{"effect":"drawing"}}' \
        --stream 'fd=3,size=2880x1920,fps=30,output=eDP-1,frame_fd=4' \
        --stream 'fd=5,size=2560x1440,fps=30,output=DP-1,frame_fd=6'
    )" || fail "compat wrapper failed when the plugin disables the GPU stream"
    assert_contains "$output" "gpu=0" "plugin GPU stream opt-out must keep the CPU stream"
    assert_contains "$output" "size=1280x852,fps=30" \
        "plugin GPU stream opt-out must still cap shared transitions"

    output="$(
        SKWD_PAPER_REAL_BIN="$fake_bin" \
        SKWD_PAPER_PLASMA_GPU_STREAM=1 \
        SKWD_COMPAT_LAYER_DIR="$tmp/missing-layer" \
        SKWD_COMPAT_DRM_ROOT="$tmp/drm" \
        bash "$COMPAT_WRAPPER" \
        --assignment '{"kind":"static","source":"caelestia-digital/a.png","transition":{"effect":"drawing"}}' \
        --stream 'fd=3,size=2880x1920,fps=30,output=eDP-1,frame_fd=4' \
        --stream 'fd=5,size=2560x1440,fps=30,output=DP-1,frame_fd=6'
    )" || fail "compat wrapper failed without a layer"
    assert_contains "$output" "gpu=0" "missing GPU stream layer must keep the CPU fallback"
    assert_not_contains "$output" "VK_LAYER_SKWD_gpu_stream" \
        "missing layer must not force the GPU stream layer"
}

test_export_installs_gpu_stream_layer() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/user-config" "$tmp/walls/caelestia-digital" "$tmp/bin"
    : > "$tmp/walls/caelestia-digital/a_house_in_the_snow.png"
    cat > "$tmp/bin/cc" <<'EOF'
#!/bin/bash
out=""
prev=""
for arg in "$@"; do
    if [[ "$prev" == "-o" ]]; then
        out="$arg"
    fi
    prev="$arg"
done
[[ -n "$out" ]] || exit 1
printf 'fake layer\n' > "$out"
EOF
    chmod +x "$tmp/bin/cc"

    (
        export CAELESTIA_CONFIG_DIR="$REPO_ROOT/shell/scripts/plasma-config"
        export CAELESTIA_USER_CONFIG_DIR="$tmp/user-config"
        export CAELESTIA_WALLPAPERS_DIR="$tmp/walls"
        export CAELESTIA_TEST_MODE=1
        export PATH="$tmp/bin:$PATH"
        export CC=cc
        bash "$EXPORT_SCRIPT" skwd >/dev/null
    ) || fail "export-plasma-config.sh skwd failed to install GPU stream layer"

    python3 - "$tmp/user-config" <<'PY' || fail "export should install the GPU stream layer manifest"
import json
import os
import sys

layer_dir = os.path.join(sys.argv[1], "caelestia", "skwd-gpu-stream")
so = os.path.join(layer_dir, "libskwd_gpu_stream.so")
manifest = os.path.join(layer_dir, "VK_LAYER_SKWD_gpu_stream.json")
assert os.path.isfile(so), so
data = json.load(open(manifest, encoding="utf-8"))
layer = data.get("layer", {})
assert layer.get("name") == "VK_LAYER_SKWD_gpu_stream", layer
assert layer.get("library_path") == so, layer
assert os.path.isabs(layer["library_path"]), layer
PY
}

test_gpu_stream_layer_source_compiles() {
    local tmp compiler
    tmp="$(new_tmpdir)"
    for compiler in "${CC:-}" cc gcc clang; do
        [[ -n "$compiler" ]] || continue
        command -v "$compiler" >/dev/null 2>&1 || continue
        if ! "$compiler" -Wall -Wextra -Werror -shared -fPIC -o "$tmp/libskwd_gpu_stream.so" \
            "$REPO_ROOT/shell/scripts/skwd-gpu-stream/layer.c" 2>"$tmp/err"; then
            fail "GPU stream layer must compile standalone: $(cat "$tmp/err")"
        fi
        return 0
    done
    skip_test "no C compiler available"
}

run_adopt_with_mock_server() {
    local tmp="$1" systemctl_body="$2" path_override="${3:-}"
    mkdir -p "$tmp/config/skwd-wall-v2" "$tmp/models" "$tmp/bin" "$tmp/runtime"
    cat > "$tmp/config/skwd-wall-v2/config.json" <<'EOF'
{"drawing": {"enabled": false, "autoPrepare": true, "wallpapers": {"static:caelestia-digital/a.png": true}}}
EOF
    printf '{}\n' > "$tmp/models/pack.json"
    local socket_path="$tmp/runtime/wall.sock"

    python3 - "$socket_path" <<'PY' &
import json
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
        if ! kill -0 "$server_pid" 2>/dev/null; then
            wait "$server_pid" 2>/dev/null || true
            return 1
        fi
        sleep 0.1
    done
    if [[ ! -S "$socket_path" ]]; then
        kill "$server_pid" 2>/dev/null || true
        wait "$server_pid" 2>/dev/null || true
        return 1
    fi

    stub_bin "$tmp/bin" systemctl "$systemctl_body"
    stub_bin "$tmp/bin" notify-send "printf '%s\\n' \"\$@\" >> \"$tmp/notify.log\""

    local rc=0
    (
        export XDG_CONFIG_HOME="$tmp/config"
        export SKWD_DRAWING_HOME="$tmp/models"
        export SKWD_WALL_V2_SOCK="$socket_path"
        export XDG_RUNTIME_DIR="$tmp/runtime"
        export PATH="${path_override:-$tmp/bin:$PATH}"
        bash "$ADOPT_SCRIPT"
    ) || rc=$?

    kill "$server_pid" 2>/dev/null || true
    wait "$server_pid" 2>/dev/null || true
    return "$rc"
}

test_adopt_script_registers_pack_and_restarts_daemon() {
    local tmp
    tmp="$(new_tmpdir)"
    run_adopt_with_mock_server "$tmp" "printf '%s\\n' \"\$*\" >> \"$tmp/restart.log\"" \
        || fail "adopt-skwd-drawing-pack.sh should succeed"

    assert_file_contains "$tmp/restart.log" "try-restart skwd-walld.service" \
        "adoption should restart skwd-walld so autoPrepare scans and runs"
    local expected_notify
    expected_notify=$'-a\nCaelestia\n-u\nnormal\nPreparing Drawing wallpapers\nPreparing bundled wallpapers for Drawing transitions. This runs in the background and may take some time.'
    assert_eq "$expected_notify" "$(cat "$tmp/notify.log" 2>/dev/null || true)" \
        "adoption notification should send exact notify-send arguments"
}

test_adopt_script_skips_notification_when_restart_fails() {
    local tmp
    tmp="$(new_tmpdir)"
    run_adopt_with_mock_server "$tmp" '[[ "${2:-}" == "is-active" ]] && exit 0; exit 1' \
        || fail "adopt-skwd-drawing-pack.sh should still exit 0 when try-restart fails"

    assert_file_missing "$tmp/notify.log" \
        "failed skwd-walld restart must not send the started notification"
}

test_adopt_script_skips_notification_when_service_inactive() {
    local tmp
    tmp="$(new_tmpdir)"
    run_adopt_with_mock_server "$tmp" "printf '%s\\n' \"\$*\" >> \"$tmp/systemctl.log\"; [[ \"\${2:-}\" == \"is-active\" ]] && exit 3; exit 0" \
        || fail "adopt-skwd-drawing-pack.sh should exit 0 when service is inactive"

    assert_file_missing "$tmp/notify.log" \
        "inactive skwd-walld.service must not send the started notification"
    assert_file_not_contains "$tmp/systemctl.log" "try-restart" \
        "inactive skwd-walld.service must not trigger try-restart"
}

test_adopt_script_skips_notification_without_timeout() {
    local tmp tool
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/minbin"
    for tool in bash python3 id; do
        ln -s "$(command -v "$tool")" "$tmp/minbin/$tool"
    done
    run_adopt_with_mock_server "$tmp" "exit 0" "$tmp/bin:$tmp/minbin" \
        || fail "adopt-skwd-drawing-pack.sh should exit 0 when timeout is unavailable"

    assert_file_missing "$tmp/notify.log" \
        "missing timeout must skip notify-send to avoid unbounded blocking"
}

test_drawing_adoption_startup_task_runs_helper() {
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
        bash "$ADOPT_TASK" >/dev/null
    ) || fail "Drawing adoption startup task failed"

    assert_file_contains "$tmp/adopt.log" "called" \
        "startup task should run the Drawing pack adoption helper"
}

test_adopt_script_asks_for_retry_when_socket_missing() {
    local tmp rc
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/config/skwd-wall-v2" "$tmp/models" "$tmp/runtime"
    cat > "$tmp/config/skwd-wall-v2/config.json" <<'EOF'
{"drawing": {"enabled": false, "autoPrepare": true, "wallpapers": {"static:caelestia-digital/a.png": true}}}
EOF
    printf '{}\n' > "$tmp/models/pack.json"

    rc=0
    (
        export XDG_CONFIG_HOME="$tmp/config"
        export SKWD_DRAWING_HOME="$tmp/models"
        export SKWD_WALL_V2_SOCK="$tmp/runtime/missing.sock"
        export SKWD_ADOPT_TIMEOUT=0.1
        bash "$ADOPT_SCRIPT"
    ) || rc=$?

    assert_eq 2 "$rc" "adoption should exit 2 so the startup task retries when the daemon is not ready"
}

test_drawing_adoption_startup_task_enables_daemon() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin" "$tmp/config/skwd-wall-v2" "$tmp/scripts"
    echo '{}' > "$tmp/config/skwd-wall-v2/config.json"
    stub_bin "$tmp/bin" systemctl "printf '%s\\n' \"\$*\" >> \"$tmp/systemctl.log\""

    (
        export XDG_CONFIG_HOME="$tmp/config"
        export SCRIPTS_DIR="$tmp/scripts"
        export PATH="$tmp/bin:$PATH"
        bash "$ADOPT_TASK" >/dev/null
    ) || fail "Drawing adoption startup task failed"

    assert_file_contains "$tmp/systemctl.log" "enable --now skwd-walld.service" \
        "startup task should enable the skwd-walld user service"
}

test_drawing_adoption_startup_task_propagates_retry() {
    local tmp rc
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/config/skwd-wall-v2" "$tmp/scripts"
    echo '{}' > "$tmp/config/skwd-wall-v2/config.json"
    cat > "$tmp/scripts/adopt-skwd-drawing-pack.sh" <<'EOF'
#!/bin/sh
exit 2
EOF
    rc=0
    (
        export XDG_CONFIG_HOME="$tmp/config"
        export SCRIPTS_DIR="$tmp/scripts"
        bash "$ADOPT_TASK" >/dev/null
    ) || rc=$?

    assert_eq 2 "$rc" "startup task should propagate retry exit code 2"
}

test_adopt_script_skips_restart_when_drawing_disabled() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/config/skwd-wall-v2" "$tmp/models" "$tmp/bin"
    cat > "$tmp/config/skwd-wall-v2/config.json" <<'EOF'
{"drawing": {"enabled": false, "autoPrepare": true}}
EOF
    printf '{}\n' > "$tmp/models/pack.json"
    stub_bin "$tmp/bin" systemctl "printf '%s\\n' \"\$*\" >> \"$tmp/systemctl.log\""
    stub_bin "$tmp/bin" notify-send "printf '%s\\n' \"\$*\" >> \"$tmp/notify.log\""

    (
        export XDG_CONFIG_HOME="$tmp/config"
        export SKWD_DRAWING_HOME="$tmp/models"
        export PATH="$tmp/bin:$PATH"
        bash "$ADOPT_SCRIPT" >/dev/null
    ) || fail "adopt-skwd-drawing-pack.sh should skip cleanly when Drawing is disabled"

    assert_file_missing "$tmp/systemctl.log" \
        "disabled Drawing must not restart skwd-walld"
    assert_file_missing "$tmp/notify.log" \
        "disabled Drawing must not send the started notification"
}

test_startup_tasks_registers_drawing_adoption() {
    assert_contains "$(cat "$STARTUP_TASKS_QML")" '"09-skwd-drawing-pack"' \
        "StartupTasks.qml should register the Drawing adoption task"
    assert_contains "$(cat "$STARTUP_TASKS_QML")" 'if [[ "$rc" -ne 2 ]]' \
        "StartupTasks.qml should retry tasks that exit 2"
}

run_tests
