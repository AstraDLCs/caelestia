#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REGISTRY="$REPO_ROOT/shell/modules/bar/BarWidgets.qml"
BAR="$REPO_ROOT/shell/modules/bar/Bar.qml"
TRAY="$REPO_ROOT/shell/modules/bar/components/Tray.qml"
TRAY_ITEM="$REPO_ROOT/shell/modules/bar/components/TrayItem.qml"
UPDATE_INDICATOR="$REPO_ROOT/shell/modules/bar/components/UpdateIndicator.qml"
TRAY_OVERFLOW="$REPO_ROOT/shell/modules/bar/popouts/TrayOverflow.qml"
DELEGATE="$REPO_ROOT/shell/modules/bar/components/BarWidgetDelegate.qml"
PLACEMENT="$REPO_ROOT/shell/modules/bar/BarPlacements.qml"
PLACEMENT_JS="$REPO_ROOT/shell/services/trayplacement.js"
SCROLL_JS="$REPO_ROOT/shell/services/barscroll.js"
POPOUTS="$REPO_ROOT/shell/modules/bar/popouts/Content.qml"
STATUS_ICON="$REPO_ROOT/shell/modules/bar/components/StatusIcon.qml"
BAR_ICON="$REPO_ROOT/shell/modules/bar/components/BarIcon.qml"
KEEP_AWAKE="$REPO_ROOT/shell/modules/bar/components/KeepAwakeWidget.qml"
BAR_ZONE="$REPO_ROOT/shell/modules/bar/components/BarZone.qml"
ROWS_JS="$REPO_ROOT/shell/modules/bar/components/rows.js"
GESTURE="$REPO_ROOT/shell/modules/bar/components/TrayDragGesture.qml"
CONFIG="$REPO_ROOT/shell/plugin/src/Caelestia/Config/barconfig.hpp"
EDITOR="$REPO_ROOT/shell/modules/nexus/pages/panels/taskbar/BarComponents.qml"
PAGE="$REPO_ROOT/shell/modules/nexus/pages/panels/taskbar/BarTray.qml"
APPMENU="$REPO_ROOT/shell/modules/bar/components/AppMenu.qml"
CONTENT_WINDOW="$REPO_ROOT/shell/modules/drawers/ContentWindow.qml"
INTERACTIONS="$REPO_ROOT/shell/modules/drawers/Interactions.qml"
VISIBILITIES="$REPO_ROOT/shell/services/Visibilities.qml"

registry_entries() {
    sed -nE 's/^ *\{ id: "([A-Za-z0-9_]+)", zone: "([a-z]+)" \},?$/\1 \2/p' "$REGISTRY"
}

test_peripheral_battery_joins_the_sidebar_at_its_live_width() {
    local popout
    popout="$(sed -n '/sourceComponent: PeripheralBattery {/,/^            }/p' "$POPOUTS")"
    assert_contains "$popout" 'width: _isSidebarOpen' "the horizontal sidebar selects the attached width"
    assert_contains "$popout" 'sidebarWidthFor(Tokens.sizes.sidebar.width) - root.framePadding' \
        "the battery frame should fit the current sidebar, including its padding"
    assert_contains "$popout" ': implicitWidth' "the standalone popout should fit its device labels"
    assert_file_contains "$REPO_ROOT/shell/modules/bar/popouts/PeripheralBattery.qml" 'wrapMode: Text.Wrap' \
        "a device name that exceeds the attached width should wrap"
}

registry_ids() {
    registry_entries | awk '{ print $1 }' | sort
}

schema_entries() {
    sed -nE 's/.*u"id"_s, u"([A-Za-z0-9_]+)"_s.*u"zone"_s, u"([a-z]+)"_s.*/\1 \2/p' "$CONFIG" | sed 's/ tray$/ right/'
}

bar_choice_ids() {
    sed -nE 's/^ *roleValue: "([A-Za-z0-9_]+)"$/\1/p' "$DELEGATE" | sort
}

editor_ids() {
    sed -nE 's/^ *"([A-Za-z0-9_]+)": \{.*$/\1/p' "$EDITOR" | sort
}

assert_same_lines() {
    local what="$1" expected="$2" actual="$3"
    local only_expected only_actual
    only_expected="$(comm -23 <(printf '%s\n' "$expected") <(printf '%s\n' "$actual") | paste -sd' ' -)"
    only_actual="$(comm -13 <(printf '%s\n' "$expected") <(printf '%s\n' "$actual") | paste -sd' ' -)"

    if [[ -n "$only_expected" || -n "$only_actual" ]]; then
        fail "$what (missing: ${only_expected:-nothing}; unexpected: ${only_actual:-nothing})"
    fi
}

assert_matched_something() {
    local what="$1" found="$2"
    assert_ne "" "$found" "$what (the pattern matched nothing, so nothing was checked)"
}

test_the_registry_and_the_bar_draw_the_same_widgets() {
    local registry drawn
    registry="$(registry_ids | sed 's/^statusIcons$/statusIcon/' | sort)"
    drawn="$(bar_choice_ids | grep -vE '^(trayItem|statusIcons)$')"

    assert_matched_something "no widgets are declared in BarWidgets.qml" "$registry"
    assert_matched_something "no widgets are drawn by Bar.qml" "$drawn"
    assert_same_lines "the bar's DelegateChooser and the registry disagree" "$registry" "$drawn"
}

test_the_registry_and_the_schema_defaults_agree() {
    local registry schema
    registry="$(registry_entries | sort)"
    schema="$(schema_entries | sort)"

    assert_matched_something "no widgets are declared in BarWidgets.qml" "$registry"
    assert_matched_something "no default entries are declared in barconfig.hpp" "$schema"
    assert_same_lines "bar.entries defaults and the registry disagree, id or zone" "$registry" "$schema"
}

test_the_editor_labels_every_registered_widget() {
    local registry editor
    registry="$(registry_ids)"
    editor="$(editor_ids)"

    assert_matched_something "the taskbar editor labels no widgets" "$editor"
    assert_same_lines "the taskbar editor's label table and the registry disagree" "$registry" "$editor"
}

default_rows() {
    python3 - "$CONFIG" <<'PY'
import re, sys

text = open(sys.argv[1]).read()
block = text[text.index('QVariantList, entries') :]
block = block[: block.index('excludedScreens')]
for row in re.findall(r"vmap\(\{(.*?)\}\)", block, re.S):
    rid = re.search(r'u"id"_s, u"([^"]+)"_s', row)
    enabled = re.search(r'u"enabled"_s, (true|false)', row)
    zone = re.search(r'u"zone"_s, u"([^"]+)"_s', row)
    if rid and enabled and zone:
        print(rid.group(1), enabled.group(1), zone.group(1))
PY
}

test_the_default_bar_is_the_tray_four_icons_the_clock_and_power() {
    local on_bar
    on_bar="$(default_rows | awk '$2 == "true" && $3 == "right" { print $1 }' | paste -sd' ' -)"

    assert_eq "tray statusIcon:battery statusIcon:audio statusIcon:bluetooth statusIcon:network statusIcons clock power" \
        "$on_bar" \
        "the bar itself is the tray, four icons, the clock and power, in that order"
}

test_the_rest_of_the_icons_wait_in_the_arrow_s_box() {
    local boxed
    boxed="$(default_rows | awk '$2 == "true" && $3 == "tray" { print $1 }' | paste -sd' ' -)"

    assert_eq "statusIcon:lockStatus statusIcon:privacy statusIcon:microphone statusIcon:kbLayout statusIcon:ethernet statusIcon:peripheralBattery statusIcon:nightlight statusIcon:notifications statusIcon:clipboard" \
        "$boxed" \
        "the icons off the bar belong in the tray's box, not switched off"
}

test_resetting_the_layout_asks_the_schema_for_its_defaults() {
    assert_file_contains "$EDITOR" 'BarPlacements.resetToDefaults()' \
        "the reset button has to go back to the schema's own defaults"
    assert_file_not_contains "$EDITOR" '{ id: "dock", enabled: true, zone: "middle" }' \
        "and must not grow another copy of the default layout - that copy is how resetting lost media"
    assert_file_contains "$EDITOR" 'BarPlacements.declaredZone(id)' \
        "a widget dragged out of the bar keeps the zone it had, or it comes back on the left"
}

test_resetting_the_layout_resets_the_icon_switches_and_the_tray_lists() {
    local body
    body="$(sed -n '/function resetToDefaults/,/^    }$/p' "$PLACEMENT")"

    assert_contains "$body" 'resetOption("entries")' "the row list goes back to the schema's defaults"
    assert_contains "$body" 'resetOption("statusIcons")' \
        "and so do the switches a status icon is turned off with"
    assert_contains "$body" 'alwaysVisible' "a tray app pinned on the bar is let go again"
    assert_contains "$body" 'hiddenIcons' "a tray app hidden from the settings is not left hidden"
    assert_contains "$body" 'resetOption("order")' "and the tray's own order comes back too"
}

