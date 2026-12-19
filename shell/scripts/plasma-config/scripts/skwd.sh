#!/usr/bin/env bash
# skwd Wallpaper & Configuration Helper

apply_skwd_wallpaper() {
    if [[ -z "${CAELESTIA_TEST_MODE:-}" && "$USER_CONFIG_DIR" != "/tmp/"* ]] && command -v skwd-helm >/dev/null 2>&1; then
        local curr_wall
        curr_wall="$(skwd-helm current 2>/dev/null | cut -f2- || true)"
        if [[ -z "$curr_wall" ]]; then
            local cache_json="${XDG_CACHE_HOME:-$HOME/.cache}/skwd-wall-v2/last-applied.json"
            if [[ -f "$cache_json" ]]; then
                curr_wall="$(python3 -c "import json; print(json.load(open('$cache_json')).get('any', {}).get('path', ''))" 2>/dev/null || true)"
            fi
        fi
        if [[ -n "$curr_wall" && -f "$curr_wall" ]]; then
            skwd-helm apply "$curr_wall" >/dev/null 2>&1 || true
        fi
    fi
}

resolve_skwd_wallpapers_dir() {
    local configured pictures=""
    configured="$(python3 -c "
import json, os, sys
from pathlib import Path
try:
    data = json.loads(Path(sys.argv[1]).read_text())
except Exception:
    data = {}
paths = data.get('paths') if isinstance(data, dict) else None
value = paths.get('wallpaper', '') if isinstance(paths, dict) else ''
if isinstance(value, str) and value.strip():
    print(os.path.expanduser(os.path.expandvars(value.strip())))
" "$USER_CONFIG_DIR/skwd-wall-v2/config.json" 2>/dev/null || true)"
    if [[ -n "$configured" ]]; then
        printf '%s\n' "$configured"
        return 0
    fi

    if [[ -n "${CAELESTIA_WALLPAPERS_DIR:-}" ]]; then
        printf '%s\n' "$CAELESTIA_WALLPAPERS_DIR"
    elif [[ -n "${XDG_PICTURES_DIR:-}" ]]; then
        printf '%s/Wallpapers\n' "$XDG_PICTURES_DIR"
    elif command -v xdg-user-dir >/dev/null 2>&1 && pictures="$(xdg-user-dir PICTURES 2>/dev/null)" && [[ -n "$pictures" ]]; then
        printf '%s/Wallpapers\n' "$pictures"
    else
        printf '%s/Pictures/Wallpapers\n' "$HOME"
    fi
}

