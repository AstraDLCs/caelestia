#!/bin/sh
# Route static Plasma wallpapers through the CPU frame stream.
# skwd-paper-plasma beta.29 imports its GPU stream as linear memory, which
# renders tiled on some drivers (for example Intel Arc), and passes empty GPU
# UUID variables when the CPU stream is selected.

force_cpu=0
prev=
for arg in "$@"; do
    if [ "$prev" = "--assignment" ]; then
        case "$arg" in
            *'"kind":"static"'*|*'"kind": "static"'*) force_cpu=1 ;;
            *) ;;
        esac
    fi
    prev=$arg
done

if [ "$force_cpu" = 1 ]; then
    SKWD_PAPER_PLASMA_GPU_STREAM=0
    export SKWD_PAPER_PLASMA_GPU_STREAM
fi

[ -n "${SKWD_PAPER_PLASMA_DEVICE_UUID:-}" ] || unset SKWD_PAPER_PLASMA_DEVICE_UUID
[ -n "${SKWD_PAPER_PLASMA_DRIVER_UUID:-}" ] || unset SKWD_PAPER_PLASMA_DRIVER_UUID

if [ -n "${SKWD_PAPER_REAL_BIN:-}" ]; then
    exec "$SKWD_PAPER_REAL_BIN" "$@"
fi

for candidate in /usr/bin/skwd-paper-v2 /usr/local/bin/skwd-paper-v2; do
    if [ -x "$candidate" ]; then
        exec "$candidate" "$@"
    fi
done

if real="$(command -v skwd-paper-v2 2>/dev/null)" && [ -n "$real" ]; then
    exec "$real" "$@"
fi

echo "skwd-paper-v2-compat.sh: skwd-paper-v2 not found" >&2
exit 127