test_nothing_else_writes_the_entry_list_by_hand() {
    local file
    for file in \
        "$BAR" \
        "$EDITOR" \
        "$REPO_ROOT/shell/modules/bar/popouts/Updates.qml" \
        "$REPO_ROOT/shell/modules/nexus/pages/UpdatesPage.qml" \
        "$REPO_ROOT/shell/modules/nexus/pages/panels/taskbar/BarDock.qml" \
        "$REPO_ROOT/shell/modules/nexus/pages/panels/taskbar/BarGreeter.qml" \
        "$REPO_ROOT/shell/modules/nexus/pages/panels/taskbar/BarUpdates.qml"; do
        assert_file_not_contains "$file" 'bar.entries =' \
            "toggling a widget is BarWidgets' job, not a settings page's ($(basename "$file"))"
    done
}

test_the_right_zone_is_one_system_tray_plus_the_clock() {
    assert_file_contains "$BAR_ZONE" 'BarWidgets.normalizedZoneEntries({ entries: Config.bar.entries }, root.zone)' \
        "each zone asks the registry for its own layout"
    assert_file_contains "$BAR_ZONE" 'required property string zone' \
        "a zone names itself rather than being switched on, so the bar holds no list of zones"
    assert_file_contains "$TRAY" 'GridLayout {' \
        "the tray must use GridLayout so WrappedLoader Layout.* sizing prevents overlap"
    assert_file_contains "$TRAY" 'delegateComponent: root.widgetDelegate' \
        "the tray draws those items with the bar's own delegate"
    assert_file_contains "$TRAY" 'buttonSize: root.buttonSize' \
        "at the same button size as the pinned apps"
    assert_file_contains "$REPO_ROOT/shell/modules/bar/components/TrayInlineButton.qml" 'opacity: extraHover.hovered ? 0.12 : 0' \
        "with the same button hover"
    assert_file_contains "$TRAY" 'function widgetAt(barItem' \
        "the bar must still be able to route hover and clicks to a nested widget"
    assert_file_not_contains "$TRAY" 'property var widgetEntries' \
        "nothing hands the tray a row list any more: its icons hold rows of the bar"
    assert_file_contains "$STATUS_ICON" 'readonly property string iconId: BarWidgets.statusIconId(root.entryId)' \
        "one status icon per widget, named by the entry that carries it"
    assert_file_contains "$STATUS_ICON" 'tooltip: BarIconMeta.nameOf(root.iconId)' \
        "and its name comes from BarIconMeta, so the tooltip and the settings list cannot disagree"
    assert_file_not_contains "$STATUS_ICON" 'qsTr(' \
        "rather than a second copy of the names, which is where the two drifted apart"
    assert_file_contains "$REGISTRY" 'kind: "statusIcon"' \
        "the registry expands the status icons group into one entry per icon"
    assert_file_contains "$REGISTRY" 'const entries = root.zoneEntries(root.viewEntries(node), zone);' \
        "the readers expand the group, the writers keep to the configured entries"
    assert_file_contains "$REGISTRY" 'function isContainerAllowed(id: string): bool' \
        "structural widgets, tray, and statusIcons cannot be nested inside each other"
}

test_the_tray_arrow_opens_a_hidden_icons_panel() {
    assert_file_contains "$TRAY" 'readonly property bool hasOverflow: (root.showTrayIcons && TrayRegistry.overflowCount > 0) || BarWidgets.overflowWidgets(GlobalConfig.bar).length > 0' \
        "the tray checks both overflow icons and overflow bar widgets"
    assert_file_contains "$TRAY" 'readonly property bool showArrow: Config.bar.tray.compact && root.hasOverflow' \
        "the chevron stays hidden when the overflow box is empty"
    assert_file_contains "$TRAY" 'function closeEmptyOverflow(): void' \
        "the overflow box closes when a drag ends or its last item leaves and it is empty"
    assert_file_contains "$TRAY" 'popouts.currentName = "trayOverflow"' \
        "clicking the arrow should open the overflow panel"
    assert_file_contains "$POPOUTS" 'name: "trayOverflow"' \
        "the popout registry needs an entry for the overflow panel"
    assert_file_contains "$TRAY_OVERFLOW" 'TrayRegistry.overflowItems' \
        "the panel should list the icons that are not on the bar"
    assert_file_contains "$TRAY_OVERFLOW" 'BarWidgets.overflowWidgets' \
        "the panel should also list bar widgets taken off the bar"
    assert_file_contains "$TRAY_OVERFLOW" 'function trayDrop(source: var, x: real, y: real): void' \
        "the panel has to resolve what a drag leaves in it"
    assert_file_contains "$TRAY_OVERFLOW" 'BarPlacements.setPlacement(id, BarPlacements.trayZone' \
        "dropping an icon in the box moves it off the bar"
    assert_file_contains "$TRAY" 'function trayDrop(source: var, x: real, y: real): void' \
        "the tray has to resolve what a drag leaves on it"
    assert_file_contains "$TRAY" 'BarPlacements.pinTray(source.key, info.key, info.after)' \
        "dropping an icon on the tray pins it in the shared capsule"
    assert_file_not_contains "$TRAY" 'overChevron' \
        "a drop on the chevron is a drop on the tray, so a tray emptied into the box can still take one back"
    assert_file_contains "$TRAY" 'return root.nearTray(x, y)' \
        "and a drop half a bar away from an empty tray still belongs to it"
    assert_file_contains "$GESTURE" 'TrayDrag.begin(root.kind, root.key, root.widgetId, root.item.Window.window)' \
        "one gesture lifts whatever it is put on and says what it lifted"
    assert_file_contains "$GESTURE" 'TrayDrag.finish()' \
        "and letting go decides where it lands"
    assert_file_contains "$GESTURE" 'grabToImage(result => TrayDrag.setGhost' \
        "the gesture carries a snapshot of the item it lifted"
    assert_file_contains "$TRAY_ITEM" 'dragKind: "icon"' \
        "a tray icon lifts as an icon"
    assert_file_contains "$DELEGATE" 'readonly property string widgetId: id' \
        "a dragged widget should name the entry a drop hides"
    assert_file_contains "$BAR_ICON" 'widgetId: root.entryId' \
        "an icon lifts on its own, by the entry it is drawn from"
    assert_file_contains "$KEEP_AWAKE" 'BarIcon {' \
        "the coffee cup is the same icon the status icons are"
    assert_file_contains "$UPDATE_INDICATOR" 'BarIcon {' \
        "and so is the updates indicator"
    assert_file_contains "$TRAY" 'function followBox(): void {' \
        "the box is drawn from the chevron's place, so that place is read again when it moves"
    assert_file_contains "$TRAY" 'if (root.popouts && root.popouts.hasCurrent && root.popouts.currentName === "trayOverflow")' \
        "and only while the box is the popout that is open"
    assert_file_contains "$TRAY" 'onWidthChanged: root.followBox()' \
        "an icon leaving the tray makes the bar room for one fewer, and the box moves with the chevron"
    assert_file_contains "$TRAY" 'onXChanged: root.followBox()' \
        "which moves along the bar as well as shrinking"
    assert_file_contains "$DELEGATE" 'enabled: wrapper.draggable && !BarWidgets.dragsItself(wrapper.kind)' \
        "the wrapper stays out of the way of an icon that lifts itself"
    assert_file_not_contains "$UPDATE_INDICATOR" 'TrayDrag' \
        "the update indicator drags through its own icon, not on its own again"
    assert_file_contains "$PLACEMENT" 'root.setPlacement(id, shown ? Placement.BAR : Placement.OFF, undefined);' \
        "a switch turns an icon on or off without moving it, so the row keeps the zone the user gave it"
    local writers
    writers="$(grep -rlE '\.entries = ' "$REPO_ROOT/shell" --include='*.qml' 2>/dev/null \
        | grep -v -E 'BarPlacements\.qml|Autostart\.qml|ContextMenuStore\.qml|ConfigMigrations\.qml' || true)"
    assert_eq "" "$writers" \
        "the placement writer owns the bar's entry list; the only other file that rewrites a saved one is the migration"
}

test_the_scroll_halves_step_volume_and_brightness_and_can_be_swapped() {
    if ! command -v node >/dev/null 2>&1; then
        skip_test "node is not available"
        return 0
    fi

    check_js "the leading half is the volume half, and the trailing half is brightness" "$SCROLL_JS" BarScroll '
assert.equal(BarScroll.isVolumeHalf(10, 100, false), true);
assert.equal(BarScroll.isVolumeHalf(90, 100, false), false);
assert.equal(BarScroll.isVolumeHalf(49.9, 100, false), true, "just inside the leading half is still volume");
assert.equal(BarScroll.isVolumeHalf(50, 100, false), false, "the midpoint belongs to the trailing half");
'

    check_js "swapping the sides moves volume to the trailing half" "$SCROLL_JS" BarScroll '
assert.equal(BarScroll.isVolumeHalf(10, 100, true), false);
assert.equal(BarScroll.isVolumeHalf(90, 100, true), true);
'

    assert_file_contains "$BAR" 'Config.bar.scrollActions.invertSides' \
        "the bar should ask the setting which half steps volume"
}

