#!/usr/bin/env bash

set -euo pipefail

TYPE_BUG="bug"
TYPE_FEATURE="feature"
TYPE_TASK="task"
TYPE_FALLBACK="$TYPE_TASK"

title_tag() {
    local title="$1" head

    if [[ "$title" == \[*\]* ]]; then
        head="${title#\[}"
        printf '%s' "${head%%\]*}"
        return 0
    fi

    if [[ "$title" == *:* ]]; then
        head="${title%%:*}"
        head="${head%%(*}"
        if [[ "$head" =~ ^[a-z]+$ ]]; then
            printf '%s' "$head"
            return 0
        fi
    fi

    return 1
}

type_for_tag() {
    case "$1" in
        bug | bugs | bugfix | defect | fix | fixes | regression | crash)
            printf '%s\n' "$TYPE_BUG"
            ;;
        feature | features | feat | enhancement | fr | request | "feature request")
            printf '%s\n' "$TYPE_FEATURE"
            ;;
        help | "help needed" | "help wanted" | question | support | assistance | "how to" | howto)
            printf '%s\n' "$TYPE_TASK"
            ;;
        *)
            return 1
            ;;
    esac
}

type_for_title_keywords() {
    case "$1" in
        *crash* | *broken* | *broke* | *"not working"* | *"doesn't work"* | *"does not work"* | *"won't work"* | \
            *freeze* | *frozen* | *hang* | *fail* | *error* | *regression* | *stuck* | *"no longer"* | \
            *silently* | *flicker* | *unresponsive* | *segfault*)
            printf '%s\n' "$TYPE_BUG"
            ;;
        *"feature request"* | *enhancement* | *"please add"* | *"add support"* | *"support for"* | \
            *"would be nice"* | *"ability to"* | *"add a "* | *"add an "*)
            printf '%s\n' "$TYPE_FEATURE"
            ;;
        *"how do i"* | *"how to"* | *question* | *help*)
            printf '%s\n' "$TYPE_TASK"
            ;;
        *)
            return 1
            ;;
    esac
}

main() {
    if [[ $# -ne 1 ]]; then
        printf 'usage: %s "<issue title>"\n' "${0##*/}" >&2
        return 2
    fi

    local title="${1,,}" tag type_name
    cat >/dev/null

    if tag="$(title_tag "$title")" && type_name="$(type_for_tag "$tag")"; then
        printf '%s\n' "$type_name"
        return 0
    fi

    if type_name="$(type_for_title_keywords "$title")"; then
        printf '%s\n' "$type_name"
        return 0
    fi

    printf '%s\n' "$TYPE_FALLBACK"
}

main "$@"
