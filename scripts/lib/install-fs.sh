#!/usr/bin/env bash

regular_file() {
    [[ -f "$1" && ! -L "$1" ]]
}

tree_has_no_symlinks() {
    local dir="$1" found

    [[ -d "$dir" && ! -L "$dir" ]] || return 1
    found="$(find "$dir" -type l -print -quit 2>/dev/null)"
    [[ -z "$found" ]]
}

privileged_copy_file() {
    local src="$1" dest="$2" mode="${3:-0644}"

    regular_file "$src" || return 1
    [[ "$dest" == /* && "$dest" != *//* ]] || return 1
    caelestia_sudo dd if="$src" of="$dest" iflag=nofollow oflag=nofollow status=none 2>/dev/null || return 1
    caelestia_sudo chmod "$mode" "$dest" || return 1
}

staged_path_is_sensitive() {
    local rel="$1" normalized

    path_has_no_traversal "$rel" || return 0
    normalized="${rel#./}"
    case "$normalized" in
        bin/*|sbin/*|lib/*|lib64/*) normalized="usr/$normalized" ;;
    esac
    case "/$normalized/" in
        */systemd/*|*/udev/*|*/polkit-1/*|*/autostart/*|*/security/*) return 0 ;;
        */pam.d/*|*/sudoers/*|*/sudoers|*/tmpfiles.d/*|*/sysctl.d/*|*/binfmt.d/*|*/modprobe.d/*) return 0 ;;
        */modules-load.d/*|*/ld.so.conf.d/*|*/profile.d/*|*/ld.so.preload|*/init.d/*|*/cron*/) return 0 ;;
        */dbus-1/system.d/*|*/dbus-1/system-services/*) return 0 ;;
    esac
    case "$normalized" in
        etc/passwd|etc/shadow|etc/group|etc/gshadow|etc/sudoers|etc/ld.so.preload|etc/profile|etc/bash.bashrc|etc/environment) return 0 ;;
        usr/bin/sudo|usr/bin/su|usr/bin/dd|usr/bin/chmod|usr/bin/chown|usr/bin/install|usr/bin/cp|usr/bin/mv|usr/bin/rm|usr/bin/ln|usr/bin/bash|usr/bin/sh|usr/bin/env|usr/bin/systemctl|usr/bin/pkexec) return 0 ;;
        usr/local/bin/sudo|usr/local/bin/su|usr/local/bin/dd|usr/local/bin/chmod|usr/local/bin/chown|usr/local/bin/install|usr/local/bin/cp|usr/local/bin/mv|usr/local/bin/rm|usr/local/bin/ln|usr/local/bin/bash|usr/local/bin/sh|usr/local/bin/env|usr/local/bin/systemctl|usr/local/bin/pkexec) return 0 ;;
    esac
    return 1
}

staged_path_is_installable() {
    local rel="$1"

    path_has_no_traversal "$rel" || return 1
    staged_path_is_sensitive "$rel" && return 1
    case "$rel" in
        usr/bin/*|usr/sbin/*|usr/local/bin/*|usr/local/sbin/*|bin/*|sbin/*) return 1 ;;
        usr/lib/*|usr/lib64/*|usr/libexec/*|usr/share/*|usr/local/lib/*|usr/local/share/*) return 0 ;;
        share/*|lib/*|lib64/*|etc/xdg/*|etc/fonts/*) return 0 ;;
    esac
    return 1
}

path_has_no_traversal() {
    case "$1" in
        ""|.|..|./*|../*|*/.|*/..|*/./*|*/../*|*//*|/*) return 1 ;;
    esac
    return 0
}

staged_path_matches_allowlist() {
    local rel="$1" pattern matched=0
    shift

    path_has_no_traversal "$rel" || return 1
    staged_path_is_sensitive "$rel" && return 1
    for pattern in "$@"; do
        path_has_no_traversal "${pattern%/}" || return 1
        case "$pattern" in
            */) [[ "$rel" == "$pattern"* ]] && matched=1 ;;
            *) [[ "$rel" == "$pattern" ]] && matched=1 ;;
        esac
    done
    [[ "$matched" -eq 1 ]]
}

