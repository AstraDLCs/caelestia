#!/usr/bin/env bash

# The KWin rule groups this project owns, in the order KWin evaluates them, with the keys
# each group writes. Sourced by the installer step and by the uninstaller, so that the
# names and keys are written down once: a group added to one list and not the other is
# either a rule that never applies or a group a revert quietly leaves behind.
CAELESTIA_RULE_KEYS=(
    "caelestia-shell-opacity|Description types wmclass wmclassmatch opacityinactive opacityinactiverule"
    "caelestia-xwaylandvideobridge|Description wmclass wmclassmatch types opacityactive opacityactiverule opacityinactive opacityinactiverule placement placementrule below belowrule skiptaskbar skiptaskbarrule skippager skippagerrule skipswitcher skipswitcherrule noborder noborderrule decorationpolicy decorationpolicyrule"
    "caelestia-pip|Description title titlematch above aboverule"
    "caelestia-dialogs|Description types placement placementrule"
    "caelestia-opacity|Description types opacityinactive opacityinactiverule"
)

CAELESTIA_RULE_GROUPS=()
for _caelestia_rule_entry in "${CAELESTIA_RULE_KEYS[@]}"; do
    CAELESTIA_RULE_GROUPS+=("${_caelestia_rule_entry%%|*}")
done
unset _caelestia_rule_entry

filter_rule_index() {
    local kept_rule
    while IFS= read -r kept_rule; do
        kept_rule="${kept_rule#"${kept_rule%%[![:space:]]*}"}"
        kept_rule="${kept_rule%"${kept_rule##*[![:space:]]}"}"
        [[ -n "$kept_rule" ]] || continue
        case " ${CAELESTIA_RULE_GROUPS[*]} " in
            *" $kept_rule "*) continue ;;
        esac
        printf '%s\n' "$kept_rule"
    done <<< "$(printf '%s' "$1" | tr ',' '\n')"
}

# Returns 0 when the rules were cleaned, 2 when kreadconfig6 is unavailable and the rule
# index was left untouched. Every key present in a Caelestia rule group is removed, not
# only the names written by the installer: Plasma 6.7 migrates keys such as noborder to
# decorationpolicy, and leaving one behind with its match criteria removed hides every
# window's title bar.
remove_caelestia_kwin_rules() {
    local rules_file="${XDG_CONFIG_HOME:-$HOME/.config}/kwinrulesrc"
    local rule_entry rule_group rule_key

    for rule_entry in "${CAELESTIA_RULE_KEYS[@]}"; do
        rule_group="${rule_entry%%|*}"
        {
            printf '%s\n' ${rule_entry#*|}
            if [[ -f "$rules_file" ]]; then
                awk -v group="$rule_group" '
                    /^\[/ { in_group = ($0 == "[" group "]"); next }
                    in_group && /^[^#;[:space:]][^=]*=/ { sub(/[[:space:]]*=.*/, ""); print }
                ' "$rules_file"
            fi
        } | sort -u | while IFS= read -r rule_key; do
            [[ -n "$rule_key" ]] || continue
            kwriteconfig6 --file kwinrulesrc --group "$rule_group" --key "$rule_key" --delete 2>/dev/null || true
        done
    done

    command -v kreadconfig6 >/dev/null 2>&1 || return 2

    local index_key index_value kept_value rules_value="" order_value=""
    for index_key in rules Order; do
        index_value="$(kreadconfig6 --file kwinrulesrc --group General --key "$index_key" 2>/dev/null || true)"
        [[ -n "$index_value" ]] || continue
        kept_value="$(filter_rule_index "$index_value" | paste -sd, -)"
        if [[ "$index_key" == "Order" ]]; then
            order_value="$kept_value"
        else
            rules_value="$kept_value"
        fi
        if [[ -n "$kept_value" ]]; then
            kwriteconfig6 --file kwinrulesrc --group General --key "$index_key" "$kept_value" 2>/dev/null || true
        else
            kwriteconfig6 --file kwinrulesrc --group General --key "$index_key" --delete 2>/dev/null || true
        fi
    done

    # KWin 6.7+ reads Order; older versions read rules. Keep count in step with whichever
    # list is still populated so a mixed migrated config cannot delete a real rule count.
    local kept_names="$order_value"
    [[ -n "$kept_names" ]] || kept_names="$rules_value"
    if [[ -n "$kept_names" ]]; then
        local kept_count
        kept_count="$(printf '%s' "$kept_names" | tr ',' '\n' | grep -c . || true)"
        kwriteconfig6 --file kwinrulesrc --group General --key count "$kept_count" 2>/dev/null || true
    else
        kwriteconfig6 --file kwinrulesrc --group General --key count --delete 2>/dev/null || true
    fi
}
