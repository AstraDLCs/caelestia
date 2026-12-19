#!/usr/bin/env bash
# Route static Plasma wallpapers through the CPU frame stream.
# skwd-paper-plasma beta.29 imports its GPU stream as linear memory, which
# renders tiled on some drivers (for example Intel Arc), and passes empty GPU
# UUID variables when the CPU stream is selected.
# Static transitions are rendered at a lower resolution so the CPU frame pipes
# stay smooth on multi-monitor setups; the final still is presented at full size.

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
    cap="${SKWD_COMPAT_STREAM_MAX_EDGE:-768}"
    if [[ ! "$cap" =~ ^[0-9]+$ ]] || (( cap < 16 )); then
        cap=768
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

force_cpu=0
has_transition=0
prev=
for arg in "$@"; do
    if [[ "$prev" == "--assignment" ]]; then
        case "$arg" in
            *'"kind":"static"'*|*'"kind": "static"'*) force_cpu=1 ;;
        esac
        case "$arg" in
            *'"transition":'*|*'"transition" :'*) has_transition=1 ;;
        esac
    fi
    prev=$arg
done

if [[ "$force_cpu" == 1 ]]; then
    SKWD_PAPER_PLASMA_GPU_STREAM=0
    export SKWD_PAPER_PLASMA_GPU_STREAM
fi

[ -n "${SKWD_PAPER_PLASMA_DEVICE_UUID:-}" ] || unset SKWD_PAPER_PLASMA_DEVICE_UUID
[ -n "${SKWD_PAPER_PLASMA_DRIVER_UUID:-}" ] || unset SKWD_PAPER_PLASMA_DRIVER_UUID

if [[ "$force_cpu" == 1 && "$has_transition" == 1 ]]; then
    capped=()
    prev=
    for arg in "$@"; do
        if [[ "$prev" == "--stream" ]]; then
            arg="$(cap_stream_size "$arg")"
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
