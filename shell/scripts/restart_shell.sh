#!/bin/bash

# Do not replace this with the CLI's `caelestia shell -d`: that daemonises,
# which points the shell's stdio at /dev/null, and every application launched
# from the shell then inherits a stdout that goes nowhere. Vesktop deadlocks
# when a call starts in exactly that state (issue #402, reproducible with
# `vesktop >/dev/null 2>&1`).

if command -v systemctl >/dev/null 2>&1; then
    exec systemctl --user restart caelestia-shell.service
fi

exit 1