test_the_placement_model_says_where_an_icon_is() {
    if ! command -v node >/dev/null 2>&1; then
        skip_test "node is not available"
        return 0
    fi

    check_js "a row is the icon's place: off when it says so, in the box when its zone is the box's" "$PLACEMENT_JS" Placement '
assert.equal(Placement.placeOf({ id: "dock", enabled: false, zone: "middle" }, "bar"), "off");
assert.equal(Placement.placeOf({ id: "dock", enabled: true, zone: "tray" }, "bar"), "tray");
assert.equal(Placement.placeOf({ id: "dock", enabled: true, zone: "middle" }, "bar"), "bar");
assert.equal(Placement.placeOf(null, "bar"), "bar", "an icon without a row is where its list puts it");
assert.equal(Placement.placeOf(null, "off"), "off");
'

    check_js "the tray places its own icons until the bar holds a row for one" "$PLACEMENT_JS" Placement '
assert.equal(Placement.trayFallback("hidden", true), "off");
assert.equal(Placement.trayFallback("visible", true), "bar");
assert.equal(Placement.trayFallback("collapsed", true), "tray");
assert.equal(Placement.trayFallback("collapsed", false), "bar", "without compact mode there is no box to wait in");
'

    check_js "the icons list decides whether a status icon exists at all" "$PLACEMENT_JS" Placement '
assert.equal(Placement.statusPlace(false, { id: "statusIcon:battery", enabled: true, zone: "right" }, "bar"), "off");
assert.equal(Placement.statusPlace(true, { id: "statusIcon:battery", enabled: true, zone: "tray" }, "bar"), "tray");
assert.equal(Placement.statusPlace(true, null, "bar"), "bar");
'

    check_js "a widget switched off keeps the place it had, so switching it back on does not move it" "$PLACEMENT_JS" Placement '
const rows = [{ id: "tray", enabled: true, zone: "right" }, { id: "clock", enabled: true, zone: "right" }];
const off = Placement.plan({
    rows: rows,
    id: "clock",
    place: "off",
    kind: "widget",
    declaredZone: "right"
});
assert.deepEqual(off.rows, [{ id: "tray", enabled: true, zone: "right" }, { id: "clock", enabled: false, zone: "right" }]);
assert.equal(rows[1].enabled, true, "the list handed in is not written through");
'

    check_js "a widget dropped in the box is one row, in one write" "$PLACEMENT_JS" Placement '
const rows = [{ id: "tray", enabled: true, zone: "right" }, { id: "clock", enabled: true, zone: "right" }];
const boxed = Placement.plan({
    rows: rows,
    id: "clock",
    place: "tray",
    kind: "widget",
    declaredZone: "right"
});
assert.deepEqual(boxed.rows, [{ id: "tray", enabled: true, zone: "right" }, { id: "clock", enabled: true, zone: "tray" }],
    "shown again, in the box, in the place the row already held");
assert.equal(boxed.trayState, undefined, "a widget has no tray state to set");
'

    check_js "a drop takes the place of the icon it landed on, and gives that icon a row of its own" "$PLACEMENT_JS" Placement '
const widgets = [{ id: "tray", zone: "right" }, { id: "updateIndicator", zone: "right" }, { id: "clock", zone: "right" }];
const zones = { tray: "right", updateIndicator: "right", clock: "right" };
const dropped = Placement.plan({
    rows: [{ id: "tray", enabled: true, zone: "right" }, { id: "updateIndicator", enabled: false, zone: "tray" }, { id: "clock", enabled: true, zone: "right" }],
    id: "updateIndicator",
    place: "bar",
    zone: "right",
    beforeId: "clock",
    kind: "widget",
    declaredZone: "right",
    widgets: widgets,
    zones: zones,
    anchorOf: id => id === "tray" ? "tray" : ""
});
assert.deepEqual(dropped.rows.map(entry => entry.id), ["tray", "updateIndicator", "clock"], "in the place it was dropped");
assert.equal(dropped.rows[1].enabled, true, "switched on by the drag");
assert.equal(dropped.rows[1].zone, "right", "and drawn on the bar");
'

    check_js "a move onto the icon it is already in front of says the same thing the list already says" "$PLACEMENT_JS" Placement '
const rows = [{ id: "tray", enabled: true, zone: "right" }, { id: "clock", enabled: true, zone: "right" }];
const settled = Placement.plan({
    rows: rows,
    id: "tray",
    place: "bar",
    beforeId: "clock",
    kind: "widget",
    declaredZone: "right"
});
assert.equal(Placement.sameRows(settled.rows, rows), true, "so the writer has nothing to write");
const moved = Placement.plan({
    rows: rows,
    id: "clock",
    place: "bar",
    beforeId: "tray",
    kind: "widget",
    declaredZone: "right"
});
assert.deepEqual(moved.rows.map(entry => entry.id), ["clock", "tray"]);
assert.equal(Placement.sameRows(moved.rows, rows), false, "a move that changes the order is written");
'

    check_js "a status icon switched off is switched out of the icons list, and its row follows" "$PLACEMENT_JS" Placement '
const rows = [{ id: "statusIcon:battery", enabled: true, zone: "right" }];
const off = Placement.plan({
    rows: rows,
    id: "statusIcon:battery",
    place: "off",
    kind: "statusIcon",
    declaredZone: "right"
});
assert.equal(off.iconEnabled, false);
assert.equal(off.rows[0].enabled, false, "a row that said otherwise is the older answer");
const on = Placement.plan({
    rows: off.rows,
    id: "statusIcon:battery",
    place: "bar",
    kind: "statusIcon",
    declaredZone: "right"
});
assert.equal(on.iconEnabled, true);
assert.deepEqual(on.rows, [{ id: "statusIcon:battery", enabled: true, zone: "right" }], "and it holds the place it had");
'

    check_js "a status icon dropped in the box gets a row that says so" "$PLACEMENT_JS" Placement '
const boxed = Placement.plan({
    rows: [{ id: "tray", enabled: true, zone: "right" }, { id: "statusIcons", enabled: true, zone: "right" }],
    id: "statusIcon:battery",
    place: "tray",
    kind: "statusIcon",
    declaredZone: "right",
    widgets: [{ id: "tray" }, { id: "statusIcons" }],
    anchorOf: id => id.startsWith("statusIcon:") ? "statusIcons" : ""
});
assert.deepEqual(boxed.rows.map(entry => [entry.id, entry.zone]), [
    ["tray", "right"],
    ["statusIcon:battery", "tray"],
    ["statusIcons", "right"]
], "a row of its own, in front of the group it came out of");
assert.equal(boxed.iconEnabled, true, "still one of the icons the list draws");
'

    check_js "a status icon dropped back on the bar gives up its row, so its own place in the list returns" "$PLACEMENT_JS" Placement '
const onBar = Placement.plan({
    rows: [{ id: "tray", enabled: true, zone: "right" }, { id: "statusIcon:battery", enabled: true, zone: "tray" }],
    id: "statusIcon:battery",
    place: "bar",
    zone: "right",
    kind: "statusIcon",
    declaredZone: "right"
});
assert.deepEqual(onBar.rows.map(entry => entry.id), ["tray"]);
assert.equal(onBar.iconEnabled, true);
'

    check_js "a tray app is shown by its own state, and a row is only the place a drag gives it" "$PLACEMENT_JS" Placement '
const request = {
    kind: "trayItem",
    id: "tray:cachy-update",
    trayKey: "cachy-update",
    declaredZone: "right",
    compact: true
};
const off = Placement.plan(Object.assign({}, request, {
    rows: [{ id: "tray", enabled: true, zone: "right" }],
    place: "off"
}));
assert.equal(off.trayState, "hidden", "off is the tray being told to hide it");
assert.deepEqual(off.rows.map(entry => [entry.id, entry.enabled]), [["tray", true], ["tray:cachy-update", false]],
    "with a row that keeps it out of the bar and the box alike");

const shown = Placement.plan(Object.assign({}, request, {
    rows: [{ id: "tray", enabled: true, zone: "right" }, { id: "tray:cachy-update", enabled: false, zone: "right" }],
    place: "bar"
}));
assert.equal(shown.trayState, "visible");
assert.deepEqual(shown.rows.map(entry => [entry.id, entry.enabled]), [["tray", true], ["tray:cachy-update", true]],
    "shown again in the place the row held");

const boxed = Placement.plan(Object.assign({}, request, {
    rows: [{ id: "tray", enabled: true, zone: "right" }, { id: "tray:cachy-update", enabled: true, zone: "right" }],
    place: "tray"
}));
assert.equal(boxed.trayState, "collapsed", "compact mode waits in the box");
assert.deepEqual(boxed.rows.map(entry => entry.id), ["tray", "tray:cachy-update"],
    "and holds a row saying it waits there, so a drag can put it anywhere in the box");
assert.equal(boxed.rows[1].zone, "tray", "which is the box and not the bar");

const boxedBefore = Placement.plan(Object.assign({}, request, {
    rows: [{ id: "clock", enabled: true, zone: "right" }, { id: "statusIcon:battery", enabled: true, zone: "right" }],
    place: "tray",
    beforeId: "clock"
}));
assert.deepEqual(boxedBefore.rows.map(entry => entry.id), ["tray:cachy-update", "clock", "statusIcon:battery"],
    "dropped among the icons waiting in the box, it goes where it was put");
assert.equal(boxedBefore.rows[0].zone, "tray");

const pinned = Placement.plan(Object.assign({}, request, {
    rows: [{ id: "tray", enabled: true, zone: "right" }, { id: "clock", enabled: true, zone: "right" }],
    place: "bar",
    beforeId: "clock"
}));
assert.deepEqual(pinned.rows.map(entry => entry.id), ["tray", "tray:cachy-update", "clock"],
    "dropped on an icon, it holds a row in front of it");
assert.equal(pinned.rows[1].zone, "right");
'

    check_js "a row for an icon the list does not hold goes beside the neighbours it is declared with" "$PLACEMENT_JS" Placement '
const widgets = [{ id: "tray" }, { id: "updateIndicator" }, { id: "clock" }, { id: "power" }];
assert.equal(Placement.insertIndex([{ id: "tray" }, { id: "clock" }], "updateIndicator", widgets), 1,
    "after the last row whose widget comes before it in the registry");
assert.equal(Placement.insertIndex([], "power", widgets), 0);
assert.equal(Placement.insertIndex([{ id: "tray" }], "statusIcon:battery", widgets, "statusIcons"), 1,
    "an icon from a group goes where the group is");
assert.equal(Placement.insertIndex([{ id: "clock" }], "tray:cachy-update", widgets, "tray"), 1);
'
}

