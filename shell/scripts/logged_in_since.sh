#!/bin/sh

file="$1"
[ -n "$file" ] && [ -f "$file" ] || exit 1
written="$(stat -c %Y "$file" 2>/dev/null)" || exit 1
started="$(systemctl --user show -P ActiveEnterTimestamp --timestamp=unix graphical-session.target 2>/dev/null)"
started="${started#@}"
case "$written$started" in
    '' | *[!0-9]*) exit 1 ;;
esac
[ -n "$started" ] && [ -n "$written" ] && [ "$started" -gt "$written" ]