resolve_skwd_paper_compat_source() {
    local base_dir="" candidate
    base_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." 2>/dev/null && pwd)" || base_dir=""
    for candidate in \
        "${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/caelestia/scripts/skwd-paper-v2-compat.sh" \
        "$HOME/.config/quickshell/caelestia/scripts/skwd-paper-v2-compat.sh" \
        "/etc/xdg/quickshell/caelestia/scripts/skwd-paper-v2-compat.sh" \
        "${SCRIPT_DIR:-}/skwd-paper-v2-compat.sh" \
        "$base_dir/skwd-paper-v2-compat.sh"; do
        if [[ -n "$candidate" && -f "$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
}

install_skwd_paper_compat_wrapper() {
    local source="$1"
    local target="$USER_CONFIG_DIR/caelestia/skwd-paper-v2-compat.sh"
    [[ -n "$source" ]] || return 1
    if [[ -x "$target" ]] && cmp -s "$source" "$target" 2>/dev/null; then
        printf '%s\n' "$target"
        return 0
    fi
    local tmp="${target}.tmp.$$"
    if mkdir -p "${target%/*}" 2>/dev/null && \
       cp "$source" "$tmp" 2>/dev/null && \
       chmod 755 "$tmp" 2>/dev/null && \
       mv -f "$tmp" "$target" 2>/dev/null; then
        printf '%s\n' "$target"
        return 0
    fi
    rm -f "$tmp" 2>/dev/null || true
    if [[ -x "$source" ]]; then
        printf '%s\n' "$source"
        return 0
    fi
    return 1
}

resolve_skwd_gpu_layer_source() {
    local wrapper_source="${1:-}" base_dir="" candidate
    if [[ -n "$wrapper_source" ]]; then
        candidate="$(dirname "$wrapper_source")/skwd-gpu-stream/layer.c"
        if [[ -f "$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    fi
    base_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." 2>/dev/null && pwd)" || base_dir=""
    for candidate in \
        "${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/caelestia/scripts/skwd-gpu-stream/layer.c" \
        "$HOME/.config/quickshell/caelestia/scripts/skwd-gpu-stream/layer.c" \
        "/etc/xdg/quickshell/caelestia/scripts/skwd-gpu-stream/layer.c" \
        "${SCRIPT_DIR:-}/skwd-gpu-stream/layer.c" \
        "$base_dir/skwd-gpu-stream/layer.c"; do
        if [[ -n "$candidate" && -f "$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
}

install_skwd_gpu_stream_layer() {
    local source="$1"
    local target_dir="$USER_CONFIG_DIR/caelestia/skwd-gpu-stream"
    local so="$target_dir/libskwd_gpu_stream.so"
    local manifest="$target_dir/VK_LAYER_SKWD_gpu_stream.json"
    local compiler="" candidate
    [[ -n "$source" && -r "$source" ]] || return 1
    mkdir -p "$target_dir" 2>/dev/null || return 1
    for candidate in "${CC:-}" cc gcc clang; do
        [[ -n "$candidate" ]] || continue
        if command -v "$candidate" >/dev/null 2>&1; then
            compiler="$candidate"
            break
        fi
    done
    if [[ -n "$compiler" ]] && { [[ ! -f "$so" ]] || [[ "$source" -nt "$so" ]]; }; then
        local tmp_so="${so}.tmp.$$"
        if "$compiler" -shared -fPIC -O2 -o "$tmp_so" "$source" 2>/dev/null; then
            if chmod 755 "$tmp_so" 2>/dev/null && mv -f "$tmp_so" "$so" 2>/dev/null; then
                :
            else
                rm -f "$tmp_so" 2>/dev/null || true
            fi
        else
            rm -f "$tmp_so" 2>/dev/null || true
        fi
    fi
    [[ -f "$so" ]] || return 1
    local abs_dir
    abs_dir="$(cd "$target_dir" 2>/dev/null && pwd)" || abs_dir="$target_dir"
    local tmp_manifest="${manifest}.tmp.$$"
    cat > "$tmp_manifest" <<EOF
{
  "file_format_version": "1.0.0",
  "layer": {
    "name": "VK_LAYER_SKWD_gpu_stream",
    "type": "GLOBAL",
    "library_path": "$abs_dir/libskwd_gpu_stream.so",
    "api_version": "1.4.0",
    "implementation_version": "1",
    "description": "Match Intel iris GL memory layout for SKWD GPU stream exports",
    "functions": {
      "vkGetInstanceProcAddr": "layer_GetInstanceProcAddr",
      "vkGetDeviceProcAddr": "layer_GetDeviceProcAddr"
    }
  }
}
EOF
    if mv -f "$tmp_manifest" "$manifest" 2>/dev/null; then
        printf '%s\n' "$target_dir"
        return 0
    fi
    rm -f "$tmp_manifest" 2>/dev/null || true
    return 1
}

apply_skwd_drawing_defaults() {
    local config_file="$USER_CONFIG_DIR/skwd-wall-v2/config.json"
    local walls_dir pack_dir source_wrapper wrapper
    [[ -f "$config_file" ]] || return 0
    command -v python3 >/dev/null 2>&1 || return 0

    walls_dir="$(resolve_skwd_wallpapers_dir)"
    pack_dir="$walls_dir/caelestia-digital"
    source_wrapper="$(resolve_skwd_paper_compat_source || true)"
    wrapper="$(install_skwd_paper_compat_wrapper "$source_wrapper" || true)"
    layer_source="$(resolve_skwd_gpu_layer_source "$source_wrapper" || true)"
    install_skwd_gpu_stream_layer "$layer_source" >/dev/null 2>&1 || true

    python3 - "$config_file" "$pack_dir" "$wrapper" <<'PY'
import json
import os
import sys
from pathlib import Path

config_path = Path(sys.argv[1])
pack_dir = Path(sys.argv[2])
wrapper = sys.argv[3]
extensions = {".png", ".jpg", ".jpeg", ".webp", ".gif"}

try:
    data = json.loads(config_path.read_text())
except Exception:
    sys.exit(0)

if not isinstance(data, dict):
    sys.exit(0)

drawing = data.get("drawing")
if not isinstance(drawing, dict):
    drawing = {}
    data["drawing"] = drawing

drawing.setdefault("enabled", False)
drawing.setdefault("autoPrepare", True)
drawing.setdefault("durationMs", 1200)
wallpapers = drawing.get("wallpapers")
if not isinstance(wallpapers, dict):
    wallpapers = {}

if pack_dir.is_dir():
    for entry in sorted(pack_dir.iterdir()):
        if entry.is_file() and entry.suffix.lower() in extensions:
            wallpapers.setdefault(f"static:caelestia-digital/{entry.name}", True)

drawing["wallpapers"] = wallpapers

transition = data.get("transition")
if not isinstance(transition, dict):
    transition = {}
    data["transition"] = transition
transition.setdefault("fps", 30)

if wrapper:
    paths = data.get("paths")
    if not isinstance(paths, dict):
        paths = {}
        data["paths"] = paths
    paper_bin = paths.get("paperBin")
    if (
        not isinstance(paper_bin, str)
        or not paper_bin.strip()
        or not os.path.isfile(paper_bin)
        or not os.access(paper_bin, os.X_OK)
    ):
        paths["paperBin"] = wrapper

tmp_path = config_path.with_name(f"{config_path.name}.{os.getpid()}.tmp")
try:
    tmp_path.write_text(json.dumps(data, indent=2) + "\n")
    tmp_path.replace(config_path)
except Exception:
    tmp_path.unlink(missing_ok=True)
    raise
PY
}

merge_skwd_config() {
    local default_config="$1" target_config="$2"
    if [[ ! -f "$target_config" ]]; then
        cp "$default_config" "$target_config"
        return 0
    fi
    command -v python3 >/dev/null 2>&1 || return 0
    python3 - "$default_config" "$target_config" <<'PY'
import json
import os
import sys
from pathlib import Path

default_path = Path(sys.argv[1])
target_path = Path(sys.argv[2])

try:
    defaults = json.loads(default_path.read_text())
except Exception:
    sys.exit(0)

if not isinstance(defaults, dict):
    sys.exit(0)

try:
    current = json.loads(target_path.read_text())
except Exception:
    current = {}

if not isinstance(current, dict):
    current = {}

def merge(default, value):
    if isinstance(default, dict):
        if not isinstance(value, dict):
            value = {}
        for key, child in default.items():
            if key in value:
                value[key] = merge(child, value[key])
            else:
                value[key] = child
        return value
    return value

merge(defaults, current)

tmp_path = target_path.with_name(f"{target_path.name}.{os.getpid()}.tmp")
try:
    tmp_path.write_text(json.dumps(current, indent=2) + "\n")
    tmp_path.replace(target_path)
except Exception:
    tmp_path.unlink(missing_ok=True)
    raise
PY
}

export_skwd() {
    echo "Exporting skwd-wall-v2 configuration..."
    mkdir -p "$USER_CONFIG_DIR/skwd-wall-v2"
    merge_skwd_config "$CONFIG_DIR/skwd-wall-v2/config.json" "$USER_CONFIG_DIR/skwd-wall-v2/config.json"
    apply_skwd_drawing_defaults
    echo "✓ skwd-wall-v2 config exported to $USER_CONFIG_DIR/skwd-wall-v2/config.json"
}

handle_skwd_command() {
    local action="${1:-export}"
    shift || true

    case "$action" in
        export|sync)
            export_skwd
            apply_skwd_wallpaper
            ;;
        apply)
            apply_skwd_wallpaper
            ;;
        *)
            export_skwd
            apply_skwd_wallpaper
            ;;
    esac
}