test_a_tray_icon_is_a_bar_icon() {
    local icon="$REPO_ROOT/shell/modules/bar/components/BarIcon.qml"
    assert_file_matches "$TRAY_ITEM" '^BarIcon \{' \
        "a tray icon is the bar's own icon, not a second kind that only looks like one"
    assert_file_contains "$TRAY_ITEM" 'glyphComponent: Component {' \
        "the app supplies the glyph; the slot, the name, the drag and the buttons are the icon's"
    assert_file_contains "$TRAY_ITEM" 'dragKind: "icon"' \
        "and it says a drag of it carries a tray icon"
    assert_file_contains "$icon" 'signal middleActivated()' \
        "which is where the second action a tray app offers lives"
    assert_file_contains "$icon" 'onDropped: root.suppressClick = true' \
        "and the release that ends a drag is not read as a click on the icon"
    assert_file_contains "$icon" 'readonly property real iconScale: 1.2 * root.barScale' \
        "a bar made thinner shrinks its icons with it, instead of drawing them past its edge - and the tray's box draws its icons at that same size"
    assert_file_not_contains "$icon" 'scale: root.iconScale' \
        "the glyph is drawn at that size instead of being scaled into it, which would stretch a glyph rendered smaller"
    assert_file_contains "$TRAY_ITEM" 'Math.round(Tokens.font.icon.small.pointSize * 1.33 * root.iconScale)' \
        "and an app's bitmap is asked for at the size it is drawn at, so it is not upscaled"
    assert_file_contains "$TRAY_ITEM" 'StyledClippingRect {' \
        "an app's bitmap is clipped to a small radius"
    assert_file_contains "$TRAY_ITEM" 'radius: Tokens.rounding.extraSmall * root.iconScale' \
        "which follows the icon's scale"
    assert_file_contains "$STATUS_ICON" 'fontScale: root.iconScale' \
        "a glyph icon is asked for at that size too, rather than scaled up from its font size"
    for gone in 'StateLayer' 'QsMenuOpener' 'Tooltip' 'TrayDragGesture' 'ColouredIcon'; do
        if [[ "$gone" != 'QsMenuOpener' && "$gone" != 'ColouredIcon' ]]; then
            assert_file_not_contains "$TRAY_ITEM" "$gone {" \
                "the icon draws its own $gone, so the tray item must not draw a second one"
        fi
    done
}

test_the_hidden_icons_box_is_icons_only() {
    assert_file_not_contains "$TRAY_OVERFLOW" "qsTr(" \
        "the box holds tiles, not copy"
    assert_file_contains "$TRAY_OVERFLOW" 'BarComponents.BarWidgetCell' \
        "the widgets in the box are the bar's own, so they stay live there"
    assert_file_contains "$TRAY_OVERFLOW" 'readonly property real innerPadding: Tokens.padding.medium * root.scaleOffset / 2' \
        "the box's inner padding is halved"
    assert_file_contains "$TRAY_OVERFLOW" 'readonly property real buttonSize: Math.max(22, BarWidgets.barThickness - Tokens.padding.extraSmall * 2)' \
        "every element is a button the same size as the one in the tray capsule"
    assert_file_contains "$TRAY_OVERFLOW" 'readonly property real cell: Math.max(44 * root.scaleOffset * root.fontScale, root.buttonSize + Tokens.padding.extraSmall * 2)' \
        "and its cell always leaves room for that button plus p-1"
    assert_file_contains "$TRAY_OVERFLOW" 'id: cellHover' \
        "every element has a hover state"
    assert_file_contains "$TRAY_OVERFLOW" 'opacity: cell.hovered ? 0.12 : 0' \
        "the same strength the tray capsule buttons use"
    assert_file_contains "$TRAY_OVERFLOW" 'color: Colours.palette.m3onSurface' \
        "with the same wash"
    assert_file_contains "$TRAY_OVERFLOW" 'radius: Tokens.rounding.full' \
        "and the same round shape"
    assert_file_contains "$TRAY_OVERFLOW" 'width: root.buttonSize' \
        "at one size for every button"
    assert_file_contains "$TRAY_OVERFLOW" 'ownHover: false' \
        "the icons inside do not draw a second hover of their own"
    assert_file_contains "$CONFIG" 'CONFIG_PROPERTY(int, columns, 6)' \
        "the tray keeps an items-per-row setting"
    assert_file_contains "$PAGE" 'SliderRow {' \
        "and exposes it as the shared Nexus slider"
    assert_file_contains "$PAGE" 'label: qsTr("Items per row")' \
        "named after what it controls"
    assert_file_contains "$PAGE" 'visible: Config.bar.tray.compact && Config.bar.tray.style === "box"' \
        "the row is hidden when the open tray has no grid"
    assert_file_contains "$REPO_ROOT/shell/components/controls/SliderRow.qml" 'readonly property bool inlineLayout: root.width >= root.sliderWidth + 360' \
        "the shared slider row measures whether the slider fits beside the text"
    assert_file_contains "$REPO_ROOT/shell/components/controls/SliderRow.qml" 'columns: root.inlineLayout ? 2 : 1' \
        "it puts the slider on the right while it fits"
    assert_file_contains "$REPO_ROOT/shell/components/controls/SliderRow.qml" 'Layout.fillWidth: !root.inlineLayout' \
        "and gives it the full width once it wraps below"
    assert_file_contains "$PAGE" 'onMoved: value => GlobalConfig.bar.tray.columns = Math.round(3 + value * 7)' \
        "with a three-to-ten range"
    assert_file_contains "$TRAY_OVERFLOW" 'readonly property int maxColumns: Math.max(3, Math.min(10, Config.bar.tray.columns))' \
        "the box reads its row size from that setting"
    assert_file_contains "$TRAY_OVERFLOW" 'readonly property int columns: Math.max(root.minColumns, Math.min(root.maxColumns, root.filled))' \
        "a short row is only as wide as the icons in it"
    assert_file_contains "$TRAY_OVERFLOW" 'readonly property int rows: Math.max(root.minRows, Math.ceil(root.filled / root.columns))' \
        "and every icon past six adds another row"
    assert_file_not_contains "$TRAY_OVERFLOW" 'root.filled === 0 ? 1 : 0' \
        "a box with nothing in it is only the room it keeps: a stand-in cell reads as something to press"
    assert_file_contains "$TRAY_OVERFLOW" 'BarComponents.StatusIcon' \
        "a status icon in the box is a cell the box sizes, not a widget that sizes itself"
    assert_file_not_contains "$TRAY_OVERFLOW" 'RowLayout' \
        "every entry is a cell of the one grid, with nothing on a line of its own"
    assert_file_contains "$TRAY_OVERFLOW" 'function trayDropAt(window: var, x: real, y: real): bool' \
        "anything the tray draws can be dropped into the box"
    assert_file_contains "$TRAY_OVERFLOW" 'BarComponents.BarWidgetCell' \
        "the box draws the widgets it holds with the bar's own delegate, so they stay live there"
    assert_file_not_contains "$BAR" 'trayWidgetDelegate' \
        "and the bar does not hand its popout state a component to do it with"
    assert_file_contains "$GESTURE" 'grabPermissions: PointerHandler.CanTakeOverFromAnything' \
        "a drag over a widget takes the gesture without stealing the click under it"
    assert_file_contains "$GESTURE" 'TrayDrag.move(root.screenPoint(centroid.scenePosition))' \
        "and reports where the pointer is on the screen, so the drop can be resolved"
}

test_the_bar_row_is_as_tight_as_its_icons_allow() {
    assert_file_contains "$BAR" 'readonly property real iconSpacing: Tokens.spacing.small' \
        "the gap between two icons is one number"
    assert_file_contains "$ROWS_JS" 'along += row.length + spacing' \
        "and every row is placed with that same gap after it"
    assert_file_contains "$ROWS_JS" 'length: Math.max(0, along - (count > 0 ? spacing : 0))' \
        "the zone's own length is its rows and the gaps between them, never a gap past the last"
    assert_file_not_contains "$BAR" 'columnSpacing: Tokens.spacing.medium' \
        "no zone keeps a wider gap of its own"
    assert_file_contains "$BAR" 'readonly property real minX: leftZone.x + leftZone.width + Tokens.spacing.medium' \
        "while the room between the three zones stays as it was"
    assert_file_not_contains "$TRAY" 'showSeparator' \
        "the tray capsule has no separator between the chevron and its apps"
}