staged_entry_is_safe() {
    local src="$1" entry="$2" rel="$3" target target_rel raw

    path_has_no_traversal "$rel" || return 1
    if [[ -L "$entry" ]]; then
        target="$(readlink -- "$entry" 2>/dev/null)" || return 1
        case "$target" in ""|*/*|.|..) return 1 ;; esac
        target_rel="$(dirname -- "$rel")/$target"
        [[ -f "$src/$target_rel" && ! -L "$src/$target_rel" ]] || return 1
        return 0
    fi
    [[ -f "$entry" ]] || return 1
    raw="$(stat -c %a -- "$entry" 2>/dev/null)" || return 1
    (( (8#$raw & 06000) == 0 )) || return 1
    (( (8#$raw & 0022) == 0 )) || return 1
    return 0
}

privileged_copy_tree() {
    local src="${1%/}" dest="$2" layout="${3:-prefix}" status=0
    local -a allow=()

    if (( $# > 3 )); then
        allow=("${@:4}")
    fi
    if [[ "$layout" != "contained" && "$layout" != "prefix" ]]; then
        allow=("$layout" "${allow[@]}")
        layout="prefix"
    fi
    local normalized_dest="${dest%/}"
    [[ -n "$normalized_dest" ]] || normalized_dest="/"
    [[ "$normalized_dest" == /* ]] || return 1
    [[ -d "$src" && ! -L "$src" && -d "$normalized_dest" && ! -L "$normalized_dest" ]] || return 1

    local bad entry rel count=0
    bad="$(find "$src" -mindepth 1 ! -type d ! -type f ! -type l -print -quit 2>/dev/null || true)"
    [[ -z "$bad" ]] || return 1
    bad="$(find "$src" -mindepth 1 -type d -perm /022 -print -quit 2>/dev/null || true)"
    [[ -z "$bad" ]] || return 1
    bad="$(find "$src" -mindepth 1 ! -type l \( -perm /6000 -o -perm /022 \) -print -quit 2>/dev/null || true)"
    [[ -z "$bad" ]] || return 1

    while IFS= read -r -d "" entry; do
        rel="${entry#"$src"/}"
        path_has_no_traversal "$rel" || return 1
        if [[ "$layout" == "contained" ]]; then
            :
        elif (( ${#allow[@]} > 0 )); then
            staged_path_matches_allowlist "$rel" "${allow[@]}" || return 1
        else
            staged_path_is_installable "$rel" || return 1
        fi
        staged_entry_is_safe "$src" "$entry" "$rel" || return 1
        count=$((count + 1))
    done < <(find "$src" -mindepth 1 ! -type d -print0 2>/dev/null)
    (( count > 0 )) || return 1

    caelestia_sudo bash -s -- "$src" "$normalized_dest" "$layout" "${allow[@]}" << 'EOF' || status=$?
src="$1"
dest="$2"
layout="$3"
shift 3
allow=("$@")
status=0
copied=0
work="$(mktemp -d)" || exit 1
trap 'rm -rf -- "$work"' EXIT
tree="$work/tree"
mkdir -m 0700 -- "$tree" || exit 1

path_has_no_traversal() {
    case "$1" in
        ""|.|..|./*|../*|*/.|*/..|*/./*|*/../*|*//*|/*) return 1 ;;
    esac
    return 0
}

root_path_sensitive() {
    local rel="$1" normalized
    path_has_no_traversal "$rel" || return 0
    normalized="$rel"
    case "$normalized" in
        bin/*|sbin/*|lib/*|lib64/*) normalized="usr/$normalized" ;;
    esac
    case "/$normalized/" in
        */systemd/*|*/udev/*|*/polkit-1/*|*/autostart/*|*/security/*) return 0 ;;
        */pam.d/*|*/sudoers/*|*/sudoers|*/tmpfiles.d/*|*/sysctl.d/*|*/binfmt.d/*|*/modprobe.d/*) return 0 ;;
        */modules-load.d/*|*/ld.so.conf.d/*|*/profile.d/*|*/ld.so.preload|*/init.d/*|*/cron*/) return 0 ;;
        */dbus-1/system.d/*|*/dbus-1/system-services/*) return 0 ;;
    esac
    case "$normalized" in
        etc/passwd|etc/shadow|etc/group|etc/gshadow|etc/sudoers|etc/ld.so.preload|etc/profile|etc/bash.bashrc|etc/environment) return 0 ;;
        usr/bin/sudo|usr/bin/su|usr/bin/dd|usr/bin/chmod|usr/bin/chown|usr/bin/install|usr/bin/cp|usr/bin/mv|usr/bin/rm|usr/bin/ln|usr/bin/bash|usr/bin/sh|usr/bin/env|usr/bin/systemctl|usr/bin/pkexec) return 0 ;;
        usr/local/bin/sudo|usr/local/bin/su|usr/local/bin/dd|usr/local/bin/chmod|usr/local/bin/chown|usr/local/bin/install|usr/local/bin/cp|usr/local/bin/mv|usr/local/bin/rm|usr/local/bin/ln|usr/local/bin/bash|usr/local/bin/sh|usr/local/bin/env|usr/local/bin/systemctl|usr/local/bin/pkexec) return 0 ;;
    esac
    return 1
}

root_path_installable() {
    local rel="$1"
    path_has_no_traversal "$rel" || return 1
    root_path_sensitive "$rel" && return 1
    case "$rel" in
        usr/bin/*|usr/sbin/*|usr/local/bin/*|usr/local/sbin/*|bin/*|sbin/*) return 1 ;;
        usr/lib/*|usr/lib64/*|usr/libexec/*|usr/share/*|usr/local/lib/*|usr/local/share/*) return 0 ;;
        share/*|lib/*|lib64/*|etc/xdg/*|etc/fonts/*) return 0 ;;
    esac
    return 1
}

root_path_allowed() {
    local rel="$1" pattern matched=0
    path_has_no_traversal "$rel" || return 1
    [[ "$layout" == "contained" ]] && return 0
    root_path_sensitive "$rel" && return 1
    if (( ${#allow[@]} == 0 )); then
        root_path_installable "$rel"
        return
    fi
    for pattern in "${allow[@]}"; do
        path_has_no_traversal "${pattern%/}" || return 1
        case "$pattern" in
            */) [[ "$rel" == "$pattern"* ]] && matched=1 ;;
            *) [[ "$rel" == "$pattern" ]] && matched=1 ;;
        esac
    done
    [[ "$matched" -eq 1 ]]
}

