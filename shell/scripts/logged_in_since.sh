#!/bin/sh
# Succeeds when the graphical session began after <file> was last written: the user has logged
# out and back in since, so a logout that file asked for has happened. Anything this cannot
# read (no file, no systemd user session) answers no, which keeps asking for the logout.

file="$1"
[ -n "$file" ] && [ -f "$file" ] || exit 1
written="$(stat -c %Y "$file" 2>/dev/null)" || exit 1
started="$(systemctl --user show -P ActiveEnterTimestamp --timestamp=unix graphical-session.target 2>/dev/null)"
started="${started#@}"
case "$written$started" in
    '' | *[!0-9]*) exit 1 ;;
esac
[ -n "$started" ] && [ -n "$written" ] && [ "$started" -gt "$written" ]