test_the_chevron_offers_the_same_hand_as_the_icons() {
    assert_file_contains "$TRAY" 'cursorShape: Qt.PointingHandCursor' \
        "the chevron offers the same hand cursor the icons beside it use"
}

test_every_bar_icon_answers_the_pointer_like_the_chevron() {
    local icon
    icon="$(cat "$BAR_ICON")"

    assert_contains "$icon" 'color: root.capsuleHover ? Colours.palette.m3onSurface : Colours.tPalette.m3surfaceContainer' \
        "a tray button takes the dock capsule's wash while the rest keep their own"
    assert_contains "$icon" 'opacity: root.capsuleHover ? (area.containsMouse ? 0.12 : 0) : (root.ownHover && area.containsMouse ? 0.9 : 0)' \
        "and shows it at the dock capsule's strength"
    assert_contains "$icon" 'width: root.hoverExtent' \
        "sized to its button tile or the glyph"
    assert_contains "$icon" 'StateLayer {' \
        "an icon is a real button with a press state"
    assert_contains "$icon" 'showHoverBackground: false' \
        "without a second hover background of its own"
    assert_file_contains "$TRAY" 'expandHover: false' \
        "the tray-open button has no hover wash"
    assert_file_contains "$TRAY" 'centerExpandIcon: true' \
        "its icon is centred in the segment"
    assert_file_not_contains "$TRAY" 'expandIconName' \
        "it uses the SplitButton's original icon"
    assert_file_not_contains "$TRAY" 'expandIconFontStyle' \
        "and its original size"
    assert_file_contains "$TRAY" 'expandIconAngle: {' \
        "the icon turns to the tray's direction"
    assert_file_contains "$TRAY" 'return root.expanded ? 270 : 90;' \
        "left while the inline tray is closed"
    assert_file_contains "$TRAY" 'return root.trayOpen ? (base + 180) % 360 : base;' \
        "up for the modern tray and flipped while it is open"
    assert_file_contains "$REPO_ROOT/shell/components/controls/SplitButton.qml" 'property bool centerExpandIcon: false' \
        "the split button can centre its expand icon"
}

test_the_tray_buttons_hover_inside_the_capsule() {
    assert_file_not_contains "$TRAY" 'hoverFill' \
        "the capsule itself has no hover"
    assert_file_not_contains "$TRAY" 'capsuleHover.hovered' \
        "nor a capsule-wide hover state"
    assert_file_contains "$TRAY" 'readonly property real buttonSize: Math.max(22, root.barThickness - Tokens.padding.extraSmall * 2)' \
        "each button is smaller than the capsule"
    assert_file_contains "$TRAY" 'readonly property int padding: root.hasContent ? Tokens.padding.extraSmall : 0' \
        "leaving a p-1 padding inside the capsule"
    assert_file_contains "$TRAY" 'Layout.preferredWidth: root.buttonSize' \
        "the buttons are laid out at that size"
    assert_file_contains "$TRAY" 'Layout.preferredHeight: root.buttonSize' \
        "on both axes"
    assert_file_contains "$TRAY" 'readonly property int spacing: Tokens.spacing.extraSmall' \
        "the gap between the buttons is gap-1 too"
    assert_file_contains "$TRAY" 'SplitButton {' \
        "the tray capsule is the Material 3 split button"
    assert_file_contains "$TRAY" 'expandFirst: false' \
        "with the chevron segment last and the rest of the capsule before it"
    assert_file_contains "$TRAY" 'vertical: !root.isHorizontal' \
        "that follows the bar's orientation"
    assert_file_contains "$TRAY" 'showLeft: root.hasSegments' \
        "the main segment only shows when there is something in it"
    assert_file_contains "$TRAY" 'showExpand: root.showArrow' \
        "and the chevron segment only when the tray has overflow"
    assert_file_contains "$TRAY" 'leftInteractive: false' \
        "the main segment is a group of buttons, not one button"
    assert_file_contains "$TRAY" 'customExpand: true' \
        "the expand segment drives the tray instead of a menu"
    assert_file_contains "$TRAY" 'expandOpen: root.trayOpen' \
        "and uses the tray's open state for its radius"
    assert_file_contains "$TRAY" 'readonly property bool trayOpen: Boolean((root.popouts && root.popouts.hasCurrent && root.popouts.currentName === "trayOverflow") || (root.inlineMode && root.expanded))' \
        "the tray knows when it is open"
    assert_file_contains "$TRAY" 'onExpandClicked: button => {' \
        "the expand click is handled by the tray"
    assert_file_contains "$TRAY" 'buttonHeight: root.barThickness' \
        "at the bar's thickness"
    assert_file_contains "$TRAY" 'leftColour: "transparent"' \
        "the main segment's own shape is transparent so its button groups draw themselves"
    assert_file_contains "$TRAY" 'expandColour: root.segmentColour' \
        "the expand button keeps the capsule color"
    assert_file_contains "$TRAY" 'id: keyboardSegment' \
        "the keyboard layout is the first segment"
    assert_file_contains "$TRAY" 'id: unpinnedSegment' \
        "followed by the inline overflow's own split segment"
    assert_file_contains "$TRAY" 'id: pinnedSegment' \
        "and then the pinned apps segment"
    assert_file_contains "$TRAY" 'id: kbLayoutLabel' \
        "the keyboard layout is the segment label"
    assert_file_contains "$TRAY" 'text: Kwin.kbLayout' \
        "using the active layout code"
    assert_file_contains "$TRAY" 'Tokens.font.mono.builders.small.scale(0.8).build()' \
        "with a compact three-letter label"
    assert_file_contains "$TRAY" 'text: "WWW"' \
        "whose width is reserved from the widest three letters"
    assert_file_contains "$TRAY" 'kbLayoutMetrics.advanceWidth + kbSidePadding * 2' \
        "with padding on both sides of it"
    assert_file_contains "$TRAY" 'root.openKeyboardLayout(keyboardSegment)' \
        "and the whole segment opens the keyboard layout popout"
    assert_file_contains "$REPO_ROOT/shell/services/KbLayout.qml" 'us: "ENG"' \
        "the keyboard layout is shown as the three-letter Windows code"
    assert_file_contains "$REPO_ROOT/shell/services/KbLayout.qml" 'ru: "RUS"' \
        "for the common layouts too"
    assert_file_contains "$REPO_ROOT/shell/services/KbLayout.qml" 'return source.slice(0, 3).toUpperCase()' \
        "with a three-letter uppercase fallback"
    assert_file_contains "$TRAY" 'readonly property bool unpinnedSegmentVisible: root.inlineExtraEntries.length > 0' \
        "the unpinned segment follows the inline setting"
    assert_file_contains "$TRAY" 'readonly property bool kbSegmentVisible: root.showTrayIcons && BarWidgets.trayAbsorbsKbLayout() && (Kwin.kbLayout || "").length > 0' \
        "the keyboard segment knows when it has something to show"
    assert_file_contains "$REPO_ROOT/shell/modules/bar/BarWidgets.qml" 'function trayAbsorbsKbLayout(): bool' \
        "and the bar stops drawing the standalone keyboard icon"
    assert_file_contains "$TRAY" 'capsuleHover: true' \
        "the pinned apps draw the capsule hover"
    assert_file_contains "$TRAY" 'hoverSize: root.buttonSize' \
        "at the button's size, not the icon's"
    assert_file_contains "$REPO_ROOT/shell/components/controls/SplitButton.qml" 'default property alias contentData: customContent.data' \
        "the split button accepts the pinned app buttons as custom main content"
    assert_file_contains "$REPO_ROOT/shell/components/controls/SplitButton.qml" 'property bool customExpand: false' \
        "and can drive its expand segment without a menu"
    assert_file_contains "$BAR_ICON" 'property bool capsuleHover: false' \
        "the bar icon can take the capsule's hover style"
    assert_file_contains "$BAR_ICON" 'radius: root.capsuleHover ? Tokens.rounding.full' \
        "but only the tray's buttons are round"
}

test_bar_capsules_pad_both_axes_alike() {
    local status dock

    status="$(cat "$REPO_ROOT/shell/modules/bar/components/StatusIcons.qml")"
    dock="$(cat "$REPO_ROOT/shell/modules/bar/components/Dock.qml")"

    assert_contains "$status" 'readonly property real buttonSize: Math.max(22, root.barThickness - Tokens.padding.extraSmall * 2)' \
        "the status pill uses the tray capsule's button size"
    assert_contains "$status" 'readonly property int padding: root.showPill ? Tokens.padding.extraSmall : 0' \
        "and the same p-1 inset when it is a capsule"
    assert_contains "$status" 'readonly property int spacing: Tokens.spacing.extraSmall' \
        "with the same gap between buttons"
    assert_contains "$status" 'TrayInlineButton {' \
        "each status icon is the capsule's button"
    assert_file_contains "$REPO_ROOT/shell/modules/bar/components/TrayInlineButton.qml" 'target.ownHover = false;' \
        "the button wrapper switches off the icon's own hover"
    assert_file_contains "$REPO_ROOT/shell/modules/bar/components/TrayInlineButton.qml" 'target.showPressRipple = false;' \
        "and the extra press background"
    assert_file_contains "$REPO_ROOT/shell/modules/bar/components/TrayInlineButton.qml" 'target.width = root.buttonSize;' \
        "while its hit target fills the same button size as the pinned icons"
    assert_file_contains "$REPO_ROOT/shell/components/StateLayer.qml" 'property bool showPressRipple: true' \
        "StateLayer can turn its press ripple off"
    assert_file_contains "$REPO_ROOT/shell/modules/bar/components/BarWidgetDelegate.qml" 'function onOwnHoverChanged(): void' \
        "the capsule hover flag also reaches icons that were already loaded"
    assert_contains "$dock" 'property real spacing: Tokens.spacing.extraSmall' \
        "the bar dock uses the tray's gap-1 between buttons"
    assert_contains "$dock" 'property real padding: Tokens.padding.extraSmall' \
        "and the tray's p-1 capsule padding"
}