make_parent() {
    local target="$1" part prefix=""
    local -a parts=()
    IFS=/ read -ra parts <<< "$target"
    for part in "${parts[@]}"; do
        [[ -n "$part" ]] || continue
        prefix="$prefix/$part"
        if [[ -L "$prefix" ]]; then
            return 1
        fi
        if [[ -e "$prefix" ]]; then
            [[ -d "$prefix" ]] || return 1
        else
            mkdir -m 0755 -- "$prefix" || return 1
        fi
    done
    return 0
}

[[ -d "$src" && ! -L "$src" ]] || exit 1
if ! cp -RP --preserve=mode --no-preserve=ownership -- "$src/." "$tree/"; then
    exit 1
fi

bad="$(find "$tree" -mindepth 1 ! -type d ! -type f ! -type l -print -quit 2>/dev/null || true)"
[[ -z "$bad" ]] || exit 1
bad="$(find "$tree" -mindepth 1 -type d -perm /022 -print -quit 2>/dev/null || true)"
[[ -z "$bad" ]] || exit 1
bad="$(find "$tree" -mindepth 1 ! -type l \( -perm /6000 -o -perm /022 \) -print -quit 2>/dev/null || true)"
[[ -z "$bad" ]] || exit 1

while IFS= read -r -d "" entry; do
    rel="${entry#"$tree"/}"
    root_path_allowed "$rel" || exit 1
    if [[ -L "$entry" ]]; then
        target="$(readlink -- "$entry" 2>/dev/null)" || exit 1
        case "$target" in ""|*/*|.|..) exit 1 ;; esac
        target_rel="$(dirname -- "$rel")/$target"
        [[ -f "$tree/$target_rel" && ! -L "$tree/$target_rel" ]] || exit 1
    else
        [[ -f "$entry" ]] || exit 1
        raw="$(stat -c %a -- "$entry" 2>/dev/null)" || exit 1
        (( (8#$raw & 06000) == 0 && (8#$raw & 0022) == 0 )) || exit 1
    fi
    copied=$((copied + 1))
done < <(find "$tree" -mindepth 1 ! -type d -print0 2>/dev/null)
(( copied > 0 )) || exit 1
copied=0

while IFS= read -r -d "" entry; do
    rel="${entry#"$tree"/}"
    if [[ "$dest" == "/" ]]; then
        target="/$rel"
    else
        target="$dest/$rel"
    fi
    parent="$(dirname -- "$target")"
    if ! make_parent "$parent"; then
        status=1
        continue
    fi

    if [[ -L "$entry" ]]; then
        target_name="$(readlink -- "$entry" 2>/dev/null)" || { status=1; continue; }
        case "/$rel/" in */bin/*|*/sbin/*)
            if [[ -e "$target" || -L "$target" ]]; then
                owner="$(stat -c %u -- "$target" 2>/dev/null || echo x)"
                if [[ "$owner" == "0" ]]; then
                    status=1
                    continue
                fi
            fi
            ;;
        esac
        if [[ -d "$target" && ! -L "$target" ]]; then
            status=1
            continue
        fi
        ln -sfn -- "$target_name" "$target" || status=1
        copied=$((copied + 1))
        continue
    fi

    if [[ -L "$target" ]]; then
        :
    elif [[ -e "$target" && ! -f "$target" ]]; then
        status=1
        continue
    fi
    case "/$rel/" in */bin/*|*/sbin/*)
        if [[ -e "$target" || -L "$target" ]]; then
            owner="$(stat -c %u -- "$target" 2>/dev/null || echo x)"
            if [[ "$owner" == "0" ]]; then
                status=1
                continue
            fi
        fi
        ;;
    esac
    if ! raw="$(stat -c %a -- "$entry" 2>/dev/null)"; then
        status=1
        continue
    fi
    printf -v mode '%o' "$(( 8#$raw & 0777 ))"
    tmp="$(mktemp -- "$parent/.caelestia.XXXXXX" 2>/dev/null)" || { status=1; continue; }
    if ! dd if="$entry" of="$tmp" iflag=nofollow oflag=nofollow status=none 2>/dev/null; then

        rm -f -- "$tmp"
        status=1
        continue
    fi
    if ! chmod "$mode" -- "$tmp"; then
        rm -f -- "$tmp"
        status=1
        continue
    fi
    if ! mv -f -- "$tmp" "$target"; then
        rm -f -- "$tmp"
        status=1
        continue
    fi
    copied=$((copied + 1))
done < <(find "$tree" -mindepth 1 ! -type d -print0 2>/dev/null)

(( copied > 0 )) || status=1
exit "$status"
EOF

    return "$status"
}

install_staged_tree() {
    local dest="$1" stage status=0
    local -a allow=()
    shift

    while (( $# > 0 )); do
        case "$1" in
            --allow)
                [[ $# -ge 2 ]] || return 1
                allow+=("$2")
                shift 2
                ;;
            --)
                shift
                break
                ;;
            *)
                break
                ;;
        esac
    done

    stage="$(mktemp -d)" || return 1
    if ! DESTDIR="$stage" "$@" >/dev/null; then
        rm -rf -- "$stage"
        return 1
    fi
    if (( ${#allow[@]} > 0 )); then
        privileged_copy_tree "$stage" "$dest" prefix "${allow[@]}" || status=$?
    else
        privileged_copy_tree "$stage" "$dest" prefix || status=$?
    fi
    rm -rf -- "$stage"
    return "$status"
}

privileged_helper_dir() {
    printf '%s\n' /usr/lib/caelestia/scripts
}

install_privileged_helper() {
    local src="$1" dest_dir name dest

    regular_file "$src" || return 1
    name="$(basename -- "$src")"
    dest_dir="$(privileged_helper_dir)"
    dest="$dest_dir/$name"

    caelestia_sudo install -d -m 0755 -o root -g root "$dest_dir" || return 1
    caelestia_sudo dd if="$src" of="$dest" iflag=nofollow status=none 2>/dev/null || return 1
    caelestia_sudo chmod 0755 "$dest" || return 1
    caelestia_sudo chown root:root "$dest" || return 1

    printf '%s\n' "$dest"
}

atomic_replace_tree() {
    local src="$1" dest="$2" required="${3:-}"

    if [[ ! -d "$src" ]]; then
        return 1
    fi

    local parent base staging previous
    parent="$(dirname -- "$dest")"
    base="$(basename -- "$dest")"

    mkdir -p -- "$parent" || return 1

    staging="$(mktemp -d -- "$parent/.$base.incoming.XXXXXX")" || return 1
    if ! cp -R -- "$src/." "$staging/"; then
        rm -rf -- "$staging"
        return 1
    fi

    if [[ -n "$required" && ! -e "$staging/$required" ]]; then
        rm -rf -- "$staging"
        return 1
    fi

    previous="$parent/.$base.previous.$$"
    rm -rf -- "$previous"

    local had_dest=0
    if [[ -e "$dest" ]]; then
        had_dest=1
        if ! mv -- "$dest" "$previous"; then
            rm -rf -- "$staging"
            return 1
        fi
    fi

    if ! mv -- "$staging" "$dest"; then
        rm -rf -- "$staging"
        if [[ "$had_dest" -eq 1 ]]; then
            mv -- "$previous" "$dest" || true
        fi
        return 1
    fi

    if [[ "$had_dest" -eq 1 ]]; then
        rm -rf -- "$previous"
    fi
    return 0
}

snapshot_dir() {
    local src="$1" root="$2" prefix="$3" keep="$4"

    [[ -d "$src" ]] || return 1
    mkdir -p -- "$root" || return 1

    local stamp dest counter
    stamp="$(date +%Y%m%d_%H%M%S)"
    dest="$root/$prefix-$stamp"
    counter=1
    while [[ -e "$dest" ]]; do
        counter=$((counter + 1))
        dest="$root/$prefix-$stamp-$(printf '%02d' "$counter")"
    done

    if ! cp -R -- "$src" "$dest"; then
        rm -rf -- "$dest"
        return 1
    fi

    local -a existing=()
    shopt -s nullglob
    existing=( "$root"/"$prefix"-* )
    shopt -u nullglob

    local total=${#existing[@]}
    local limit=$keep
    ((limit < 1)) && limit=1
    local index
    for ((index = 0; index < total - limit; index++)); do
        rm -rf -- "${existing[$index]}"
    done

    printf '%s\n' "$dest"
    return 0
}

wait_for_nonempty_file() {
    local path="$1" timeout="$2" waited=0

    while :; do
        if [[ -s "$path" ]]; then
            return 0
        fi
        if (( waited >= timeout )); then
            return 1
        fi
        sleep 1
        waited=$((waited + 1))
    done
}

prune_install_root() {
    local root="${1%/}" listing="$2" prefix="${3%/}"
    shift 3

    [[ -d "$root" ]] || return 0
    [[ -f "$listing" && -n "$prefix" ]] || return 1

    local -A shipped=()
    local -a keep=("$@")
    local line rel kept found status=0

    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" == "$prefix"/* ]] || continue
        line="${line#"$prefix"/}"
        line="${line%/}"
        [[ -n "$line" ]] || continue
        shipped["$line"]=1
    done < "$listing"

    found="$(mktemp)" || return 1
    if ! find "$root" -mindepth 1 -depth -print0 > "$found"; then
        rm -f -- "$found"
        return 1
    fi

    while IFS= read -r -d '' rel; do
        rel="${rel#"$root"/}"
        if [[ -n "${shipped[$rel]:-}" ]]; then
            continue
        fi

        kept=0
        for line in "${keep[@]}"; do
            if [[ "$rel" == "$line" || "$rel" == "$line"/* ]]; then
                kept=1
                break
            fi
        done
        if [[ "$kept" -eq 1 ]]; then
            continue
        fi

        if [[ -d "$root/$rel" && ! -L "$root/$rel" ]]; then
            rmdir -- "$root/$rel" 2>/dev/null || true
        elif rm -f -- "$root/$rel"; then
            printf '%s\n' "$rel"
        else
            status=1
        fi
    done < "$found"

    rm -f -- "$found"
    return "$status"
}

validate_install_manifest() {
    local manifest="$1" root="$2" path

    if [[ ! -f "$manifest" ]]; then
        printf 'install manifest not found: %s\n' "$manifest" >&2
        return 1
    fi

    while IFS= read -r path || [[ -n "$path" ]]; do
        case "$path" in
            */.git|*/.git/*|*/.github|*/.github/*|*/.gitignore|*/.gitmodules|*/.gitattributes)
                printf 'install manifest contains VCS metadata: %s\n' "$path" >&2
                return 1
                ;;
        esac
        if [[ ! -e "$root$path" ]]; then
            printf 'install manifest references a missing path: %s%s\n' "$root" "$path" >&2
            return 1
        fi
    done < "$manifest"
}
