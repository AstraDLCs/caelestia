#!/usr/bin/env bash
# Route static wallpapers through the CPU frame stream by default.
# skwd-paper-plasma beta.29 exports transition frames as OPAQUE_FD Vulkan
# images and imports them into OpenGL via GL_EXT_memory_object_fd. On Intel
# Gen20+ GPUs (xe driver) Mesa's Vulkan and OpenGL drivers choose different
# memory tilings for that image, so the GPU stream renders a tiled mosaic during
# Drawing transitions.
#
# When the GPU stream compatibility layer (skwd-gpu-stream/layer.c, installed
# next to this script by the export helper) is available on an Intel xe GPU,
# static wallpapers stay on the GPU stream at full resolution with the layer
# loaded. Otherwise static wallpapers use the CPU stream, empty GPU UUID
# variables are stripped, and shared multi-output transitions are downscaled so
# the CPU frame pipes stay smooth.

cap_stream_size() {
    local arg="$1" prefix rest size suffix w h cap
    if [[ "$arg" != *"size="* ]]; then
        printf '%s\n' "$arg"
        return 0
    fi
    prefix="${arg%%size=*}"
    rest="${arg#*size=}"
    size="${rest%%,*}"
    if [[ "$rest" == *,* ]]; then
        suffix=",${rest#*,}"
    else
        suffix=""
    fi
    if [[ "$size" != *x* ]]; then
        printf '%s\n' "$arg"
        return 0
    fi
    w="${size%x*}"
    h="${size#*x}"
    if [[ ! "$w" =~ ^[0-9]+$ || ! "$h" =~ ^[0-9]+$ ]]; then
        printf '%s\n' "$arg"
        return 0
    fi
    cap="${SKWD_COMPAT_STREAM_MAX_EDGE:-1280}"
    if [[ ! "$cap" =~ ^[0-9]+$ ]] || (( cap < 16 )); then
        cap=1280
    fi
    if (( w >= h && w > cap )); then
        h=$(( (h * cap + w / 2) / w ))
        w=$cap
    elif (( h > w && h > cap )); then
        w=$(( (w * cap + h / 2) / h ))
        h=$cap
    fi
    if (( w < 16 )); then
        w=16
    fi
    if (( h < 16 )); then
        h=16
    fi
    if (( w > 16 && w % 2 != 0 )); then
        w=$(( w - 1 ))
    fi
    if (( h > 16 && h % 2 != 0 )); then
        h=$(( h - 1 ))
    fi
    printf '%s\n' "${prefix}size=${w}x${h}${suffix}"
}

static_assignment=0
has_transition=0
stream_count=0
prev=
for arg in "$@"; do
    if [[ "$prev" == "--assignment" ]]; then
        case "$arg" in
            *'"kind":"static"'*|*'"kind": "static"'*) static_assignment=1 ;;
        esac
        case "$arg" in
            *'"transition":'*|*'"transition" :'*) has_transition=1 ;;
        esac
    fi
    if [[ "$arg" == "--stream" || "$arg" == --stream=* ]]; then
        stream_count=$((stream_count + 1))
    fi
    prev=$arg
done

script_dir="$(dirname "${BASH_SOURCE[0]:-$0}")"
if ! script_dir="$(cd "$script_dir" 2>/dev/null && pwd)"; then
    script_dir=""
fi
layer_dir="${SKWD_COMPAT_LAYER_DIR:-${script_dir:+$script_dir/skwd-gpu-stream}}"

layer_ready() {
    [[ -n "$layer_dir" && -f "$layer_dir/libskwd_gpu_stream.so" && -f "$layer_dir/VK_LAYER_SKWD_gpu_stream.json" ]]
}

intel_xe_gpu() {
    local drm_root="${SKWD_COMPAT_DRM_ROOT:-/sys/class/drm}" device vendor driver
    for device in "$drm_root"/renderD*/device; do
        [[ -r "$device/vendor" ]] || continue
        vendor="$(cat "$device/vendor" 2>/dev/null || true)"
        [[ "$vendor" == "0x8086" ]] || continue
        driver="$(basename "$(readlink -f "$device/driver" 2>/dev/null || true)" 2>/dev/null || true)"
        [[ "$driver" == "xe" ]] && return 0
    done
    return 1
}

gpu_stream=0
if [[ "$static_assignment" == 1 && "${SKWD_PAPER_PLASMA_GPU_STREAM:-}" == 1 ]] && layer_ready; then
    case "${SKWD_COMPAT_GPU_STREAM:-auto}" in
        0|false|off) gpu_stream=0 ;;
        1|true|on) gpu_stream=1 ;;
        *) intel_xe_gpu && gpu_stream=1 ;;
    esac
fi

if [[ "$gpu_stream" == 1 ]]; then
    export VK_LAYER_PATH="$layer_dir${VK_LAYER_PATH:+:$VK_LAYER_PATH}"
    case ",${VK_INSTANCE_LAYERS:-}," in
        *,VK_LAYER_SKWD_gpu_stream,*) ;;
        *) export VK_INSTANCE_LAYERS="VK_LAYER_SKWD_gpu_stream${VK_INSTANCE_LAYERS:+,$VK_INSTANCE_LAYERS}" ;;
    esac
    case ",${INTEL_DEBUG:-}," in
        *,noccs,*) ;;
        *,*) export INTEL_DEBUG="${INTEL_DEBUG:+$INTEL_DEBUG,}noccs" ;;
        *) export INTEL_DEBUG=noccs ;;
    esac
elif [[ "$static_assignment" == 1 ]]; then
    SKWD_PAPER_PLASMA_GPU_STREAM=0
    export SKWD_PAPER_PLASMA_GPU_STREAM
fi

[ -n "${SKWD_PAPER_PLASMA_DEVICE_UUID:-}" ] || unset SKWD_PAPER_PLASMA_DEVICE_UUID
[ -n "${SKWD_PAPER_PLASMA_DRIVER_UUID:-}" ] || unset SKWD_PAPER_PLASMA_DRIVER_UUID

if [[ "$gpu_stream" != 1 && "$static_assignment" == 1 && "$has_transition" == 1 && "$stream_count" -gt 1 ]]; then
    capped=()
    prev=
    for arg in "$@"; do
        if [[ "$prev" == "--stream" ]]; then
            arg="$(cap_stream_size "$arg")"
        elif [[ "$arg" == --stream=* ]]; then
            arg="--stream=$(cap_stream_size "${arg#--stream=}")"
        fi
        capped+=("$arg")
        prev=$arg
    done
    set -- "${capped[@]}"
fi

if [[ -n "${SKWD_PAPER_REAL_BIN:-}" ]]; then
    exec "$SKWD_PAPER_REAL_BIN" "$@"
fi

for candidate in /usr/bin/skwd-paper-v2 /usr/local/bin/skwd-paper-v2; do
    if [[ -x "$candidate" ]]; then
        exec "$candidate" "$@"
    fi
done

if real="$(command -v skwd-paper-v2 2>/dev/null)" && [[ -n "$real" ]]; then
    exec "$real" "$@"
fi

echo "skwd-paper-v2-compat.sh: skwd-paper-v2 not found" >&2
exit 127