test_a_drag_does_not_outlive_the_icon_that_started_it() {
    assert_file_contains "$GESTURE" 'Component.onDestruction: {' \
        "the bar rebuilds a row when its widgets change, and the icon being dragged can be one of them"
    assert_file_contains "$GESTURE" 'TrayDrag.cancel();' \
        "a drag no longer in a position to be dropped is ended, not left running"
    assert_file_contains "$GESTURE" 'if (TrayDrag.active)' \
        "and one left running anyway is cleared before the next drag begins, rather than refusing it"
}

test_a_drop_lands_anywhere_on_the_bar() {
    assert_file_contains "$BAR" 'TrayDrag.register(root)' \
        "the bar takes drops of its own"
    assert_file_contains "$BAR" 'TrayDrag.claimedByAnother(root, x, y)' \
        "and leaves a point to a group that will take the drop, along with the marker that says so"
    assert_file_not_contains "$BAR" 'groupTakesDrop' \
        "asking each target itself was the bar re-deriving the dispatcher's own order"
    assert_file_contains "$BAR" 'BarPlacements.setPlacement(id, "bar", {' \
        "a drop on the bar writes a place like any other"
    assert_file_contains "$BAR" 'zone: zone ? zone.zone : "right",' \
        "in the zone the pointer was in, so an icon can be put left, middle or right"
    assert_file_contains "$BAR" 'const beforeId = slot?.id ?? "";' \
        "and in front of the icon the line marks, or at the end of that zone"
    assert_file_contains "$BAR" 'id: dropMarker' \
        "with the same insertion line the tray draws at the slot it would take"
}

test_a_tray_icon_dropped_on_its_neighbour_moves() {
    assert_file_contains "$TRAY" 'function pinnedDrop(x: real, y: real): var' \
        "the tray resolves the pinned slot under the pointer"
    assert_file_contains "$TRAY" 'BarPlacements.pinTray(source.key, info.key, info.after)' \
        "so an icon dropped on its neighbour is ordered there too"
    assert_file_contains "$TRAY" 'TrayRegistry.moveKey(TrayDrag.key, info.key, info.after)' \
        "and crossing an icon while dragging reorders it the way the dock does"

    check_js "a tray icon lands in front of the one it was dropped on" "$PLACEMENT_JS" Placement '
const rows = [
    { id: "trayItem:a", enabled: true, zone: "right" },
    { id: "trayItem:b", enabled: true, zone: "right" },
    { id: "trayItem:c", enabled: true, zone: "right" }
];
const widgets = [{ id: "tray" }, { id: "trayItem:a" }, { id: "trayItem:b" }, { id: "trayItem:c" }];
const outcome = Placement.plan({
    rows: rows,
    id: "trayItem:c",
    place: Placement.BAR,
    zone: "right",
    beforeId: "trayItem:a",
    kind: "trayItem",
    declaredZone: "right",
    widgets: widgets,
    zones: {},
    anchorOf: function () { return "tray"; },
    trayKey: "c",
    compact: true
});
assert.deepEqual(outcome.rows.map(row => row.id), ["trayItem:c", "trayItem:a", "trayItem:b"], "c moved in front of a");
assert.equal(outcome.trayState, "visible", "and stays on the bar");
assert.equal(outcome.trayKey, "c", "for the tray list to order the same way");
'

    check_js "an icon dropped on another cell in the box is ordered there too" "$PLACEMENT_JS" Placement '
const rows = [
    { id: "statusIcon:microphone", enabled: true, zone: "tray" },
    { id: "statusIcon:clipboard", enabled: true, zone: "tray" },
    { id: "statusIcon:nightlight", enabled: true, zone: "tray" }
];
const widgets = [{ id: "statusIcon:microphone" }, { id: "statusIcon:clipboard" }, { id: "statusIcon:nightlight" }];
const outcome = Placement.plan({
    rows: rows,
    id: "statusIcon:nightlight",
    place: Placement.TRAY,
    beforeId: "statusIcon:microphone",
    kind: "statusIcon",
    declaredZone: "right",
    widgets: widgets,
    zones: {},
    anchorOf: function () { return ""; },
    compact: true
});
assert.deepEqual(outcome.rows.map(row => row.id), ["statusIcon:nightlight", "statusIcon:microphone", "statusIcon:clipboard"], "in front of the one it was dropped on");
assert.equal(outcome.rows[0].zone, "tray", "and still in the box");
'

    check_js "an icon dropped on itself keeps its place" "$PLACEMENT_JS" Placement '
const rows = [
    { id: "trayItem:a", enabled: true, zone: "right" },
    { id: "trayItem:b", enabled: true, zone: "right" }
];
const widgets = [{ id: "tray" }, { id: "trayItem:a" }, { id: "trayItem:b" }];
const outcome = Placement.plan({
    rows: rows,
    id: "trayItem:b",
    place: Placement.BAR,
    zone: "right",
    beforeId: "trayItem:b",
    kind: "trayItem",
    declaredZone: "right",
    widgets: widgets,
    zones: {},
    anchorOf: function () { return "tray"; },
    trayKey: "b",
    compact: true
});
assert.deepEqual(outcome.rows.map(row => row.id), ["trayItem:a", "trayItem:b"], "nothing moved");
'
}

test_the_tray_marks_a_drop_with_a_bar_not_a_ring() {
    assert_file_not_contains "$TRAY" 'border.width: root.dropTargetActive' \
        "an empty tray marks where a drop lands with the same bar as a full one, not a ring around the hole it leaves"
    assert_file_contains "$TRAY" 'visible: root.isHorizontal && dropMarker.active' \
        "the marker shows wherever a drop would land, including the empty tray"
    assert_file_contains "$TRAY" 'dropMarker.slot ? Math.round(dropMarker.slot.mapToItem(root, 0, 0).x - root.spacing / 2 - width / 2)' \
        "between two icons it sits in the gap before the one it would take the place of"
    assert_file_contains "$TRAY" ': Math.round(root.width / 2 - width / 2)' \
        "and with no icons to sit between, in the space the first one would take"
    local status_icons="$REPO_ROOT/shell/modules/bar/components/StatusIcons.qml"
    assert_file_not_contains "$status_icons" 'border.width: root.dropTargetActive' \
        "the status icons container drops the same ring"
    assert_file_contains "$status_icons" 'visible: root.isHorizontal && dropMarker.active' \
        "and marks a drop the same way"
}

test_a_drop_in_the_box_lands_before_the_cell_it_marks() {
    if ! command -v node >/dev/null 2>&1; then
        skip_test "node is not available"
        return 0
    fi

    check_js "a drop to the left of where the icon was lands in front of the cell it marks" "$PLACEMENT_JS" Placement '
const cells = ["a", "b", "c", "d"];
const rest = id => cells.filter(other => other !== id);
const before = (carried, slot) => rest(carried)[Placement.dropIndex(slot, cells.indexOf(carried))];

assert.equal(before("b", 2), "c", "carried left of the slot: the places after it shift back one");
assert.equal(before("a", 1), "b");
assert.equal(before("a", 0), "b", "dropped on itself, it stays where it was");
assert.equal(before("d", 1), "b", "carried right of the slot: nothing shifted, so nothing is taken off");
'

    check_js "a drop past the last cell is the end of the box" "$PLACEMENT_JS" Placement '
const cells = ["a", "b", "c"];
assert.equal(Placement.dropIndex(3, 0), 2, "the carried cell came out, so the end is one place in");
assert.equal(cells.filter(id => id !== "a")[Placement.dropIndex(3, 0)], undefined);
assert.equal(Placement.dropIndex(1, -1), 1, "a grid that does not hold the carried icon counts as it is");
'

    assert_file_contains "$REPO_ROOT/shell/modules/bar/popouts/TrayOverflow.qml" \
        'rest[Placement.dropIndex(slot, cells.findIndex(carried))]' \
        "and the box reads its cell that way rather than indexing the drawn grid"
}

test_a_move_lands_without_redrawing_the_row() {
    assert_file_not_contains "$TRAY" 'from: 0' \
        "one icon moving must not scale every icon in the tray in from nothing"
    assert_file_not_contains "$TRAY" 'properties: "scale"' \
        "the tray's icons keep their size: the row is rebuilt when the bar's list is written, not moved"
    assert_file_not_contains "$TRAY_OVERFLOW" 'from: 0' \
        "and the box's cells are not scaled in either"
    assert_file_contains "$TRAY" 'zone: isTrayRow ? undefined : root.zone,' \
        "a widget dropped on the bar is placed and moved in one write"
    assert_file_contains "$PLACEMENT" "function setPlacement(id: string, place: string, options: var): void" \
        "because placing and moving are one statement"
}

