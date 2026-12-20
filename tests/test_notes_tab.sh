#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TAB="$REPO_ROOT/shell/modules/dashboard/NotesTab.qml"
DASHBOARD="$REPO_ROOT/shell/modules/dashboard/Content.qml"
EXPORT="$REPO_ROOT/shell/scripts/export_config.py"

SRC="$(cat "$TAB")"

test_a_note_is_one_markdown_file_in_the_state_directory() {
    assert_contains "$SRC" 'readonly property string notesDir: `${root.stateDir}/notes`' "notes live under the shell's state directory"
    assert_contains "$SRC" "for f in \"\$1\"/*.md; do" "only markdown files are read as notes"
    assert_contains "$SRC" 'readonly property string legacyFile: `${root.stateDir}/notes_tab.json`' "the old JSON store is still found"
}

test_the_old_json_store_is_converted_rather_than_dropped() {
    assert_contains "$SRC" 'root.migrate(out.slice(1));' "an empty folder with a v1 file migrates it"
    assert_contains "$SRC" 'Quickshell.execDetached(["mv", "-n", root.legacyFile, `${root.legacyFile}.bak`]);' "the JSON is kept as a backup"
    assert_contains "$SRC" 'parts.push(`- [${item.checked ? "x" : " "}] ${item.text ?? ""}`);' "a v1 checklist becomes markdown checkboxes"
    assert_contains "$SRC" 'parts.push(`![${n.caption ?? n.title ?? ""}](${n.imagePath})`);' "a v1 image note keeps a link to its file"
}

test_frontmatter_carries_the_pins_and_colours() {
    assert_contains "$SRC" 'if (kv && kv[1] === "title") {' "the title comes from the frontmatter"
    assert_contains "$SRC" 'pinned = /^true$/i.test(root.unquote(kv[2]));' "a note is pinned by its frontmatter"
    assert_contains "$SRC" 'colour = root.noteColours.includes(root.unquote(kv[2]))' "only a known role is taken as the colour"
    assert_contains "$SRC" 'head.push(...(note.extra || []));' "keys we do not use are written back untouched"
}

test_pinned_notes_float_and_the_search_needs_every_word() {
    assert_contains "$SRC" 'return out.filter(i => root.notes[i].pinned).concat(out.filter(i => !root.notes[i].pinned));' "pinned notes come first, the rest stay newest first"
    assert_contains "$SRC" 'if (words.every(w => hay.includes(w)))' "every word in the query has to match"
}

test_a_deleted_note_waits_before_its_file_goes() {
    assert_contains "$SRC" 'interval: 5000' "the undo window is five seconds"
    assert_contains "$SRC" 'Quickshell.execDetached(["rm", "-f", root.notePath(root.pendingDelete.note.id)]);' "the file is only removed after the window"
    assert_contains "$SRC" 'root.markDirty(p.note.id);' "an undone note is written again"
}

test_the_editor_hides_the_markers_it_draws() {
    assert_contains "$SRC" 'component LiveEdit: TextEdit {' "the body is a live editor"
    assert_contains "$SRC" 'kind: done ? "done" : "todo",' "checklist lines are drawn as checkboxes"
    assert_contains "$SRC" 'onClicked: ed.toggleTask(mk.modelData.pos)' "a drawn checkbox can be clicked"
}

test_the_notes_tab_is_still_the_one_the_dashboard_opens() {
    assert_contains "$(cat "$DASHBOARD")" 'NotesTab {}' "the dashboard still builds the notes tab"
    assert_contains "$(cat "$DASHBOARD")" 'enabled: Config.dashboard.showNotes' "the tab is still gated on its setting"
}

test_the_old_bar_notes_are_retired() {
    assert_file_missing "$REPO_ROOT/shell/modules/bar/popouts/Notes.qml" "the bar's notes popout is gone"
    assert_file_missing "$REPO_ROOT/shell/modules/bar/components/Notes.qml" "and so is the widget that opened it"
    assert_not_contains "$(cat "$REPO_ROOT/shell/modules/bar/popouts/Content.qml")" 'name: "notes"' "the popout is no longer registered"
    assert_not_contains "$(cat "$REPO_ROOT/shell/modules/bar/BarWidgets.qml")" '{ id: "notes", zone: "right" }' "the widget is no longer offered"
    assert_not_contains "$(cat "$REPO_ROOT/shell/modules/bar/components/BarWidgetDelegate.qml")" 'roleValue: "notes"' "nothing draws it"
}

test_the_config_export_carries_the_markdown_notes() {
    assert_contains "$(cat "$EXPORT")" 'def load_notes(state_dir):' "the export reads the notes folder"
    assert_contains "$(cat "$EXPORT")" 'out["notes"] = load_notes(state_dir)' "and puts them in the export"
    assert_not_contains "$(cat "$EXPORT")" 'notes_tab.json' "the old JSON store is no longer what gets exported"
}

run_tests
