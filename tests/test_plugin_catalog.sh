#!/usr/bin/env bash
# suite: fast
#
# The store lists plugins from two sources: the manifests on disk and the index the store
# publishes. PluginCatalog.js is the one place that searches, narrows and orders them, so
# what is checked here is the shape a browser sees, not the page that calls it.

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CATALOG="$REPO_ROOT/shell/modules/nexus/common/PluginCatalog.js"

run_catalog() {
    local script="$1" out dir
    dir="$(new_tmpdir)"
    cat > "$dir/run.cjs" <<'NODE'
const fs = require("fs");
const assert = require("assert");

const source = fs.readFileSync(process.env.CATALOG_FILE, "utf8")
    .replace(/^\.pragma library[^\n]*\n/, "")
    .replace(/^\.?import [^\n]*\n/gm, "");
const names = [...source.matchAll(/^(?:function|var) (\w+)/gm)].map(match => match[1]);
const Catalog = new Function(source + "\nreturn {" + names.join(",") + "};")();

new Function("assert", "Catalog", process.env.TEST_SCRIPT)(assert, Catalog);
console.log("ok");
NODE
    out="$(CATALOG_FILE="$CATALOG" TEST_SCRIPT="$script" node "$dir/run.cjs" 2>&1)"
    [[ "$out" == "ok" ]] || fail_with_output "the plugin catalogue harness failed" "$out"
}

test_search_covers_what_an_entry_says_about_itself() {
    run_catalog '
const entry = {
    name: "Snowfall",
    description: "A winter scene over the desktop",
    authorName: "Solanaceae",
    keywords: ["snow", "holiday"],
    category: "appearance",
    type: "quickshell",
    official: true
};
assert.strictEqual(Catalog.matches(entry, ""), true, "an empty query matches everything");
assert.strictEqual(Catalog.matches(entry, "   "), true, "and so does whitespace");
assert.strictEqual(Catalog.matches(entry, "snowfall"), true, "the name is searched");
assert.strictEqual(Catalog.matches(entry, "holiday"), true, "keywords are searched");
assert.strictEqual(Catalog.matches(entry, "solanaceae"), true, "the author is searched");
assert.strictEqual(Catalog.matches(entry, "appearance"), true, "the category is searched");
assert.strictEqual(Catalog.matches(entry, "official"), true, "and provenance is searchable by its word");
assert.strictEqual(Catalog.matches(entry, "winter desktop"), true, "every word has to appear, in any order");
assert.strictEqual(Catalog.matches(entry, "winter browser"), false, "one word that matches nothing excludes the entry");
assert.strictEqual(Catalog.matches({ name: "Bare" }, "bare"), true, "an entry with no keywords or category does not crash the search");
'
}

test_facets_come_from_what_the_catalogue_uses() {
    run_catalog '
const entries = [
    { name: "A", category: "fun" },
    { name: "B", category: "appearance" },
    { name: "C" },
    { name: "D", category: "appearance" }
];
const facets = Catalog.facets(entries);
assert.deepStrictEqual(facets.provenance, ["official", "community"], "both sides of provenance are always offered");
assert.deepStrictEqual(facets.categories, ["appearance", "fun"], "categories keep the store order and skip the ones nobody uses");
assert.deepStrictEqual(Catalog.facets([]).categories, [], "an empty catalogue offers no category chip");
'
}

test_chips_or_within_their_group_and_and_across() {
    run_catalog '
const entries = [
    { id: "a", name: "A", category: "appearance", official: true },
    { id: "b", name: "B", category: "appearance", official: false },
    { id: "c", name: "C", category: "widgets", official: true },
    { id: "d", name: "D", category: "fun", official: false }
];
const ids = list => list.map(entry => entry.id);

assert.deepStrictEqual(ids(Catalog.filter(entries, [])), ["a", "b", "c", "d"], "no chip selected is every plugin");
assert.deepStrictEqual(ids(Catalog.filter(entries, ["official"])), ["a", "c"], "an Official chip keeps only official plugins");
assert.deepStrictEqual(ids(Catalog.filter(entries, ["community"])), ["b", "d"], "a Community chip keeps the rest");
assert.deepStrictEqual(ids(Catalog.filter(entries, ["official", "community"])), ["a", "b", "c", "d"], "both provenance chips is everything again");
assert.deepStrictEqual(ids(Catalog.filter(entries, ["appearance", "fun"])), ["a", "b", "d"], "category chips OR with each other");
assert.deepStrictEqual(ids(Catalog.filter(entries, ["official", "widgets"])), ["c"], "provenance and category AND, so Official + Widgets is official widgets");
assert.deepStrictEqual(ids(Catalog.filter(entries, ["looks-like-a-chip"])), ["a", "b", "c", "d"], "a chip the catalogue does not know narrows nothing");
'
}

test_sorts_put_official_and_recent_first_and_leave_the_input_alone() {
    run_catalog '
const entries = [
    { id: "z", name: "Zebra", official: false, updated: "2026-01-02T00:00:00Z" },
    { id: "a", name: "Apple", official: false, updated: "2026-03-01T00:00:00Z" },
    { id: "o", name: "Oliver", official: true, updated: "2026-02-01T00:00:00Z" },
    { id: "u", name: "Umbra", official: false }
];
const ids = list => list.map(entry => entry.id);
const before = ids(entries);

assert.deepStrictEqual(ids(Catalog.sort(entries, "official")), ["o", "a", "u", "z"], "official first, then by name");
assert.deepStrictEqual(ids(Catalog.sort(entries, "name")), ["a", "o", "u", "z"], "name sort ignores provenance");
assert.deepStrictEqual(ids(Catalog.sort(entries, "updated")), ["a", "o", "z", "u"], "newest first, and an entry with no date to read sorts last");
assert.deepStrictEqual(ids(Catalog.sort(entries, "official")), ["o", "a", "u", "z"], "asking for the same order twice gives the same answer");
assert.deepStrictEqual(ids(entries), before, "sorting does not rearrange the array it was handed");
assert.deepStrictEqual(ids(Catalog.sort([{ id: "x", name: "X" }, { id: "y", name: "Y", updated: "not a date" }], "updated")), ["x", "y"], "an unreadable date is treated like no date at all");
'
}

test_a_date_reads_the_same_from_a_record_or_its_text() {
    run_catalog '
const when = "2026-12-14T12:00:00Z";
const ms = Catalog.updatedMs({ updated: when });
assert.strictEqual(typeof ms, "number", "a record answers with the time it last changed");

assert.strictEqual(Catalog.updatedMs(when), ms, "and so does the date on its own, which is how a page holding one record reads it");
assert.ok(isNaN(Catalog.updatedMs("")), "no date is not a date");
assert.ok(isNaN(Catalog.updatedMs({})), "a record with no date is not one either");
assert.ok(isNaN(Catalog.updatedMs("not a date")), "nor is something that does not read as one");
'
}

run_tests