test_the_tray_is_as_wide_as_its_icons_right_away() {
    for axis in implicitWidth implicitHeight; do
        assert_file_not_contains "$TRAY" "Behavior on $axis" \
            "the surface takes the size its icons need at once, rather than springing after the bar has already reflowed"
    done
    assert_file_contains "$TRAY" 'readonly property real nonAnimWidth: {' \
        "the width is counted from the row the icons are in"
    assert_file_contains "$TRAY" 'implicitWidth: isHorizontal ? nonAnimWidth : barThickness' \
        "and it is that count the surface is drawn at"
}

test_the_box_is_the_size_its_cells_are() {
    assert_file_contains "$TRAY_OVERFLOW" 'implicitWidth: root.gridWidth' \
        "the box is as wide as its cells, so nothing a cell holds can stretch the panel"
    assert_file_contains "$TRAY_OVERFLOW" 'implicitHeight: root.gridHeight' \
        "and as tall"
    assert_file_not_contains "$TRAY_OVERFLOW" 'grid.implicitWidth' \
        "measuring the grid instead is what let one wide widget open the box halfway across the screen"
    assert_file_contains "$TRAY_OVERFLOW" 'readonly property int minColumns: 1' \
        "a box keeps room for a few icons before it holds any"
    assert_file_contains "$TRAY_OVERFLOW" 'readonly property int minRows: 1' \
        "in both directions, so one icon is not a hole the size of one icon"
    assert_file_contains "$TRAY_OVERFLOW" 'readonly property real gap: Tokens.spacing.small * root.scaleOffset' \
        "the cells are spaced to be read apart from each other"
    assert_file_not_contains "$TRAY_OVERFLOW" 'popoutMargin' \
        "its frame is only the room the glyphs need, and the entry that opens it says so: an item is not loaded when its frame is first laid out"
    local popouts_content="$REPO_ROOT/shell/modules/bar/popouts/Content.qml"
    assert_file_not_contains "$popouts_content" 'contentMargin: Tokens.padding.small' \
        "the box opens at the same frame margin as every other popout"
    assert_file_not_contains "$popouts_content" 'fadeType: Anim.DefaultSpatial' \
        "and shares the popout fade instead of asking for its own"
    local content_window="$REPO_ROOT/shell/modules/drawers/ContentWindow.qml"
    assert_file_not_contains "$content_window" 'isFloatingTray' \
        "the box is not a floating tray with its own inset"
    local clip_wrapper="$REPO_ROOT/shell/modules/bar/popouts/ClipWrapper.qml"
    assert_file_not_contains "$clip_wrapper" 'floatingGap' \
        "the box slides out from the bar like every other popout"
    local wrapper="$REPO_ROOT/shell/modules/bar/popouts/Wrapper.qml"
    assert_file_contains "$wrapper" 'readonly property bool blocksHoverNames: hasCurrent && !currentOwnsSurface' \
        "and it treats hover names like any other popout"
    assert_file_contains "$TRAY_OVERFLOW" 'anchors.centerIn: parent
                    visible: !widgetCell.isIcon' \
        "a widget in a cell is centred in it"
    assert_file_contains "$TRAY_OVERFLOW" 'scale: fit' \
        "and a widget too wide for the cell is fitted into it rather than left to overflow"
}

test_the_chevron_sits_inside_the_shared_capsule() {
    assert_file_contains "$TRAY" 'id: trayGroup' \
        "the chevron and the pinned apps are one SplitButton"
    assert_file_contains "$TRAY" 'readonly property var pinnedItems: root.showTrayIcons ? TrayRegistry.visibleItems : []' \
        "the pinned apps come from the tray's visible list"
    assert_file_contains "$TRAY" 'readonly property bool hasPinned: root.pinnedCount > 0' \
        "the tray knows whether it has pinned apps"
    assert_file_contains "$TRAY" 'readonly property bool filled: root.hasBackground && root.hasSegments' \
        "only a capsule with apps in it is drawn"
    assert_file_not_contains "$TRAY" 'id: separator' \
        "the pinned apps follow the chevron directly"
    assert_file_contains "$TRAY" 'id: pinnedRepeater' \
        "and the pinned apps are drawn inside that same capsule"
    assert_file_contains "$TRAY" 'Layout.alignment: root.isHorizontal ? Qt.AlignVCenter : Qt.AlignHCenter' \
        "in the order the capsule flows"
    assert_file_contains "$TRAY" 'if (TrayDrag.active)' \
        "the box is open for the whole drag, so the icon has somewhere to land"
}

test_the_pinned_tray_apps_share_the_capsule_with_the_chevron() {
    assert_file_contains "$TRAY" 'readonly property var pinnedItems: root.showTrayIcons ? TrayRegistry.visibleItems : []' \
        "the pinned apps are the tray's always-visible icons"
    assert_file_contains "$TRAY" 'readonly property bool filled: root.hasBackground && root.hasSegments' \
        "a capsule with no pinned apps stays without a background"
    assert_file_not_contains "$TRAY" 'id: separator' \
        "there is no separator between the chevron and the pinned apps"
    assert_file_contains "$TRAY" 'id: pinnedRepeater' \
        "and drawn in the same capsule"
    assert_file_contains "$TRAY" 'BarPlacements.pinTray(source.key, info.key, info.after)' \
        "a drop pins the app in the tray's own order"
    assert_file_contains "$TRAY" 'TrayRegistry.moveKey(TrayDrag.key, info.key, info.after)' \
        "dragging a pinned app across its neighbours reorders it like the dock"
    assert_file_contains "$TRAY" 'function pinnedDrop(x: real, y: real): var' \
        "the slot is read from the pinned apps the pointer is over"
    assert_file_contains "$REGISTRY" 'TrayRegistry.stateOfItem(item) !== "visible"' \
        "pinned icons are not also drawn as separate bar entries"
    assert_file_missing "$REPO_ROOT/shell/modules/bar/components/PinnedTray.qml" \
        "there is no second capsule for pinned tray icons"
    assert_file_contains "$REPO_ROOT/shell/services/ConfigMigrations.qml" 'entry.id !== "pinnedTray"' \
        "an old saved widget list loses the retired capsule"
}

test_the_modern_tray_box_opens_like_any_other_popout() {
    assert_file_not_contains "$REPO_ROOT/shell/modules/bar/popouts/ClipWrapper.qml" 'floatingGap' \
        "the box is not pushed away from the bar by a floating gap"
    assert_file_not_contains "$CONTENT_WINDOW" 'isFloatingTray' \
        "the drawer draws it with the same plate and inset as every other popout"
    assert_file_not_contains "$POPOUTS" 'contentMargin: Tokens.padding.small' \
        "the box uses the standard popout frame"
    assert_file_contains "$TRAY_OVERFLOW" 'implicitWidth: root.gridWidth' \
        "its size is still its six-wide grid"
}

test_the_tray_drag_matches_the_dock_where_it_lands() {
    assert_file_contains "$TRAY" 'root.pinnedDrop(TrayDrag.pos.x, TrayDrag.pos.y)' \
        "the pinned drop marker reads the same slot the drop will take"
    assert_file_contains "$TRAY" 'root.pinnedChild(dropMarker.info.key)' \
        "and draws the line beside that pinned app"
    assert_file_contains "$TRAY" 'dropMarker.after && dropMarker.slot' \
        "past a centre the line is on the far side, like the dock"
    assert_file_contains "$TRAY" 'onInlineModeChanged: {' \
        "leaving inline mode resets the expansion"
    assert_file_contains "$BAR" 'TrayDrag.kind === "icon"' \
        "a tray icon is not dropped onto the bar as a widget row"
    assert_file_contains "$BAR" 'if (source.kind === "icon")' \
        "and its drop cannot leave a dead bar row behind"
}

test_appmenu_and_pinned_popouts_stay_open_until_dismissed() {
    assert_file_contains "$APPMENU" 'popouts.staysOpen = true;' \
        "appmenu sets staysOpen so pointer exit does not close it"
    assert_file_contains "$REPO_ROOT/shell/modules/bar/components/StatusIcon.qml" 'root.popouts.staysOpen = true;' \
        "status icon popouts set staysOpen so pointer exit does not close them"
    assert_file_contains "$BAR" 'if (popouts.staysOpen && popouts.hasCurrent)' \
        "bar hover routing must not swap out a pinned popout"
    assert_file_contains "$INTERACTIONS" 'if (popouts.staysOpen)' \
        "the auto-hide timer must not dismiss a pinned popout"
    assert_file_contains "$CONTENT_WINDOW" '(panels.popouts.staysOpen && panels.popouts.hasCurrent)' \
        "pinned popouts must be recognized as transient overlays so the input mask covers the screen"
    assert_file_contains "$VISIBILITIES" 'bar?.popouts?.staysOpen && bar?.popouts?.hasCurrent' \
        "visibilities must broadcast pinned popout presence across all screens for dismissal"
    assert_file_contains "$INTERACTIONS" 'const boxOpen = popouts.staysOpen && popouts.hasCurrent;' \
        "interactions must track pinned popouts as dismissible boxes on outside click"
}

test_bar_interaction_area_reveals_on_bottom_and_right() {
    assert_file_contains "$INTERACTIONS" 'x > bar.x + bar.width - bar.clampedThickness && y >= bar.y && y <= bar.y + bar.height' \
        "bar reach on right must offset by clampedThickness so collapsed bars reveal on hover"
    assert_file_contains "$INTERACTIONS" 'y > bar.y + bar.height - bar.clampedThickness && x >= bar.x && x <= bar.x + bar.width' \
        "bar reach on bottom must offset by clampedThickness so collapsed bars reveal on hover"
}

test_a_zone_rewrites_only_the_rows_that_changed() {
    if ! command -v node >/dev/null 2>&1; then
        skip_test "node is not available"
        return 0
    fi

    check_js "a row that stays where it is gets rewritten, never rebuilt" "$ROWS_JS" Rows '
const ops = Rows.plan(["a", "b", "c"], [{ id: "a" }, { id: "b" }, { id: "c" }]);
assert.deepEqual(ops.map(o => o.op), ["set", "set", "set"]);
assert.deepEqual(ops.map(o => o.index), [0, 1, 2]);
'

    check_js "the model is never reordered: a row that is drawn elsewhere is rewritten where it is" "$ROWS_JS" Rows '
const ops = Rows.plan(["a", "b", "c"], [{ id: "c" }, { id: "a" }, { id: "b" }]);
assert.deepEqual(ops.map(o => o.op + ":" + o.index), ["set:2", "set:0", "set:1"],
    "every row is written in place, so the view never has to follow a reordering");
assert.deepEqual(Rows.plan(["a", "b", "c"], [{ id: "a" }, { id: "b" }, { id: "c" }]).map(o => o.op), ["set", "set", "set"]);
'

    check_js "rows that are gone are removed, and new ones inserted where they belong" "$ROWS_JS" Rows '
const gone = Rows.plan(["a", "b", "c"], [{ id: "b" }]);
assert.deepEqual(gone.map(o => o.op + ":" + o.index), ["remove:2", "remove:0", "set:0"],
    "removals run from the end so the surviving row keeps its index");
const added = Rows.plan(["a"], [{ id: "a" }, { id: "x" }, { id: "y" }]);
assert.deepEqual(added.map(o => o.op + ":" + o.index), ["set:0", "insert:1", "insert:2"]);
assert.deepEqual(added.filter(o => o.op === "insert").map(o => o.entry.id), ["x", "y"]);
'

    check_js "a row carried past several others is only rewritten, never added or taken out" "$ROWS_JS" Rows '
const ops = Rows.plan(["a", "b", "c", "d"], [{ id: "d" }, { id: "a" }, { id: "b" }, { id: "c" }]);
assert.deepEqual(ops.filter(o => o.op !== "set"), [], "the row keeps the item it was drawn with");
assert.deepEqual(ops.map(o => o.index).sort(), [0, 1, 2, 3]);
'

    check_js "a second row for the same icon is removed, not left to draw the icon twice" "$ROWS_JS" Rows '
const dupes = Rows.plan(["a", "a", "b"], [{ id: "a" }, { id: "b" }]);
assert.deepEqual(dupes.map(o => o.op + ":" + o.index), ["remove:0", "set:0", "set:1"],
    "the earlier copy goes, and the rows that stay keep their order");
const triples = Rows.plan(["a", "b", "a", "b"], [{ id: "b" }, { id: "a" }]);
assert.deepEqual(triples.filter(o => o.op === "remove").map(o => o.index).sort(), [0, 1]);
assert.deepEqual(triples.filter(o => o.op !== "remove").map(o => o.op + ":" + o.index), ["set:1", "set:0"],
    "what is left is written where it stands");
'

    check_js "an empty zone and a dropped row both end with no writes" "$ROWS_JS" Rows '
assert.deepEqual(Rows.plan([], []), []);
assert.deepEqual(Rows.plan(["a"], []), [{ op: "remove", index: 0 }]);
assert.deepEqual(Rows.plan([], [{ id: "a" }]), [{ op: "insert", index: 0, entry: { id: "a" } }]);
'

    assert_file_contains "$BAR_ZONE" 'for (const op of Rows.plan(root.rowIds(), root.entries ?? []))' \
        "the zone's rows are diffed against the ids the model holds"
    assert_file_contains "$BAR_ZONE" 'model: rowModel' "the zone is drawn from its row model"
    assert_file_contains "$BAR_ZONE" 'onEntriesChanged: root.sync()' \
        "every write to the entries reaches the row model"
}

test_a_zone_places_its_rows_the_way_it_draws_them() {
    if ! command -v node >/dev/null 2>&1; then
        skip_test "node is not available"
        return 0
    fi

    check_js "a gap goes between two rows and never past the last" "$ROWS_JS" Rows '
const placed = Rows.place([
    { id: "a", length: 10, breadth: 20 },
    { id: "b", length: 30, breadth: 10 }
], ["a", "b"], 2);
assert.equal(placed.length, 42, "10 + 2 + 30: the trailing gap is not in the zone");
assert.equal(placed.breadth, 20, "the zone is as thick as its longest row");
assert.deepEqual(placed.places.map(p => p.along), [0, 12]);
assert.deepEqual(placed.places.map(p => p.cross), [0, 5], "each row is centred on the longest");
'

    check_js "a row the entries do not name stands after the ones they do" "$ROWS_JS" Rows '
const placed = Rows.place([
    { id: "unnamed", length: 5, breadth: 5 },
    { id: "named", length: 5, breadth: 5 }
], ["named"], 2);
assert.deepEqual(placed.places.map(p => p.index), [1, 0],
    "the place carries the row\x27s own index, so the caller can find the item it belongs to");
'

    check_js "a row with no length of its own takes no place, so an empty group leaves no gap" "$ROWS_JS" Rows '
const placed = Rows.place([
    { id: "a", length: 10, breadth: 10 },
    { id: "empty", length: 0, breadth: 0, visible: true },
    { id: "b", length: 10, breadth: 10 }
], ["a", "empty", "b"], 2);
assert.equal(placed.length, 22, "the two icons and the one gap between them, not two gaps");
assert.deepEqual(placed.places.map(p => p.index), [0, 2], "and the empty row is handed no place");
assert.deepEqual(placed.places.map(p => p.along), [0, 12]);
'

    check_js "an invisible row takes no place either" "$ROWS_JS" Rows '
const placed = Rows.place([
    { id: "a", length: 10, breadth: 10 },
    { id: "hidden", length: 10, breadth: 10, visible: false }
], ["a", "hidden"], 2);
assert.equal(placed.length, 10);
assert.deepEqual(placed.places.map(p => p.index), [0]);
'

    check_js "the order is one rule, shared with the box" "$ROWS_JS" Rows '
const byId = cell => cell.id;
assert.deepEqual(Rows.ordered([{ id: "c" }, { id: "a" }, { id: "b" }], ["b", "c"], byId).map(c => c.id), ["b", "c", "a"],
    "the entries order the list and anything they do not name follows");
assert.deepEqual(Rows.ordered([{ id: "z" }, { id: "y" }], [], byId).map(c => c.id), ["z", "y"],
    "rows the entries rank the same keep the order they arrived in");
assert.deepEqual(Rows.ordered([{ id: "b" }, { id: "a" }], ["a", "b"], byId).map(c => c.id), ["a", "b"]);
'

    assert_file_contains "$REPO_ROOT/shell/modules/bar/popouts/TrayOverflow.qml" \
        'const entryIds = (GlobalConfig.bar.entries ?? []).map(entry => entry.id).filter(id => TrayRegistry.keyOfRow(id).length === 0);' \
        "the box orders its widgets with the bar's entries and leaves tray apps to the tray's order"
}

test_a_row_is_written_to_its_place_so_it_can_be_taken_there() {
    assert_file_not_contains "$BAR" 'GridLayout {' \
        "no zone hands its rows to a layout, which would rebuild them where they land"
    assert_file_contains "$BAR_ZONE" 'root.implicitWidth = root.isHorizontal ? placed.length : placed.breadth' \
        "a zone is as long as the places it hands out"
    assert_file_contains "$ROWS_JS" 'return at < 0 ? (ids || []).length : at;' \
        "every row the zone can see is placed, named by the entries or not"
    assert_file_contains "$ROWS_JS" 'return !!row && row.visible !== false && row.length > 0;' \
        "and a row with no length of its own takes no place, so an empty group leaves no gap"
    assert_file_contains "$BAR_ZONE" 'item.barZonePlaced = true' \
        "a row the zone placed says so, so it is animated when it moves next"
    assert_file_contains "$BAR_ZONE" 'const watcher = rowWatcher.createObject(root, { row: item });' \
        "a row that changes size reaches the placing from its own signal, not from a snapshot"
    assert_file_contains "$DELEGATE" 'enabled: wrapper.barZonePlaced' \
        "and only rows the bar places animate when they are moved"
    assert_contains "$(sed -n '/Behavior on x {/,/^        }/p' "$DELEGATE")" 'Anim {' \
        "the slide is the shared animation component, which carries the motion tokens"
    assert_contains "$(sed -n '/Behavior on x {/,/^        }/p' "$DELEGATE")" 'Anim.DefaultSpatial' \
        "and it uses the spatial curve a row moving sideways asks for"
}

run_tests
